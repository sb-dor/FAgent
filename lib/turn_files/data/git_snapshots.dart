import 'dart:async';
import 'dart:io' as io;
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter_code_agent/turn_files/data/git_command.dart';
import 'package:flutter_code_agent/turn_files/models/snapshot_file.dart';
import 'package:l/l.dart';
import 'package:path/path.dart' as p;

/// {@template git_snapshots}
/// Snapshots of a git work tree, for taking the changes of a chat back.
///
/// A snapshot is a git tree of every file that is not ignored. Its new objects go into a folder of
/// the chat inside [folder], and git works on a copy of the index: the repository of the user is
/// only read.
/// {@endtemplate}
final class GitSnapshots {
  /// {@macro git_snapshots}
  GitSnapshots({
    required this._git,
    required this.folder,
    this.timeout = const Duration(seconds: 10),
    this.restoreTimeout = const Duration(minutes: 1),
    this.maxBytes = 2 * 1024 * 1024 * 1024,
  });

  final GitCommand _git;

  /// Where the snapshots of all chats lie, one folder for each.
  final String folder;

  /// How long taking a snapshot, or any other question to git, may last.
  final Duration timeout;

  /// How long git may prepare the files of a restore: a filter may have to download them.
  final Duration restoreTimeout;

  /// What the snapshots of all chats may take together; [prune] deletes the oldest beyond it.
  final int maxBytes;

  int _temporary = 0;

  /// What git must not do in the repository of the user, or not by its settings.
  static const List<String> _settings = <String>[
    '-c', 'core.hooksPath=/dev/null', //
    '-c', 'core.fsmonitor=false',
    '-c', 'core.splitIndex=false',
    '-c', 'core.safecrlf=false',
    '-c', 'core.looseCompression=1',
    '-c', 'gc.auto=0',
  ];

  /// The folder of chat [sessionId].
  String folderOf(int sessionId) => p.join(folder, '$sessionId');

  /// Takes a snapshot of the work tree [root] for chat [sessionId] and returns the id of its tree.
  ///
  /// Throws when git cannot read a file, and a [TimeoutException] after [timeout].
  Future<String> take(int sessionId, String root) => _withIndex(sessionId, (index) async {
    final clock = Stopwatch()..start();
    Duration left() => timeout - clock.elapsed;
    final original = await _path(root, 'index', timeout: left());
    // Only a repository nothing was added to has none.
    if (io.File(original).existsSync()) await io.File(original).copy(index);
    final variables = await _variables(sessionId, root, index: index, timeout: left());
    // A repository inside this one is no file, and git refuses one without a commit.
    final others = await _git.output(
      root,
      const <String>[..._settings, 'ls-files', '-z', '--others', '--exclude-standard'],
      variables: variables,
      timeout: left(),
    );
    await _git.output(
      root,
      <String>[
        ..._settings,
        'add',
        '--all',
        '--',
        '.',
        for (final path in others.split('\u0000'))
          if (path.endsWith('/')) ':(top,exclude,literal)${path.substring(0, path.length - 1)}',
      ],
      variables: variables,
      timeout: left(),
    );
    final tree = await _git.output(
      root,
      const <String>[..._settings, 'write-tree'],
      variables: variables,
      timeout: left(),
    );
    return tree.trim();
  });

  /// The files that differ between the trees [before] and [after], by their path in [root].
  Future<Map<String, SnapshotChange>> changes(
    int sessionId,
    String root,
    String before,
    String after,
  ) async {
    if (before == after) return const <String, SnapshotChange>{};
    final output = await _git.output(
      root,
      <String>[
        ..._settings,
        'diff-tree',
        '-r',
        '-z',
        '--raw',
        '--no-renames',
        '--no-abbrev',
        before,
        after,
      ],
      variables: await _variables(sessionId, root),
      timeout: timeout,
    );
    // `:100644 100755 <hash> <hash> M\0path\0`
    final fields = output.split('\u0000');
    final changes = <String, SnapshotChange>{};
    final repositories = <String>{};
    for (var i = 0; i + 1 < fields.length; i += 2) {
      final path = fields[i + 1];
      if (fields[i].substring(1).split(' ') case [
        final oldMode,
        final newMode,
        final oldHash,
        final newHash,
        _,
      ]) {
        if (oldMode == SnapshotFile.repositoryMode) repositories.add('$path/');
        if (oldMode == SnapshotFile.repositoryMode || newMode == SnapshotFile.repositoryMode) {
          continue;
        }
        changes[path] = (before: _file(oldMode, oldHash), after: _file(newMode, newHash));
      }
    }
    // The files of a repository that is none any more were there all the time.
    if (repositories.isNotEmpty) changes.removeWhere((path, _) => isIn(path, repositories));
    return changes;
  }

  /// Whether [path] is one of [places], or in one of them that is a folder (`folder/`).
  static bool isIn(String path, Set<String> places) {
    if (places.contains(path)) return true;
    for (var end = path.indexOf('/'); end >= 0; end = path.indexOf('/', end + 1)) {
      if (places.contains(path.substring(0, end + 1))) return true;
    }
    return false;
  }

  static SnapshotFile? _file(String mode, String hash) =>
      mode == '000000' ? null : SnapshotFile(mode: mode, hash: hash);

  /// What is at [paths] in the work tree [root] now, ignored or not; a path without a file is left
  /// out. The content is kept from now on.
  Future<Map<String, SnapshotFile>> current(int sessionId, String root, Set<String> paths) =>
      _withIndex(sessionId, (index) async {
        final original = await _path(root, 'index', timeout: timeout);
        if (io.File(original).existsSync()) await io.File(original).copy(index);
        final variables = <String, String>{
          ...await _variables(sessionId, root, index: index),
          'GIT_LITERAL_PATHSPECS': '1',
        };
        final tracked = await _git.output(
          root,
          const <String>[..._settings, 'ls-files', '-z'],
          variables: variables,
          timeout: timeout,
        );
        final known = tracked.split('\u0000').toSet();
        final names = <String, List<String>>{};
        // As the disk spells it → as the caller does.
        final present = <String, String>{};
        for (final path in paths) {
          final file = _onDisk(root, path, names);
          // On a disk that ignores case `A.txt` also finds `a.txt`: another file when git has
          // that one too, and the same one when only the disk spells it so.
          if (file == null || (file != path && (known.contains(file) || paths.contains(file)))) {
            continue;
          }
          present[file] = path;
        }
        if (present.isEmpty) return const <String, SnapshotFile>{};
        await _git.output(
          root,
          const <String>[
            ..._settings,
            // Else git puts a file under the name it already knows, or skips it.
            '-c', 'core.ignoreCase=false', //
            'add',
            '--force',
            '--pathspec-from-file=-',
            '--pathspec-file-nul',
          ],
          variables: variables,
          input: present.keys.join('\u0000'),
          timeout: timeout,
        );
        final output = await _git.output(
          root,
          const <String>[..._settings, 'ls-files', '--stage', '-z'],
          variables: variables,
          timeout: timeout,
        );
        final files = <String, SnapshotFile>{};
        // `100644 <hash> 0\tpath\0`
        for (final line in output.split('\u0000')) {
          final tab = line.indexOf('\t');
          if (tab < 0) continue;
          final path = present[line.substring(tab + 1)];
          if (path == null) continue;
          if (line.substring(0, tab).split(' ') case [final mode, final hash, _]) {
            files[path] = SnapshotFile(mode: mode, hash: hash);
          }
        }
        return files;
      });

  /// The file or link [path] of the work tree [root] itself as the disk spells it, or `null` when
  /// there is none. [names] caches folders.
  static String? _onDisk(String root, String path, Map<String, List<String>> names) {
    var folder = root;
    final parts = p.split(path);
    final spelled = <String>[];
    for (final (index, part) in parts.indexed) {
      final type = io.FileSystemEntity.typeSync(p.join(folder, part), followLinks: false);
      if (type == io.FileSystemEntityType.notFound) return null;
      final inside = names[folder] ??= <String>[
        for (final entity in io.Directory(folder).listSync(followLinks: false))
          p.basename(entity.path),
      ];
      spelled.add(
        inside.contains(part)
            ? part
            : inside.firstWhere(
                (name) => name.toLowerCase() == part.toLowerCase(),
                // Only composed in another way.
                orElse: () => part,
              ),
      );
      folder = p.join(folder, part);
      if (index == parts.length - 1) {
        return type == io.FileSystemEntityType.file || type == io.FileSystemEntityType.link
            ? spelled.join('/')
            : null;
      }
      // Not through a link, and not into a repository inside this one.
      if (type != io.FileSystemEntityType.directory) return null;
      if (io.FileSystemEntity.typeSync(p.join(folder, '.git')) !=
          io.FileSystemEntityType.notFound) {
        return null;
      }
    }
    return null;
  }

  /// Those of [paths] whose content git converts, so that its version is not all there is.
  ///
  /// With [andFiltered] also every file of [root] with a filter, changed or not: git does not see
  /// a change its filter drops. Files of Git LFS are only among [paths]: nothing is dropped there.
  Future<Set<String>> converted(String root, Set<String> paths, {bool andFiltered = false}) async {
    Future<String> config(List<String> arguments) async =>
        '${(await _git.run(root, <String>['config', ...arguments], timeout: timeout)).stdout}';
    final all = <String>{};
    if (andFiltered) {
      final filters = await config(const <String>[
        '--name-only',
        '--get-regexp',
        r'^filter\..*\.(clean|process)$',
      ]);
      final own = filters.split('\n').any((name) {
        return name.isNotEmpty && !name.startsWith('filter.lfs.');
      });
      if (own) {
        final tracked = await _git.output(root, const <String>['ls-files', '-z'], timeout: timeout);
        all.addAll(tracked.split('\u0000').where((path) => path.isNotEmpty));
      }
    }
    if (paths.isEmpty && all.isEmpty) return const <String>{};
    final lineEnds = switch ((await config(const <String>['core.autocrlf'])).trim()) {
      '' || 'false' || 'no' || 'off' || '0' => false,
      _ => true,
    };
    final output = await _git.output(
      root,
      const <String>[
        'check-attr', '-z', '--stdin', //
        'filter', 'ident', 'working-tree-encoding', 'text', 'eol', 'crlf',
      ],
      variables: const <String, String>{'GIT_OPTIONAL_LOCKS': '0'},
      input: <String>{...paths, ...all}.join('\u0000'),
      timeout: timeout,
    );
    final converted = <String>{};
    // `path\0attribute\0value\0`
    final fields = output.split('\u0000');
    for (var i = 0; i + 2 < fields.length; i += 3) {
      final (path, attribute, value) = (fields[i], fields[i + 1], fields[i + 2]);
      final isSet = value != 'unspecified' && value != 'unset';
      if (paths.contains(path)) {
        if (isSet || (lineEnds && attribute == 'text' && value != 'unset')) converted.add(path);
      } else if (isSet && attribute == 'filter' && value != 'lfs') {
        converted.add(path);
      }
    }
    return converted;
  }

  /// Keeps the files [paths] of [root] byte for byte and returns [SnapshotFile.original] for each;
  /// what is no file is left out.
  Future<Map<String, String>> keepOriginals(int sessionId, String root, Set<String> paths) async {
    if (paths.isEmpty) return const <String, String>{};
    final target = _originals(sessionId);
    return Isolate.run(() => _keepOriginals(root, target, paths));
  }

  String _originals(int sessionId) => p.join(folderOf(sessionId), 'originals');

  static Map<String, String> _keepOriginals(String root, String target, Set<String> paths) {
    io.Directory(target).createSync(recursive: true);
    final kept = <String, String>{};
    for (final path in paths) {
      final file = p.join(root, path);
      if (io.FileSystemEntity.typeSync(file, followLinks: false) != io.FileSystemEntityType.file) {
        continue;
      }
      final bytes = io.File(file).readAsBytesSync();
      final hash = '${sha256.convert(bytes)}';
      final copy = io.File(p.join(target, hash));
      if (copy.existsSync() && copy.lengthSync() == bytes.length) {
        // Still needed: see [prune].
        copy.setLastModifiedSync(DateTime.now());
      } else {
        copy.writeAsBytesSync(bytes, flush: true);
      }
      kept[path] = hash;
    }
    return kept;
  }

  /// Those of [files] whose content is no longer kept.
  Future<Set<SnapshotFile>> missing(
    int sessionId,
    String root,
    Iterable<SnapshotFile> files,
  ) async {
    final gone = <SnapshotFile>{};
    final wanted = <SnapshotFile>{};
    for (final file in files) {
      if (file.original case final original?) {
        if (!io.File(p.join(_originals(sessionId), original)).existsSync()) gone.add(file);
      } else {
        wanted.add(file);
      }
    }
    if (wanted.isEmpty) return gone;
    final output = await _git.output(
      root,
      const <String>[..._settings, 'cat-file', '--batch-check'],
      variables: await _variables(sessionId, root),
      input: <String>[for (final file in wanted) '${file.hash}\n'].join(),
      timeout: timeout,
    );
    final hashes = <String>{
      for (final line in output.split('\n'))
        if (line.endsWith(' missing')) line.split(' ').first,
    };
    return gone..addAll(wanted.where((file) => hashes.contains(file.hash)));
  }

  /// Makes every file of [target] in the work tree [root] what it says (`null` removes the file)
  /// and returns the ones that could not be, with the reason. [now] is what the caller found at
  /// these paths: a file it did not find must not be there.
  ///
  /// A folder with other files, or a link instead of a folder, is left alone. Folders that become
  /// empty go. Throws, before anything is changed, when a version is no longer kept.
  ///
  /// [beforeChange] runs when everything is prepared; when it throws, nothing is changed. The
  /// changes follow it without a pause.
  Future<Map<String, String>> write(
    int sessionId,
    String root, {
    required Map<String, SnapshotFile?> target,
    required Map<String, SnapshotFile?> now,
    Future<void> Function()? beforeChange,
  }) => _withIndex(sessionId, (index) async {
    final wanted = <String, SnapshotFile>{
      for (final MapEntry(:key, :value) in target.entries) key: ?value,
    };
    final staging = io.Directory('$index.files');
    final failed = <String, String>{};
    try {
      if (wanted.isNotEmpty) {
        staging.createSync(recursive: true);
        await _export(sessionId, root, index: index, files: wanted, staging: staging.path);
      }
      await beforeChange?.call();
      // First what goes: a folder may have to make place for a file, and the other way round.
      for (final MapEntry(key: path, value: file) in target.entries) {
        if (file == null) _attempt(failed, path, () => _delete(root, path));
      }
      for (final path in wanted.keys) {
        _attempt(
          failed,
          path,
          () => _place(p.join(staging.path, path), root, path, expected: now[path] != null),
        );
      }
    } finally {
      if (staging.existsSync()) staging.deleteSync(recursive: true);
    }
    return failed;
  });

  /// Writes [files] into the folder [staging]: the kept original, or else what the filters of the
  /// repository make of the version of git.
  Future<void> _export(
    int sessionId,
    String root, {
    required String index,
    required Map<String, SnapshotFile> files,
    required String staging,
  }) async {
    final converted = <String, SnapshotFile>{};
    for (final MapEntry(key: path, value: file) in files.entries) {
      if (file.original case final original?) {
        final copy = p.join(staging, path);
        io.Directory(p.dirname(copy)).createSync(recursive: true);
        io.File(p.join(_originals(sessionId), original)).copySync(copy);
        _setMode(copy, file.mode == '100755' ? _executable : _plain);
      } else {
        converted[path] = file;
      }
    }
    if (converted.isEmpty) return;
    final variables = await _variables(sessionId, root, index: index);
    await _git.output(
      root,
      const <String>[..._settings, 'update-index', '-z', '--index-info'],
      variables: variables,
      input: <String>[
        for (final MapEntry(key: path, value: file) in converted.entries)
          '${file.mode} blob ${file.hash}\t$path\u0000',
      ].join(),
      timeout: timeout,
    );
    await _git.output(
      root,
      <String>[..._settings, 'checkout-index', '--all', '--force', '--prefix=$staging/'],
      variables: variables,
      timeout: restoreTimeout,
    );
  }

  /// `rw-r--r--`, `rwxr-xr-x`, and the bits of a file mode that are not about reading and writing.
  static const int _plain = 0x1a4, _executable = 0x1ed, _executableBits = 0x49;

  /// Gives [file] the permissions [mode]; Windows has none.
  static void _setMode(String file, int mode) {
    if (io.Platform.isWindows || io.FileStat.statSync(file).mode & 0x1ff == mode) return;
    final result = io.Process.runSync('/bin/chmod', <String>[mode.toRadixString(8), file]);
    if (result.exitCode != 0) throw io.FileSystemException('${result.stderr}'.trim(), file);
  }

  static void _attempt(Map<String, String> failed, String path, void Function() change) {
    try {
      change();
    } on io.FileSystemException catch (error) {
      failed[path] = error.osError?.message ?? error.message;
    }
  }

  static void _delete(String root, String path) {
    final file = p.join(root, path);
    _checkFolders(root, path);
    switch (io.FileSystemEntity.typeSync(file, followLinks: false)) {
      case io.FileSystemEntityType.notFound:
        break;
      case io.FileSystemEntityType.link:
        io.Link(file).deleteSync();
      case io.FileSystemEntityType.file:
        io.File(file).deleteSync();
      default:
        throw io.FileSystemException('Not a file', file);
    }
    var parent = p.dirname(path);
    while (parent != '.') {
      final directory = io.Directory(p.join(root, parent));
      if (directory.existsSync()) {
        if (directory.listSync(followLinks: false).isNotEmpty) break;
        directory.deleteSync();
      }
      parent = p.dirname(parent);
    }
  }

  static void _place(String source, String root, String path, {required bool expected}) {
    final file = p.join(root, path);
    _checkFolders(root, path);
    var type = io.FileSystemEntity.typeSync(file, followLinks: false);
    if (type == io.FileSystemEntityType.directory) {
      if (io.Directory(file).listSync(followLinks: false).isNotEmpty) {
        throw io.FileSystemException('There is a folder', file);
      }
      io.Directory(file).deleteSync();
      type = io.FileSystemEntityType.notFound;
    }
    if (type != io.FileSystemEntityType.notFound && !expected) {
      throw io.FileSystemException('There is another file', file);
    }
    io.Directory(p.dirname(file)).createSync(recursive: true);
    if (io.FileSystemEntity.isLinkSync(source)) {
      if (type == io.FileSystemEntityType.link) io.Link(file).deleteSync();
      if (type == io.FileSystemEntityType.file) io.File(file).deleteSync();
      io.Link(file).createSync(io.Link(source).targetSync());
      return;
    }
    if (type == io.FileSystemEntityType.file) {
      // Who may read the file stays as it is; git knows only whether it is a program.
      final readable = io.FileStat.statSync(file).mode & 0x1ff & ~_executableBits;
      final isProgram = io.FileStat.statSync(source).mode & 0x40 != 0;
      _setMode(source, isProgram ? readable | (readable >> 2) & _executableBits : readable);
    }
    // Next to the file first: the project may be on another disk, and a rename is all or nothing.
    final copy = '$file.fagent-restore';
    try {
      io.File(source).copySync(copy);
      io.File(copy).renameSync(file);
    } on io.FileSystemException {
      if (io.File(copy).existsSync()) io.File(copy).deleteSync();
      rethrow;
    }
  }

  /// Throws when a folder of [path] is something else: a link may lead out of the project.
  static void _checkFolders(String root, String path) {
    var folder = root;
    for (final part in p.split(p.dirname(path))) {
      folder = p.join(folder, part);
      switch (io.FileSystemEntity.typeSync(folder, followLinks: false)) {
        case io.FileSystemEntityType.directory:
          continue;
        case io.FileSystemEntityType.notFound:
          return;
        default:
          throw io.FileSystemException('Not a folder', folder);
      }
    }
  }

  /// Deletes the snapshots of chat [sessionId].
  void forget(int sessionId) {
    final directory = io.Directory(folderOf(sessionId));
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  }

  /// The chats that have a folder here.
  List<int> chats() {
    final directory = io.Directory(folder);
    if (!directory.existsSync()) return const <int>[];
    return <int>[
      for (final entity in directory.listSync(followLinks: false))
        if (entity is io.Directory) ?int.tryParse(p.basename(entity.path)),
    ];
  }

  /// Deletes what no snapshot of the last [olderThan] used, and then the oldest until all of them
  /// take no more than [maxBytes]: git renews the date of an object it would write again. What is
  /// younger than [spare] stays: a turn may be writing it.
  void prune({required Duration olderThan, Duration spare = const Duration(minutes: 10)}) {
    final now = DateTime.now();
    final limit = now.subtract(olderThan);
    final kept = <({io.File file, DateTime date, int bytes})>[];
    void delete(io.File file) {
      try {
        file.deleteSync();
      } on io.FileSystemException catch (error) {
        l.w('GitSnapshots | could not delete ${file.path}: $error');
      }
    }

    for (final chat in chats()) {
      for (final entity in io.Directory(
        folderOf(chat),
      ).listSync(recursive: true, followLinks: false)) {
        if (entity is! io.File) continue;
        final stat = entity.statSync();
        if (stat.type == io.FileSystemEntityType.notFound) continue;
        if (stat.modified.isBefore(limit)) {
          delete(entity);
        } else {
          kept.add((file: entity, date: stat.modified, bytes: stat.size));
        }
      }
    }
    var bytes = kept.fold(0, (sum, entry) => sum + entry.bytes);
    if (bytes <= maxBytes) return;
    kept.sort((a, b) => a.date.compareTo(b.date));
    final young = now.subtract(spare);
    for (final entry in kept) {
      if (bytes <= maxBytes || entry.date.isAfter(young)) break;
      delete(entry.file);
      bytes -= entry.bytes;
    }
  }

  /// Runs [action] with the path of an index of its own, and removes that index afterwards.
  Future<T> _withIndex<T>(int sessionId, Future<T> Function(String index) action) async {
    final index = p.join(folderOf(sessionId), 'index.${io.pid}.${_temporary++}');
    try {
      await io.Directory(folderOf(sessionId)).create(recursive: true);
      return await action(index);
    } finally {
      for (final path in <String>[index, '$index.lock']) {
        if (io.File(path).existsSync()) io.File(path).deleteSync();
      }
    }
  }

  Future<Map<String, String>> _variables(
    int sessionId,
    String root, {
    String? index,
    Duration? timeout,
  }) async {
    final own = folderOf(sessionId);
    // Git refuses an object folder that is not there.
    if (!io.Directory(own).existsSync()) await io.Directory(own).create(recursive: true);
    final objects = (await _path(
      root,
      'objects',
      timeout: timeout ?? this.timeout,
    )).replaceAllMapped(RegExp(r'[\\"]'), (match) => '\\${match[0]}');
    return <String, String>{
      'GIT_OBJECT_DIRECTORY': own,
      // Quoted: a `:` would end the path.
      'GIT_ALTERNATE_OBJECT_DIRECTORIES': '"$objects"',
      'GIT_OPTIONAL_LOCKS': '0',
      'GIT_INDEX_FILE': ?index,
    };
  }

  /// The absolute path of [name] in the git folder of [root]; a linked worktree shares some.
  Future<String> _path(String root, String name, {Duration? timeout}) async {
    final path = await _git.output(root, <String>[
      'rev-parse',
      '--git-path',
      name,
    ], timeout: timeout);
    return p.normalize(p.join(root, path.trimRight()));
  }
}

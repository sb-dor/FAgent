import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/code_view/models/code_file.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

/// Something happened to [path] on disk just now. `isDirectory` is `null` when it is gone: then
/// nobody knows what it was.
typedef OnFileEvent = void Function(String path, {required bool? isDirectory});

/// The files of a project for the Code view: folders, text files and changes on disk.
abstract interface class ICodeFilesRepository {
  /// The entries of [dir] under the project [root]: folders first, then files, each by name
  /// (case-insensitive). `.git`, `.dart_tool` and a `build` next to `pubspec.yaml` are left out;
  /// entries the project's `.gitignore` ignores are marked [FileNode.ignored].
  Future<List<FileNode>> list(String root, String dir);

  /// Changes under [root], without the folders [list] leaves out; changes to one path within
  /// [CodeFilesRepositoryImpl.mergeWindow] come as one. A change is [FileChangeKind.deleted] exactly
  /// when the path is gone; macOS may report a write to a new file as [FileChangeKind.created].
  ///
  /// While writes follow each other closer than that window nothing comes, whatever they are to.
  /// [onEvent] hears of each at once, of the same paths.
  Stream<FileChange> watch(String root, {OnFileEvent? onEvent});

  /// The text of [path] and its stamp.
  ///
  /// Throws [FileNotTextException] for a binary or non-UTF-8 file and [FileTooLargeException] for
  /// one over [CodeFilesRepositoryImpl.maxBytes].
  Future<FileContent> read(String path);

  /// The stamp of [path] now; `null` when it does not exist.
  Future<FileStamp?> stamp(String path);

  /// Writes [text] to [path] (a link's target) through a temporary file, keeping the file's mode.
  ///
  /// With [expected] set, throws [FileChangedOnDiskException] when the file on disk has another
  /// stamp (or is gone); `null` writes whatever is there. Returns the new stamp.
  Future<FileStamp> write(String path, String text, {required FileStamp? expected});

  /// Gives the file [from] the name [to]; its content, stamp and mode stay.
  ///
  /// Throws [io.FileSystemException] when [to] exists. On a disk that ignores letter case the name
  /// can change in that alone.
  Future<void> rename(String from, String to);

  /// Where [path] is once every link in it is followed; the end of it need not exist.
  Future<String> realPath(String path);
}

/// `dart:io` and `git check-ignore` backed [ICodeFilesRepository].
final class CodeFilesRepositoryImpl implements ICodeFilesRepository {
  /// Creates the repository.
  CodeFilesRepositoryImpl({required this._environment});

  final ShellEnvironment _environment;

  /// Files over this many bytes are not opened.
  static const int maxBytes = 5 * 1024 * 1024;

  /// A NUL byte in this many first bytes makes a file binary.
  static const int binaryProbeBytes = 8192;

  /// How often [read] reads a file that is written meanwhile.
  static const int maxReads = 3;

  /// Changes to one path closer than this come as one.
  static const Duration mergeWindow = Duration(milliseconds: 100);

  @override
  Future<List<FileNode>> list(String root, String dir) async {
    final hasPubspec = io.File(p.join(dir, 'pubspec.yaml')).existsSync();
    final nodes = <FileNode>[];
    await for (final entity in io.Directory(dir).list(followLinks: false)) {
      final name = p.basename(entity.path);
      if (hidden(name, parentHasPubspec: hasPubspec)) continue;
      final isDirectory = entity is io.Link
          ? io.FileSystemEntity.isDirectorySync(entity.path)
          : entity is io.Directory;
      nodes.add(FileNode(path: entity.path, name: name, isDirectory: isDirectory));
    }
    final ignored = await _ignored(root, nodes);
    return <FileNode>[
      for (final node in nodes)
        if (ignored.contains(node.path))
          FileNode(path: node.path, name: node.name, isDirectory: node.isDirectory, ignored: true)
        else
          node,
    ]..sort(compare);
  }

  /// Whether an entry called [name] is left out of the explorer.
  @visibleForTesting
  static bool hidden(String name, {required bool parentHasPubspec}) =>
      name == '.git' || name == '.dart_tool' || (name == 'build' && parentHasPubspec);

  /// Folders first, then by name, case-insensitively.
  @visibleForTesting
  static int compare(FileNode a, FileNode b) {
    if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
    final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return byName != 0 ? byName : a.name.compareTo(b.name);
  }

  /// Paths of [nodes] that `git check-ignore` reports; none outside a repository or without git.
  Future<Set<String>> _ignored(String root, List<FileNode> nodes) async {
    if (nodes.isEmpty) return const <String>{};
    final io.Process process;
    try {
      process = await io.Process.start(
        _environment.which('git') ?? 'git',
        <String>['-C', root, 'check-ignore', '-z', '--stdin'],
        environment: _environment.variables,
        includeParentEnvironment: false,
      );
    } on io.ProcessException {
      return const <String>{};
    }
    final output = process.stdout.transform(utf8.decoder).join();
    final errors = process.stderr.drain<void>();
    for (final node in nodes) {
      process.stdin.add(utf8.encode('${p.relative(node.path, from: root)}\u0000'));
    }
    try {
      // Reports a failed write too: `close` returns `stdin.done`.
      await process.stdin.close();
    } on io.IOException {
      // A broken pipe: git exited before it read every path, as it does outside a repository. Its
      // exit code says the rest.
    }
    final exitCode = await process.exitCode;
    await errors;
    // 0: some are ignored, 1: none, 128: not a repository.
    if (exitCode != 0) return const <String>{};
    return <String>{
      for (final relative in (await output).split('\u0000'))
        if (relative.isNotEmpty) p.normalize(p.join(root, relative)),
    };
  }

  @override
  Stream<FileChange> watch(String root, {OnFileEvent? onEvent}) {
    final controller = StreamController<FileChange>();
    StreamSubscription<io.FileSystemEvent>? subscription;
    Timer? timer;
    final pending = <String, FileChangeKind>{};
    // Whether a folder holds `pubspec.yaml` (for a `build` inside it), asked once per folder.
    final pubspecs = <String, bool>{};

    bool skipped(String path) {
      final segments = p.split(p.relative(path, from: root));
      var dir = root;
      for (final segment in segments.take(segments.length - 1)) {
        final hasPubspec = pubspecs.putIfAbsent(
          dir,
          () => io.File(p.join(dir, 'pubspec.yaml')).existsSync(),
        );
        if (hidden(segment, parentHasPubspec: hasPubspec)) return true;
        dir = p.join(dir, segment);
      }
      final hasPubspec = pubspecs.putIfAbsent(
        dir,
        () => io.File(p.join(dir, 'pubspec.yaml')).existsSync(),
      );
      return hidden(segments.last, parentHasPubspec: hasPubspec);
    }

    // FSEvents piles up the flags of a path, so a write to a new file can come as a create: what
    // is on disk when the batch goes out settles whether the path is gone.
    void flush() {
      if (controller.isClosed) return;
      final changes = Map<String, FileChangeKind>.of(pending);
      pending.clear();
      for (final MapEntry(key: path, value: kind) in changes.entries) {
        final exists =
            io.FileSystemEntity.typeSync(path, followLinks: false) !=
            io.FileSystemEntityType.notFound;
        controller.add(
          FileChange(
            path: path,
            kind: !exists
                ? FileChangeKind.deleted
                : kind == FileChangeKind.deleted
                ? FileChangeKind.modified
                : kind,
          ),
        );
      }
    }

    void record(String path, FileChangeKind kind, {bool isDirectory = false}) {
      if (p.equals(path, root) || !p.isWithin(root, path) || skipped(path)) return;
      if (onEvent != null) {
        // The system calls everything that was deleted a file. It can be there again.
        final type = kind == FileChangeKind.deleted
            ? io.FileSystemEntity.typeSync(path, followLinks: false)
            : null;
        onEvent(
          path,
          isDirectory: switch (type) {
            null => isDirectory,
            io.FileSystemEntityType.notFound => null,
            _ => type == io.FileSystemEntityType.directory,
          },
        );
      }
      pending[path] = mergeKinds(pending[path], kind);
      timer?.cancel();
      timer = Timer(mergeWindow, flush);
    }

    controller
      ..onListen = () {
        subscription = io.Directory(root)
            .watch(recursive: true)
            .listen(
              (event) {
                switch (event) {
                  case io.FileSystemCreateEvent():
                    record(event.path, FileChangeKind.created, isDirectory: event.isDirectory);
                  case io.FileSystemModifyEvent():
                    record(event.path, FileChangeKind.modified, isDirectory: event.isDirectory);
                  case io.FileSystemDeleteEvent():
                    record(event.path, FileChangeKind.deleted);
                  case io.FileSystemMoveEvent(:final destination):
                    record(event.path, FileChangeKind.deleted);
                    if (destination != null) {
                      record(destination, FileChangeKind.created, isDirectory: event.isDirectory);
                    }
                }
              },
              onError: (Object error, StackTrace stackTrace) {
                if (!controller.isClosed) controller.addError(error, stackTrace);
              },
              onDone: () {
                timer?.cancel();
                flush();
                if (!controller.isClosed) controller.close().ignore();
              },
            );
      }
      ..onCancel = () async {
        timer?.cancel();
        await subscription?.cancel();
        if (!controller.isClosed) await controller.close();
      };
    return controller.stream;
  }

  /// The change [next] after [previous] within one merge window.
  @visibleForTesting
  static FileChangeKind mergeKinds(FileChangeKind? previous, FileChangeKind next) =>
      switch ((previous, next)) {
        // Still new, however often it was written.
        (FileChangeKind.created, FileChangeKind.modified) => FileChangeKind.created,
        // Replaced: an editor's save through a temporary file.
        (FileChangeKind.deleted, FileChangeKind.created) => FileChangeKind.modified,
        _ => next,
      };

  @override
  Future<FileContent> read(String path) async {
    for (var reads = 1; ; reads++) {
      final stat = io.FileStat.statSync(path);
      if (stat.type == io.FileSystemEntityType.notFound) {
        throw io.PathNotFoundException(path, const io.OSError('No such file or directory', 2));
      }
      if (stat.size > maxBytes) throw FileTooLargeException(path, stat.size);
      final stamp = _stampOf(stat);
      final String text;
      try {
        text = await Isolate.run(() => decode(path, io.File(path).readAsBytesSync()));
      } on FileNotTextException {
        // Written since the stamp was taken: it can have been half of a character, or of the file.
        if (reads < maxReads && await this.stamp(path) != stamp) continue;
        rethrow;
      }
      // Written since the stamp was taken: the text can be the newer one, so read it again. A file
      // that never rests gets the stamp from BEFORE its text. A save expects that stamp and is
      // refused; with the one from after it, it could overwrite a text that was never read.
      if (reads == maxReads || await this.stamp(path) == stamp) {
        return FileContent(text: text, stamp: stamp);
      }
    }
  }

  /// The text of [bytes] read from [path], or [FileNotTextException].
  @visibleForTesting
  static String decode(String path, Uint8List bytes) {
    final probe = bytes.length < binaryProbeBytes ? bytes.length : binaryProbeBytes;
    for (var i = 0; i < probe; i++) {
      if (bytes[i] == 0) throw FileNotTextException(path);
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw FileNotTextException(path);
    }
  }

  @override
  Future<FileStamp?> stamp(String path) async {
    final stat = io.FileStat.statSync(path);
    return stat.type == io.FileSystemEntityType.notFound ? null : _stampOf(stat);
  }

  static FileStamp _stampOf(io.FileStat stat) =>
      FileStamp(modified: stat.modified, size: stat.size);

  @override
  Future<FileStamp> write(String path, String text, {required FileStamp? expected}) async {
    final target = await _target(path);
    io.FileStat checked() {
      final stat = io.FileStat.statSync(target);
      if (expected != null) {
        final actual = stat.type == io.FileSystemEntityType.notFound ? null : _stampOf(stat);
        if (actual != expected) throw FileChangedOnDiskException(path, actual);
      }
      return stat;
    }

    final stat = checked();
    final exists = stat.type != io.FileSystemEntityType.notFound;
    final temp = io.File(
      p.join(p.dirname(target), '.${p.basename(target)}.${io.pid}.flarness-tmp'),
    );
    try {
      await temp.writeAsString(text, flush: true);
      final mode = stat.mode & 0x1FF;
      if (exists && mode != temp.statSync().mode & 0x1FF) {
        final chmod = await io.Process.run('/bin/chmod', <String>[
          mode.toRadixString(8),
          temp.path,
        ]);
        if (chmod.exitCode != 0) {
          throw io.FileSystemException('chmod failed: ${chmod.stderr}', temp.path);
        }
      }
      // Someone else can have written the file while the temporary one was. Nothing may come
      // between this check, the rename and the stamp, which must be that of [text].
      checked();
      final written = _stampOf(temp.statSync());
      temp.renameSync(target);
      return written;
    } on Object {
      if (temp.existsSync()) await temp.delete();
      rethrow;
    }
  }

  @override
  Future<void> rename(String from, String to) async {
    final taken =
        io.FileSystemEntity.typeSync(to, followLinks: false) != io.FileSystemEntityType.notFound;
    // Where letter case is ignored, the file itself answers to its new name.
    final itself =
        from.toLowerCase() == to.toLowerCase() && io.FileSystemEntity.identicalSync(from, to);
    if (taken && !itself) {
      throw io.PathExistsException(to, const io.OSError('File exists', 17));
    }
    io.File(from).renameSync(to);
  }

  @override
  Future<String> realPath(String path) async {
    try {
      return io.File(path).resolveSymbolicLinksSync();
    } on io.FileSystemException {
      final parent = p.dirname(path);
      return parent == path ? path : p.join(await realPath(parent), p.basename(path));
    }
  }

  /// The file a write to [path] changes: a link's target, or [path] itself.
  static Future<String> _target(String path) async {
    if (!io.FileSystemEntity.isLinkSync(path)) return path;
    try {
      return await io.File(path).resolveSymbolicLinks();
    } on io.FileSystemException {
      // A dangling link: the write creates the file it points to.
      final link = await io.Link(path).target();
      return p.isAbsolute(link) ? link : p.join(p.dirname(path), link);
    }
  }
}

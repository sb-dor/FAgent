import 'dart:async';
import 'dart:io' as io;

import 'package:flutter_code_agent/code_view/data/code_files_repository.dart';
import 'package:flutter_code_agent/code_view/models/code_file.dart';
import 'package:path/path.dart' as p;

/// [ICodeFilesRepository] in memory: [files] (absolute path → text) and [folders], with a stamp per
/// file that changes on every write. Outside changes are made with [put] and [remove], which also
/// report them on [watch] unless told not to.
final class MemoryCodeFilesRepository implements ICodeFilesRepository {
  /// Creates the repository with [files] and [folders] (parents of files exist without listing).
  MemoryCodeFilesRepository({
    Map<String, String>? files,
    Set<String>? folders,
    Set<String>? ignored,
    Set<String>? notText,
    Set<String>? tooLarge,
  }) : files = <String, String>{...?files},
       folders = <String>{...?folders},
       ignored = <String>{...?ignored},
       notText = <String>{...?notText},
       tooLarge = <String>{...?tooLarge} {
    for (final path in this.files.keys) {
      stamps[path] = _nextStamp(this.files[path]!);
    }
  }

  /// Text files by absolute path.
  final Map<String, String> files;

  /// Folders by absolute path.
  final Set<String> folders;

  /// Paths `.gitignore` ignores.
  final Set<String> ignored;

  /// Files [read] refuses as binary.
  final Set<String> notText;

  /// Files [read] refuses as too large.
  final Set<String> tooLarge;

  /// The stamp of each file.
  final Map<String, FileStamp> stamps = <String, FileStamp>{};

  /// What [write] throws next, once.
  Exception? writeError;

  /// Awaited by [write] before it looks at the file, with the path: a test can fail it, or change
  /// something meanwhile.
  FutureOr<void> Function(String path)? onWrite;

  /// Awaited by [rename] before it looks at the files, like [onWrite].
  FutureOr<void> Function(String from, String to)? onRename;

  /// Where links lead that [realPath] follows, by the link's path (a file or a folder).
  final Map<String, String> links = <String, String>{};

  /// Awaited by [read] between the stamp and the text, with the path: a test can hold a read back,
  /// and what is written meanwhile is read with the older stamp.
  Future<void>? Function(String path)? onRead;

  /// Folders [list] was asked for, in order.
  final List<String> listed = <String>[];

  /// Every write through [write], in order.
  final List<(String, String)> writes = <(String, String)>[];

  /// Every file renamed through [rename], in order.
  final List<(String, String)> renames = <(String, String)>[];

  final StreamController<({FileChange change, bool? isDirectory})> _changes =
      StreamController<({FileChange change, bool? isDirectory})>.broadcast();

  /// Whether anyone listens to [watch].
  bool get watched => _changes.hasListener;

  int _clock = 0;

  FileStamp _nextStamp(String text) =>
      FileStamp(modified: DateTime.fromMillisecondsSinceEpoch(++_clock * 1000), size: text.length);

  bool _isFolder(String path) =>
      folders.contains(path) ||
      files.keys.any((file) => p.isWithin(path, file)) ||
      folders.any((folder) => p.isWithin(path, folder));

  /// Writes [text] to [path] from outside the app and reports it unless [notify] is false.
  void put(String path, String text, {bool notify = true}) {
    final created = !files.containsKey(path);
    files[path] = text;
    stamps[path] = _nextStamp(text);
    if (notify) emit(path, created ? FileChangeKind.created : FileChangeKind.modified);
  }

  /// Creates the folder [path] from outside and reports it.
  void putFolder(String path, {bool notify = true}) {
    folders.add(path);
    if (notify) emit(path, FileChangeKind.created, isDirectory: true);
  }

  /// Deletes [path] (a file or a folder with everything in it) and reports it.
  void remove(String path, {bool notify = true}) {
    files.removeWhere((file, _) => file == path || p.isWithin(path, file));
    stamps.removeWhere((file, _) => file == path || p.isWithin(path, file));
    folders.removeWhere((folder) => folder == path || p.isWithin(path, folder));
    if (notify) emit(path, FileChangeKind.deleted, isDirectory: null);
  }

  /// Reports a change on [watch]; its `onEvent` hears of [isDirectory] too.
  void emit(String path, FileChangeKind kind, {bool? isDirectory = false}) =>
      _changes.add((change: FileChange(path: path, kind: kind), isDirectory: isDirectory));

  @override
  Future<List<FileNode>> list(String root, String dir) async {
    listed.add(dir);
    if (!_isFolder(dir)) {
      throw io.PathNotFoundException(dir, const io.OSError('No such file or directory', 2));
    }
    final children = <String>{
      for (final path in <String>[...files.keys, ...folders])
        if (p.isWithin(dir, path)) p.join(dir, p.split(p.relative(path, from: dir)).first),
    };
    return <FileNode>[
      for (final path in children)
        FileNode(
          path: path,
          name: p.basename(path),
          isDirectory: !files.containsKey(path),
          ignored: ignored.contains(path),
        ),
    ]..sort(CodeFilesRepositoryImpl.compare);
  }

  @override
  Stream<FileChange> watch(String root, {OnFileEvent? onEvent}) =>
      _changes.stream.where((event) => p.isWithin(root, event.change.path)).map((event) {
        final (:change, :isDirectory) = event;
        onEvent?.call(change.path, isDirectory: isDirectory);
        return change;
      });

  @override
  Future<FileContent> read(String path) async {
    final stamp = stamps[path];
    if (onRead?.call(path) case final held?) await held;
    if (notText.contains(path)) throw FileNotTextException(path);
    if (tooLarge.contains(path)) throw FileTooLargeException(path, 6 * 1024 * 1024);
    final text = files[path];
    if (text == null || stamp == null) {
      throw io.PathNotFoundException(path, const io.OSError('No such file or directory', 2));
    }
    return FileContent(text: text, stamp: stamp);
  }

  @override
  Future<FileStamp?> stamp(String path) async => stamps[path];

  @override
  Future<FileStamp> write(String path, String text, {required FileStamp? expected}) async {
    if (writeError case final error?) {
      writeError = null;
      throw error;
    }
    await onWrite?.call(path);
    if (expected != null && stamps[path] != expected) {
      throw FileChangedOnDiskException(path, stamps[path]);
    }
    final created = !files.containsKey(path);
    files[path] = text;
    final stamp = stamps[path] = _nextStamp(text);
    writes.add((path, text));
    // The real watch reports the app's own writes too.
    emit(path, created ? FileChangeKind.created : FileChangeKind.modified);
    return stamp;
  }

  @override
  Future<void> rename(String from, String to) async {
    await onRename?.call(from, to);
    if (files.containsKey(to)) {
      throw io.PathExistsException(to, const io.OSError('File exists', 17));
    }
    final text = files.remove(from);
    if (text == null) {
      throw io.PathNotFoundException(from, const io.OSError('No such file or directory', 2));
    }
    files[to] = text;
    stamps[to] = stamps.remove(from)!;
    renames.add((from, to));
    emit(from, FileChangeKind.deleted, isDirectory: null);
    emit(to, FileChangeKind.created);
  }

  @override
  Future<String> realPath(String path) async {
    for (final MapEntry(key: link, value: target) in links.entries) {
      if (path == link) return target;
      if (p.isWithin(link, path)) return p.join(target, p.relative(path, from: link));
    }
    return path;
  }

  /// Closes [watch].
  Future<void> close() => _changes.close();
}

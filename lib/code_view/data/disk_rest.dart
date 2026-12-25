import 'package:clock/clock.dart';
import 'package:flutter_code_agent/_core/dart_analysis/analyzed_files.dart';
import 'package:flutter_code_agent/code_view/data/code_files_repository.dart';
import 'package:flutter_code_agent/code_view/models/code_file.dart';
import 'package:path/path.dart' as p;

/// {@template disk_rest}
/// When the Dart files of one project last changed on disk, and a wait until they rest.
///
/// The analysis server hears of files that are not open by a watch of its own. Asked right after
/// they changed it answers for the files before, without a hint that anything is missing.
/// {@endtemplate}
final class DiskRest {
  /// {@macro disk_rest}
  DiskRest();

  /// The files rest once none has changed for this long.
  static const Duration rest = Duration(seconds: 1);

  /// How long [rested] waits at most, unless told otherwise.
  static const Duration patience = Duration(seconds: 10);

  /// Grows with every change.
  int get changes => _changes;
  int _changes = 0;

  DateTime? _last;

  /// [path] was written, came or went. Counts for Dart files, and for folders, which can hold some.
  /// Whether something that is gone was a folder nobody knows (`null`): its name tells then, one
  /// without an extension.
  void changed(String path, {bool? isDirectory = false}) {
    if (!isDartFile(path) && !(isDirectory ?? p.extension(path).isEmpty)) return;
    _changes++;
    _last = clock.now();
  }

  /// Waits until the files rest, not at all when they do already. Gives what is left of [within],
  /// for the next wait; `null` when they still change after it.
  Future<Duration?> rested([Duration within = patience]) async {
    final asked = clock.now();
    while (true) {
      final now = clock.now();
      final last = _last;
      final left = within - now.difference(asked);
      // The computer's clock can have been set back.
      if (last == null || now.isBefore(last) || now.difference(last) >= rest) {
        return left < Duration.zero ? Duration.zero : left;
      }
      if (left <= Duration.zero) return null;
      final toRest = rest - now.difference(last);
      await Future<void>.delayed(toRest < left ? toRest : left);
    }
  }
}

/// {@template disk_rest_files}
/// The files of a project, which tell a [DiskRest] of every change: what the app writes at once,
/// the rest as soon as the watch hears of it.
/// {@endtemplate}
final class DiskRestFiles implements ICodeFilesRepository {
  /// {@macro disk_rest_files}
  const DiskRestFiles(this._files, this._disk);

  final ICodeFilesRepository _files;
  final DiskRest _disk;

  @override
  Stream<FileChange> watch(String root, {OnFileEvent? onEvent}) => _files.watch(
    root,
    onEvent: (path, {required isDirectory}) {
      _disk.changed(path, isDirectory: isDirectory);
      onEvent?.call(path, isDirectory: isDirectory);
    },
  );

  @override
  Future<FileStamp> write(String path, String text, {required FileStamp? expected}) async {
    final stamp = await _files.write(path, text, expected: expected);
    _disk.changed(path);
    return stamp;
  }

  @override
  Future<void> rename(String from, String to) async {
    await _files.rename(from, to);
    _disk
      ..changed(from)
      ..changed(to);
  }

  @override
  Future<List<FileNode>> list(String root, String dir) => _files.list(root, dir);

  @override
  Future<FileContent> read(String path) => _files.read(path);

  @override
  Future<FileStamp?> stamp(String path) => _files.stamp(path);

  @override
  Future<String> realPath(String path) => _files.realPath(path);
}

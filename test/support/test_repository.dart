import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// A git repository in a temporary folder with a few committed files: `kept.txt`, `dirty.txt`,
/// `old_name.txt` and `gone.txt`.
final class TestRepository {
  TestRepository._(this.root);

  /// Creates the repository.
  factory TestRepository.create() {
    final folder = Directory.systemTemp.createTempSync('test_repository');
    return TestRepository.init(folder.resolveSymbolicLinksSync());
  }

  /// Creates a repository with the same files in [root].
  factory TestRepository.init(String root) {
    Directory(root).createSync(recursive: true);
    return TestRepository._(root)
      ..git(<String>['init', '-q'])
      ..git(<String>['config', 'user.email', 'test@example.com'])
      ..git(<String>['config', 'user.name', 'Test'])
      ..write('kept.txt', 'kept\n')
      ..write('dirty.txt', 'v1\n')
      ..write('old_name.txt', 'rename me\n')
      ..write('gone.txt', 'delete me\n')
      ..commit();
  }

  /// A repository, or a worktree of one, that is there already.
  TestRepository.open(this.root);

  /// The folder, with its links resolved.
  final String root;

  /// The absolute path of [name].
  String path(String name) => p.join(root, name);

  /// Runs git and returns its output; a failure fails the test.
  String git(List<String> arguments) {
    final result = Process.runSync('git', <String>['-C', root, ...arguments]);
    if (result.exitCode != 0) fail('git ${arguments.join(' ')}: ${result.stderr}');
    return '${result.stdout}';
  }

  /// Commits everything.
  void commit() {
    git(<String>['add', '-A']);
    git(<String>['commit', '-qm', 'commit']);
  }

  /// `git status --porcelain`.
  String status() => git(<String>['status', '--porcelain', '-uall']);

  /// Writes [name], creating its folders.
  void write(String name, String content) => File(path(name))
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  /// The text of [name].
  String read(String name) => File(path(name)).readAsStringSync();

  /// Whether the file [name] is there.
  bool exists(String name) => File(path(name)).existsSync();

  /// Removes the file or link [name].
  void remove(String name) => File(path(name)).deleteSync();

  /// Removes the folder [name].
  void removeFolder(String name) => Directory(path(name)).deleteSync(recursive: true);

  /// Creates the link [name] to [target].
  void link(String name, String target) => Link(path(name)).createSync(target);

  /// Sets the executable bit of [name].
  void executable(String name, {required bool on}) =>
      Process.runSync('chmod', <String>[if (on) '+x' else '-x', path(name)]);

  /// The hash of every file in `.git`.
  Map<String, String> gitFolderHashes() => <String, String>{
    for (final file in Directory(path('.git')).listSync(recursive: true).whereType<File>())
      file.path: '${sha256.convert(file.readAsBytesSync())}',
  };

  /// Deletes the folder.
  void delete() => Directory(root).deleteSync(recursive: true);
}

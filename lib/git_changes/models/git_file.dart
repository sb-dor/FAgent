import 'package:flutter_code_agent/git_changes/models/secret_file.dart';
import 'package:flutter_code_agent/turn_files/models/file_change_kind.dart';
import 'package:meta/meta.dart';

/// {@template git_file}
/// A file that differs from the last commit, as `git status` lists it.
/// {@endtemplate}
@immutable
final class GitFile {
  /// {@macro git_file}
  const GitFile({required this.path, required this.status, this.from});

  /// The files in the output of `git status --porcelain=v1 -z`, sorted by path. Repositories inside
  /// the repository (`folder/`) are left out: git would commit a link nobody can follow.
  static List<GitFile> parse(String output) {
    final files = <String, GitFile>{};
    final fields = output.split('\u0000');
    for (var i = 0; i < fields.length; i++) {
      final field = fields[i];
      if (field.length < 4) continue;
      final status = field.substring(0, 2);
      final path = field.substring(3);
      // The original path of a rename or copy follows as its own field.
      final original = status.contains('R') || status.contains('C') ? fields[++i] : null;
      if (path.endsWith('/')) continue;
      files[path] = GitFile(
        path: path,
        // Taken out of the index but still on the disk: git has a row for each.
        status: files.containsKey(path) ? ' M' : status,
        from: status.contains('R') ? original : null,
      );
    }
    return files.values.toList()..sort((a, b) => a.path.compareTo(b.path));
  }

  /// Relative to the root of the repository, with `/`.
  final String path;

  /// The two letters of git.
  final String status;

  /// What a renamed file was called.
  final String? from;

  /// Git does not know the file yet.
  bool get isUntracked => status == '??';

  /// A merge left it with two versions: it cannot be committed before that is solved.
  bool get isConflict => status.contains('U') || status == 'AA' || status == 'DD';

  /// The commit would publish a password or a key.
  bool get isSecret => kind != FileChangeKind.deleted && looksSecret(path);

  /// What happened to the file.
  FileChangeKind get kind => fileChangeKind(status);

  @override
  bool operator ==(Object other) =>
      other is GitFile && other.path == path && other.status == status && other.from == from;

  @override
  int get hashCode => Object.hash(path, status, from);

  @override
  String toString() => '$status ${from == null ? '' : '$from -> '}$path';
}

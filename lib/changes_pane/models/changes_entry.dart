import 'package:flutter_code_agent/changes_pane/models/changed_file.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

/// {@template changes_entry}
/// A row of the Changes tab: a file the chat changed, or one that only git lists.
/// {@endtemplate}
@immutable
final class ChangesEntry {
  /// {@macro changes_entry}
  const ChangesEntry({required this.file, required this.ofChat, this.git});

  /// The file, with the diffs of the chat.
  final ChangedFile file;

  /// The chat changed it.
  final bool ofChat;

  /// What a commit would take; `null` when there is nothing to commit: the file is committed, is
  /// ignored by git, or lies outside the repository.
  final GitFile? git;
}

/// The [files] of a chat, then the other changed files of the repository.
///
/// Without [changes] (outside git, or not read yet) only the files of the chat are there.
List<ChangesEntry> mergeChanges(
  List<ChangedFile> files,
  GitChanges? changes, {
  required String projectRoot,
}) {
  if (changes == null) {
    return <ChangesEntry>[for (final file in files) ChangesEntry(file: file, ofChat: true)];
  }
  final root = changes.root;
  final byPath = <String, GitFile>{for (final file in changes.files) p.join(root, file.path): file};
  // The old name of a renamed file has no row of its own.
  final oldNames = <String, GitFile>{
    for (final file in changes.files)
      if (file.from case final from? when !byPath.containsKey(p.join(root, from)))
        p.join(root, from): file,
  };
  final ofChat = <GitFile>{};
  final entries = <ChangesEntry>[];
  for (final file in files) {
    if (oldNames[file.resolvedPath] case final renamed?) {
      ofChat.add(renamed);
      continue;
    }
    final git = byPath[file.resolvedPath];
    if (git != null) ofChat.add(git);
    entries.add(
      ChangesEntry(
        file: git == null ? file : file.withStatus(git.kind.name),
        ofChat: true,
        git: git,
      ),
    );
  }
  final shown = <GitFile>{for (final entry in entries) ?entry.git};
  // Git gives its paths without links; the user knows the project by the path they opened.
  final resolvedProject = resolvedFolder(projectRoot);
  ChangesEntry only(GitFile git, {required bool ofChat}) {
    final path = p.join(root, git.path);
    return ChangesEntry(
      file: ChangedFile(
        path: resolvedProject.isNotEmpty && p.isWithin(resolvedProject, path)
            ? p.join(p.normalize(projectRoot), p.relative(path, from: resolvedProject))
            : path,
        resolvedPath: path,
        status: git.kind.name,
        diffs: const [],
      ),
      ofChat: ofChat,
      git: git,
    );
  }

  return <ChangesEntry>[
    ...entries,
    for (final git in changes.files)
      if (ofChat.contains(git) && !shown.contains(git)) only(git, ofChat: true),
    for (final git in changes.files)
      if (!ofChat.contains(git)) only(git, ofChat: false),
  ];
}

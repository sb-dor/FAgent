import 'package:flutter/foundation.dart';

/// One file: its text and its path before and after.
typedef FileChangeStep = ({String from, String to, String before, String after});

/// {@template project_change}
/// What one action of the user (a rename) changes in the files of a project.
/// {@endtemplate}
@immutable
final class ProjectChange {
  /// {@macro project_change}
  const ProjectChange(this.files);

  /// The files, each once.
  final List<FileChangeStep> files;

  /// The change that takes this one back.
  ProjectChange get reversed => ProjectChange(<FileChangeStep>[
    for (final (:from, :to, :before, :after) in files)
      (from: to, to: from, before: after, after: before),
  ]);
}

/// {@template project_change_refusal}
/// Why nothing was changed.
/// {@endtemplate}
sealed class ProjectChangeRefusal {
  /// {@macro project_change_refusal}
  const ProjectChangeRefusal();
}

/// Files are not as the change expects them; without [paths] another change is being made.
final class FilesChanged extends ProjectChangeRefusal {
  /// Creates the refusal.
  const FilesChanged(this.paths);

  /// The files.
  final List<String> paths;
}

/// A file would get the name of another one.
final class FileExists extends ProjectChangeRefusal {
  /// Creates the refusal.
  const FileExists(this.path);

  /// The name that is taken.
  final String path;
}

/// A file could not be written, or changed while the files were; the others were put back, but for
/// [notPutBack].
final class WriteFailed extends ProjectChangeRefusal {
  /// Creates the refusal.
  const WriteFailed(
    this.path,
    this.reason, {
    this.changedMeanwhile = false,
    this.notPutBack = const <String>[],
  });

  /// The file, by its name before the change.
  final String path;

  /// What the system said, for the log.
  final String reason;

  /// Whether somebody edited or wrote [path] while the files were written; else it could not be
  /// written.
  final bool changedMeanwhile;

  /// The files, by their names before the change, that still have the name or lost the text because
  /// of it: putting them back failed too, or somebody wrote them after the change did.
  ///
  /// Not every file with another text than before: one that the change had not written (it can be
  /// [path]), or had only renamed, can have the text somebody else gave it meanwhile.
  final List<String> notPutBack;
}

/// `refusal` is `null` when it was done; `unsaved`: open files that stay unsaved.
typedef ProjectChangeResult = ({ProjectChangeRefusal? refusal, int unsaved});

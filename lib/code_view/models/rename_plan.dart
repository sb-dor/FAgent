import 'package:flutter_code_agent/_core/dart_analysis/models/dart_rename.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/code_view/models/project_change.dart';
import 'package:meta/meta.dart';

/// What the server wants changed for one new name. `isCurrent` tells whether the code is still the
/// one it was found for: `false` for good once the text or the caret changed, F2 was pressed again,
/// or the rename was dismissed. `diskChanges` is `DiskRest.changes` when the server was asked.
typedef CodeRenameFound = ({
  String oldName,
  String newName,
  LspLocation declaration,
  DartProjectEdit edit,
  bool Function() isCurrent,
  int diskChanges,
});

/// Why the file of a renamed class keeps its name.
enum FileRenameObstacle {
  /// Another file has the new name.
  exists,

  /// The file has unsaved edits.
  unsaved,

  /// The file has generated parts, whose names are made of its own.
  parts,

  /// The imports of the file are not known: the server did not answer or is gone. They would be
  /// broken.
  unknown,
}

/// {@template rename_plan}
/// A rename that was checked against the text of all its files: what the list shows, and the
/// change to apply.
/// {@endtemplate}
@immutable
final class RenamePlan {
  /// {@macro rename_plan}
  ///
  /// [changeWithFile] also gives the file its new name; `null` when that is not offered.
  const RenamePlan({
    required this.oldName,
    required this.newName,
    required this.files,
    required this.needsList,
    required this.overrides,
    required this.generated,
    required this._change,
    this.isOverrideUnknown = false,
    this.superUse,
    this.fileRename,
    this.obstacle,
    this._changeWithFile,
  });

  /// The name before.
  final String oldName;

  /// The name after.
  final String newName;

  /// Files with the number of places, that of the caret first, the others by path. A file that only
  /// has an import to correct is not among them.
  final List<({String path, int places})> files;

  /// Whether there is more to confirm than places in the open file: another file, the file's name
  /// or an [obstacle] to it, or a warning.
  final bool needsList;

  /// The name is that of a member from outside the project, which is not overridden any more after
  /// the rename.
  final bool overrides;

  /// It could not be found out whether the name [overrides] anything.
  final bool isOverrideUnknown;

  /// When the name [overrides]: what comes after a `super.` in the project before and after the
  /// rename, `dispose()` or, without a call, `value`. The code may not compile any more, because the
  /// member from outside keeps its name. `null` when there is no such use.
  final ({String before, String after})? superUse;

  /// How many of the [files] a generator writes.
  final int generated;

  /// The file that is named after the class, and its new name, also when there is an [obstacle].
  final ({String from, String to})? fileRename;

  /// Why the [fileRename] cannot be made; `null` when it can, or when there is none.
  final FileRenameObstacle? obstacle;

  final ProjectChange _change;
  final ProjectChange? _changeWithFile;

  /// The change to apply; with [renameFile] the file gets its new name and the imports of it are
  /// corrected, unless there is an [obstacle].
  ProjectChange change({required bool renameFile}) =>
      renameFile ? _changeWithFile ?? _change : _change;
}

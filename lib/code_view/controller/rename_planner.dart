import 'package:flutter_code_agent/_core/dart_analysis/generated_files.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_rename.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/code_view/controller/code_format.dart';
import 'package:flutter_code_agent/code_view/controller/code_tabs_controller.dart';
import 'package:flutter_code_agent/code_view/controller/dart_names.dart';
import 'package:flutter_code_agent/code_view/controller/project_changes.dart';
import 'package:flutter_code_agent/code_view/data/dart_analysis_repository.dart';
import 'package:flutter_code_agent/code_view/data/disk_rest.dart';
import 'package:flutter_code_agent/code_view/models/project_change.dart';
import 'package:flutter_code_agent/code_view/models/rename_plan.dart';
import 'package:path/path.dart' as p;

/// {@template rename_planner}
/// Checks what the server wants changed for a rename against the text of the files as it is now,
/// and makes the change of it. Nothing is written here.
/// {@endtemplate}
final class RenamePlanner {
  /// {@macro rename_planner}
  const RenamePlanner({
    required this._analysis,
    required this._tabs,
    required this._changes,
    required this._root,
    required this._disk,
  });

  final IDartAnalysisRepository _analysis;
  final CodeTabsController _tabs;
  final ProjectChanges _changes;
  final String _root;
  final DiskRest _disk;

  /// How many overridden members are followed upwards at most.
  static const int maxOverridden = 10;

  /// The plan for [found], asked for in the file [caretPath].
  ///
  /// `null` when the code changed meanwhile: [found] is not current any more, a Dart file changed on
  /// disk, a file is gone, or an edit does not fit its text. Also for an edit outside the project.
  Future<RenamePlan?> plan(CodeRenameFound found, {required String caretPath}) async {
    final (:oldName, :newName, :declaration, :edit, :isCurrent, :diskChanges) = found;
    final fileRename = edit.fileRename;
    final renames = _withEdits(edit);
    final texts = await _textsOf(<String>{...renames.keys, ?fileRename?.from});
    if (texts == null) return null;

    FileRenameObstacle? obstacle;
    Map<String, List<LspTextEdit>>? imports;
    if (fileRename != null) {
      final (:from, :to) = fileRename;
      if (!await _changes.isInProject(to)) return null;
      obstacle = await _obstacleTo(from: from, to: to, text: texts[from]!);
      if (obstacle == null) {
        final answer = await _analysis.importsFor(from: from, to: to);
        if (answer == null) obstacle = FileRenameObstacle.unknown;
        imports = answer == null ? null : _withEdits(answer);
        final others = await _textsOf(<String>{
          for (final path in imports?.keys ?? const <String>[])
            if (!texts.containsKey(path)) path,
        });
        if (others == null) return null;
        texts.addAll(others);
      }
    }
    final isOverride = _isClassOrConstructor(found, texts[declaration.path])
        ? false
        : await _overridesOutside(declaration, oldName);
    final overrides = isOverride ?? false;
    // A Dart file that changed since the search can have places and imports nobody told of.
    if (!isCurrent() || _disk.changes != diskChanges) return null;

    final paths = renames.keys.toList()
      ..sort((a, b) => a == caretPath ? -1 : (b == caretPath ? 1 : a.compareTo(b)));
    final change = _changeOf(paths, texts, <_Edits>[(renames, _namesOf(oldName))]);
    if (change == null) return null;
    ProjectChange? withFile;
    if (fileRename != null && imports != null) {
      withFile = _changeOf(
        <String>{...paths, fileRename.from, ...imports.keys.toList()..sort()},
        texts,
        <_Edits>[(renames, _namesOf(oldName)), (imports, _importsOf(fileRename.from))],
        fileRename: fileRename,
      );
      if (withFile == null) return null;
    }
    return RenamePlan(
      oldName: oldName,
      newName: newName,
      files: <({String path, int places})>[
        for (final path in paths) (path: path, places: renames[path]!.length),
      ],
      needsList:
          paths.any((path) => path != caretPath) || fileRename != null || isOverride != false,
      overrides: overrides,
      isOverrideUnknown: isOverride == null,
      superUse: overrides ? _superUseIn(renames, texts, oldName, newName) : null,
      generated: paths.where((path) => isGeneratedDartFile(path, root: _root)).length,
      fileRename: fileRename,
      obstacle: obstacle,
      change: change,
      changeWithFile: withFile,
    );
  }

  /// The files of [edit] that have any edits.
  static Map<String, List<LspTextEdit>> _withEdits(DartProjectEdit edit) =>
      <String, List<LspTextEdit>>{
        for (final MapEntry(key: path, value: edits) in edit.files.entries)
          if (edits.isNotEmpty) path: edits,
      };

  /// The texts of [paths] now; `null` when one is outside the project or cannot be read.
  Future<Map<String, String>?> _textsOf(Set<String> paths) async {
    final texts = await Future.wait(<Future<String?>>[
      for (final path in paths)
        () async {
          return await _changes.isInProject(path) ? await _changes.textOrNull(path) : null;
        }(),
    ]);
    return texts.contains(null) ? null : Map<String, String>.fromIterables(paths, texts.nonNulls);
  }

  /// What is against giving the file [from], which reads [text], the name [to].
  Future<FileRenameObstacle?> _obstacleTo({
    required String from,
    required String to,
    required String text,
  }) async {
    if (await _changes.isTaken(to, by: from)) return FileRenameObstacle.exists;
    if (_tabs.tabs.any((tab) => tab.path == from && tab.unsaved)) return FileRenameObstacle.unsaved;
    final name = '${p.basenameWithoutExtension(from)}.';
    final hasParts = _part
        .allMatches(text)
        .any((part) => p.url.basename(part.group(1)!).startsWith(name));
    return hasParts ? FileRenameObstacle.parts : null;
  }

  /// The uri of a `part`, not of a `part of`.
  static final RegExp _part = RegExp(r'''^[ \t]*part\s*['"]([^'"\r\n]+)['"]''', multiLine: true);

  /// Whether [found] renames a class or a constructor, which override nothing: for them the server
  /// gives the superclass and its constructor. Told by its edits in the file of the declaration,
  /// which reads [text]: a use of a class can lead to its constructor instead.
  static bool _isClassOrConstructor(CodeRenameFound found, String? text) {
    final (:oldName, newName: _, :declaration, :edit, isCurrent: _, diskChanges: _) = found;
    if (text == null) return false;
    final lines = TextLines(text);
    return (edit.files[declaration.path] ?? const <LspTextEdit>[]).any((edit) {
      final LspRange(:start, :end) = edit.range;
      final replaced = lines.textIn(edit.range);
      // The dot is replaced with the name of a constructor only.
      if (replaced == '.$oldName') return end == declaration.range.end;
      return replaced == oldName && _class.hasMatch(lines.before(start));
    });
  }

  static final RegExp _class = RegExp(r'\bclass\s+$');

  /// Whether the member [name] at [declaration] overrides one of that name outside the project,
  /// over others in the project too; `null` when that cannot be found out.
  Future<bool?> _overridesOutside(LspLocation declaration, String name) async {
    var place = declaration;
    for (var step = 0; step < maxOverridden; step++) {
      final answer = await _analysis.overridden(place.path, place.range.start);
      if (answer == null) return null;
      final above = answer.place;
      if (above == null) return false;
      if (!await _changes.isInProject(above.path)) {
        final text = await _changes.textOrNull(above.path);
        final found = text == null ? null : TextLines(text).textIn(above.range);
        return found == null ? null : found == name;
      }
      place = above;
    }
    return null;
  }

  /// See [RenamePlan.superUse]: the first call among [renames], in the files that read [texts], or
  /// the first other use. A parameter `{super.name}` is none: it goes with the one it stands for.
  static ({String before, String after})? _superUseIn(
    Map<String, List<LspTextEdit>> renames,
    Map<String, String> texts,
    String oldName,
    String newName,
  ) {
    var isUsed = false;
    for (final MapEntry(key: path, value: edits) in renames.entries) {
      final text = texts[path]!;
      final lines = TextLines(text);
      for (final LspTextEdit(:range) in edits) {
        if (lines.textIn(range) != oldName || !_super.hasMatch(lines.before(range.start))) continue;
        if (_arguments.matchAsPrefix(text, lines.offsetOf(range.end)) != null) {
          return (before: '$oldName()', after: '$newName()');
        }
        isUsed = isUsed || !isNamedSuperParameter(withLineFeeds(text), range.start);
      }
    }
    return isUsed ? (before: oldName, after: newName) : null;
  }

  static final RegExp _super = RegExp(r'(?<![\w$])super\s*\.\s*$');

  /// What makes a call of the name before it, with or without types.
  static final RegExp _arguments = RegExp(r'\s*(?:<[\w$\s.,?<>]*>\s*)?\(');

  /// Fits a place of the name [oldName]: nothing (the server puts something there), or a text with
  /// the name in it. `_repo` is also the parameter `repo`.
  static bool Function(String replaced) _namesOf(String oldName) {
    final name = oldName.length > 1 && oldName.startsWith('_') ? oldName.substring(1) : oldName;
    return (replaced) => replaced.isEmpty || replaced.contains(name);
  }

  /// Fits the whole uri, with its quotes, of the file [path].
  static bool Function(String replaced) _importsOf(String path) =>
      RegExp('^([\'"])(?:.*/)?${RegExp.escape(p.basename(path))}\\1\$').hasMatch;

  /// The change of the files [paths], which read [texts], by all [edits]; `null` when one does not
  /// fit or two overlap.
  static ProjectChange? _changeOf(
    Iterable<String> paths,
    Map<String, String> texts,
    List<_Edits> edits, {
    ({String from, String to})? fileRename,
  }) {
    final steps = <FileChangeStep>[];
    for (final path in paths) {
      final before = texts[path]!;
      final lines = TextLines(before);
      final all = <LspTextEdit>[];
      for (final (files, fits) in edits) {
        for (final edit in files[path] ?? const <LspTextEdit>[]) {
          final replaced = lines.textIn(edit.range);
          if (replaced == null || !fits(replaced)) return null;
          all.add(edit);
        }
      }
      if (_overlap(all)) return null;
      steps.add((
        from: path,
        to: path == fileRename?.from ? fileRename!.to : path,
        before: before,
        after: withTextEdits(before, all),
      ));
    }
    return ProjectChange(steps);
  }

  static bool _overlap(List<LspTextEdit> edits) {
    final ordered = inTextOrder(edits, (edit) => edit.range);
    return ordered.indexed
        .skip(1)
        .any(
          (entry) => comparePositions(entry.$2.range.start, ordered[entry.$1 - 1].range.end) < 0,
        );
  }
}

/// Edits by file, and which text they may replace.
typedef _Edits = (Map<String, List<LspTextEdit>> files, bool Function(String replaced) fits);

/// [edits], none overlapping, in [text], every other character as it is, its line breaks included.
String withTextEdits(String text, List<LspTextEdit> edits) {
  final lines = TextLines(text);
  final result = StringBuffer();
  var done = 0;
  for (final LspTextEdit(:range, :newText) in inTextOrder(edits, (edit) => edit.range)) {
    result
      ..write(text.substring(done, lines.offsetOf(range.start)))
      ..write(newText);
    done = lines.offsetOf(range.end);
  }
  result.write(text.substring(done));
  return '$result';
}

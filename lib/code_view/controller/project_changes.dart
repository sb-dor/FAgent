import 'dart:async';
import 'dart:io' as io;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_format.dart';
import 'package:flutter_code_agent/code_view/controller/code_tabs_controller.dart';
import 'package:flutter_code_agent/code_view/data/code_files_repository.dart';
import 'package:flutter_code_agent/code_view/models/code_file.dart';
import 'package:flutter_code_agent/code_view/models/project_change.dart';
import 'package:l/l.dart';
import 'package:path/path.dart' as p;
import 'package:re_editor/re_editor.dart';

/// A file of a change that is being made: the document that shows it, if any, and what is on disk.
/// Without `onDisk` the document has unsaved edits, and only its text is changed.
typedef _Found = ({FileChangeStep step, CodeDocument? document, FileContent? onDisk});

/// How the text of an open file gets there: its editor may have the step already.
enum _Way { apply, undo, redo }

/// A change that can be undone or redone.
final class _Kept {
  _Kept(this.change);

  final ProjectChange change;

  /// Documents whose next undo or redo is the editor's.
  final Set<CodeDocument> released = <CodeDocument>{};

  /// [CodeDocument.edits] when the change was undone, for the files open then: with an edit since,
  /// the next redo is not that of the change.
  final Map<CodeDocument, int> edits = <CodeDocument, int>{};
}

/// {@template project_changes}
/// Changes of several files of one project, each made in all of them or in none, and their undo.
///
/// The files on disk are written first and put back when one fails. The open documents come last, all
/// at once and only when nobody typed in them meanwhile, so an editor never shows a change that is
/// taken back.
/// {@endtemplate}
final class ProjectChanges {
  /// {@macro project_changes}
  ProjectChanges({required this._files, required this._tabs, required this._root});

  final ICodeFilesRepository _files;
  final CodeTabsController _tabs;
  final String _root;

  /// Changes that can be undone at most.
  static const int kept = 10;

  /// The changes made, the newest last.
  final List<_Kept> _done = <_Kept>[];

  /// The changes undone, the last one undone last.
  final List<_Kept> _undone = <_Kept>[];

  /// Told after a file got another name, open or not.
  void Function(String from, String to)? onRenamed;

  /// A change is being made: another one is refused.
  bool get busy => _running != null;
  Completer<void>? _running;

  /// Completes when no change is being made.
  Future<void> get idle => _running?.future ?? Future<void>.value();

  bool _disposed = false;

  /// The text of [path] now: of its tab when it is open, with the line break it is saved with, else
  /// of the disk.
  ///
  /// Throws what [ICodeFilesRepository.read] throws for a file that is gone or not text.
  Future<String> textOf(String path) async =>
      _documentOf(path)?.editing.text ?? (await _files.read(path)).text;

  /// [textOf], or `null` when the file is gone or not text.
  Future<String?> textOrNull(String path) => _orNull(() => textOf(path));

  /// Makes [change] in all its files, or in none and says why. It can be undone unless it is one
  /// file that keeps its name: there the editor's own undo does it.
  Future<ProjectChangeResult> apply(ProjectChange change) => _make(change, _Way.apply, () {
    if (change.files.every((step) => step.from == step.to) && change.files.length < 2) return;
    _keep(_done, _Kept(change));
  });

  /// The newest change that [document] is still as it left it; `null` without one.
  ProjectChange? undoable(CodeDocument document) =>
      _last(_done, document, (step) => (step.to, step.after))?.change;

  /// The last change undone that [document] is still as the undo left it; `null` without one, or
  /// when the document was edited since.
  ProjectChange? redoable(CodeDocument document) {
    final kept = _last(_undone, document, (step) => (step.from, step.before));
    return (kept?.edits[document] ?? 0) == document.edits ? kept?.change : null;
  }

  /// Takes [change] back in all its files, or in none and says why.
  Future<ProjectChangeResult> undo(ProjectChange change) =>
      _make(change.reversed, _Way.undo, () => _move(change, _done, _undone));

  /// Makes the undone [change] again in all its files, or in none and says why.
  Future<ProjectChangeResult> redo(ProjectChange change) =>
      _make(change, _Way.redo, () => _move(change, _undone, _done));

  /// [document] goes its own way: its next ⌘Z is the editor's (after a refused undo), until [change]
  /// is undone or redone from another file.
  void release(CodeDocument document, ProjectChange change) {
    for (final kept in <_Kept>[..._done, ..._undone]) {
      if (identical(kept.change, change)) kept.released.add(document);
    }
  }

  /// The newest of [changes] that left [document] as it is, unless it was released from that one.
  _Kept? _last(
    List<_Kept> changes,
    CodeDocument document,
    (String path, String text) Function(FileChangeStep step) leftBy,
  ) {
    if (changes.isEmpty || document.kind != CodeDocumentKind.text) return null;
    final shown = _linesOf(document);
    final found = changes.reversed.where(
      (kept) => kept.change.files.any((step) {
        final (path, text) = leftBy(step);
        return path == document.path && withLineFeeds(text) == shown;
      }),
    );
    final last = found.firstOrNull;
    return last == null || last.released.contains(document) ? null : last;
  }

  void _keep(List<_Kept> changes, _Kept change) {
    changes.add(change);
    if (changes.length > kept) changes.removeAt(0);
  }

  void _move(ProjectChange change, List<_Kept> from, List<_Kept> to) {
    final index = from.indexWhere((kept) => identical(kept.change, change));
    if (index < 0) return;
    from.removeAt(index);
    final moved = _Kept(change);
    for (final step in change.files) {
      if (_documentOf(step.from) case final document?) moved.edits[document] = document.edits;
    }
    _keep(to, moved);
  }

  /// The tab that shows [path] as text to edit.
  CodeDocument? _documentOf(String path) => _tabs.tabs
      .where((tab) => tab.path == path && tab.kind == CodeDocumentKind.text && !tab.readOnly)
      .firstOrNull;

  /// The text of [document] with `\n` for every line break, folded lines included.
  static String _linesOf(CodeDocument document) =>
      document.editing.codeLines.asString(TextLineBreak.lf);

  /// Makes [change], then calls [remember]; one at a time, and none after [dispose].
  Future<ProjectChangeResult> _make(ProjectChange change, _Way way, VoidCallback remember) async {
    if (busy || _disposed) return (refusal: const FilesChanged(<String>[]), unsaved: 0);
    final running = _running = Completer<void>();
    final writing = _Writing(_files);
    final held = <CodeDocument>{};
    Future<void> hold() => Future.wait(<Future<void>>[
      for (final step in change.files)
        for (final path in <String>{step.from, step.to})
          if (_documentOf(path) case final document? when held.add(document)) document.hold(),
    ]);
    // A file can be opened during the writes too.
    void holdOpened() => hold().ignore();
    _tabs.addListener(holdOpened);
    var done = false;
    try {
      await hold();
      final (found, refusal) = await _check(change);
      if (refusal != null) return (refusal: refusal, unsaved: 0);
      final failed = await writing.write(found);
      final shown = failed == null ? _shownNow(found) : const <_Found>[];
      if (failed ?? _editedMeanwhile(shown) case WriteFailed(
        :final path,
        :final reason,
        :final changedMeanwhile,
      )) {
        final notPutBack = await writing.putBack();
        return (
          refusal: WriteFailed(
            path,
            reason,
            changedMeanwhile: changedMeanwhile,
            notPutBack: notPutBack,
          ),
          unsaved: 0,
        );
      }
      // Until [remember] nothing is awaited: no edit can come between.
      done = true;
      final replaced = _show(shown, writing.stamps, way);
      for (final (:from, :to, before: _, after: _) in change.files) {
        if (from != to && !_disposed) onRenamed?.call(from, to);
      }
      remember();
      await replaced;
      return (
        refusal: null,
        unsaved: _tabs.tabs.where((tab) => tab.unsaved && _isIn(change, tab)).length,
      );
    } finally {
      try {
        // After an error that has no name here; else nothing is left to put back.
        if (!done) await writing.putBack();
      } finally {
        _tabs.removeListener(holdOpened);
        for (final document in held) {
          document.letGo(restored: writing.restored[document.path]);
        }
        _running = null;
        running.complete();
      }
    }
  }

  static bool _isIn(ProjectChange change, CodeDocument document) =>
      change.files.any((step) => step.to == document.path);

  /// What [change] finds in its files, or why it cannot be made.
  Future<(List<_Found>, ProjectChangeRefusal?)> _check(ProjectChange change) async {
    const nothing = <_Found>[];
    for (final (:from, :to, before: _, after: _) in change.files) {
      if (!await isInProject(from) || !await isInProject(to)) {
        return (nothing, WriteFailed(from, 'Outside the project'));
      }
      if (from != to && await isTaken(to, by: from)) return (nothing, FileExists(to));
    }
    final found = <_Found>[];
    final changed = <String>[];
    for (final step in change.files) {
      final document = _documentOf(step.from);
      final onDisk = await _orNull(() => _files.read(step.from));
      if (document == null) {
        if (onDisk?.text != step.before) changed.add(step.from);
        found.add((step: step, document: null, onDisk: onDisk));
        continue;
      }
      final text = _linesOf(document);
      final saved =
          onDisk != null && onDisk.stamp == document.stamp && withLineFeeds(onDisk.text) == text;
      if (text != withLineFeeds(step.before) ||
          (!saved && (!document.unsaved || step.from != step.to))) {
        changed.add(step.from);
      }
      found.add((step: step, document: document, onDisk: saved ? onDisk : null));
    }
    return changed.isEmpty ? (found, null) : (nothing, FilesChanged(changed));
  }

  /// Whether [path] is in the project, with its links followed too: a write goes to where they lead.
  Future<bool> isInProject(String path) async =>
      p.isWithin(_root, path) &&
      p.isWithin(await _files.realPath(_root), await _files.realPath(path));

  /// Whether another file than [by] is called [path], or a tab still has the text of a deleted one.
  Future<bool> isTaken(String path, {required String by}) async {
    if (_tabs.tabs.any((tab) => tab.path == path)) return true;
    if (await _files.stamp(path) == null) return false;
    // Where letter case is ignored, the file itself answers to its new name.
    return path.toLowerCase() != by.toLowerCase() ||
        await _files.realPath(path) != await _files.realPath(by);
  }

  /// What [read] gives; `null` when its file is gone, cannot be read or is not text.
  static Future<T?> _orNull<T extends Object>(Future<T> Function() read) async {
    try {
      return await read();
    } on io.FileSystemException {
      return null;
    } on FileNotTextException {
      return null;
    } on FileTooLargeException {
      return null;
    }
  }

  /// [found] with the documents that show the files now that they are written. One can have been
  /// opened meanwhile, under either name: when it was read before the write it needs the change like
  /// the others, else it has it already.
  List<_Found> _shownNow(List<_Found> found) => <_Found>[
    for (final (:step, :document, :onDisk) in found)
      for (final shown in <CodeDocument>{
        if (onDisk != null)
          for (final path in <String>[step.from, step.to])
            if (_documentOf(path) case final opened? when opened.stamp == onDisk.stamp) opened,
        ?document,
      })
        (step: step, document: shown, onDisk: onDisk),
  ];

  /// The first open file that is not as it was checked, now that all others are written.
  static WriteFailed? _editedMeanwhile(List<_Found> found) {
    for (final (:step, :document, :onDisk) in found) {
      if (document == null) continue;
      // Its tab was closed: a file that was written is complete without it.
      if (document.disposed && onDisk != null) continue;
      if (document.disposed || _linesOf(document) != withLineFeeds(step.before)) {
        return WriteFailed(step.from, 'Edited meanwhile', changedMeanwhile: true);
      }
    }
    return null;
  }

  /// Shows the change in the open files, all before this returns; [stamps] are those of the files
  /// written.
  Future<void> _show(List<_Found> found, Map<String, FileStamp> stamps, _Way way) async {
    final replaced = <Future<void>>[];
    for (final (:step, :document, :onDisk) in found) {
      if (document != null && !document.disposed) {
        _showText(document, withLineFeeds(step.after), way);
        if (onDisk != null) {
          final stamp = stamps[step.from]!;
          document.markSaved(stamp);
          if (document.path != step.to) {
            final content = FileContent(text: document.editing.text, stamp: stamp);
            replaced.add(_tabs.replaceFile(document.path, step.to, content: content));
          }
        }
      }
    }
    await Future.wait(replaced);
  }

  /// Gives [document] the text [wanted] in one step: the editor's own undo or redo when that leads
  /// there, so its older steps stay as they are, else as an edit of the app.
  static void _showText(CodeDocument document, String wanted, _Way way) {
    final editing = document.editing;
    // Empty: a snippet that is being filled in ends, it must not write into the new text.
    const edits = <LspTextEdit>[];
    if (_linesOf(document) == wanted) return;
    document.changeAsApp(edits, () {
      switch (way) {
        case _Way.apply:
          break;
        case _Way.undo:
          _step(document, wanted, () => editing.canUndo, editing.undo, editing.redo);
        case _Way.redo:
          _step(document, wanted, () => editing.canRedo, editing.redo, editing.undo);
      }
    });
    final text = _linesOf(document);
    if (text == wanted) return;
    document.changeAsApp(edits, () => applyTextEdits(editing, _editsBetween(text, wanted)));
  }

  /// Goes one [step] of the editor, and past those that only moved the caret; [back] again when that
  /// does not lead to [wanted].
  static void _step(
    CodeDocument document,
    String wanted,
    bool Function() canStep,
    VoidCallback step,
    VoidCallback back,
  ) {
    final from = _linesOf(document);
    var steps = 0;
    while (canStep() && _linesOf(document) == from) {
      step();
      steps++;
    }
    if (_linesOf(document) == wanted) return;
    for (; steps > 0; steps--) {
      back();
    }
  }

  /// Edits that make [after] of [before], small ones so that the caret stays on its code: one for
  /// each line that differs, or a single one when lines were added or removed.
  static List<LspTextEdit> _editsBetween(String before, String after) {
    final old = before.split('\n');
    final lines = after.split('\n');
    if (old.length == lines.length) {
      return <LspTextEdit>[
        for (final (line, text) in old.indexed)
          if (text != lines[line])
            () {
              final (start, end) = _sameEnds(text, lines[line]);
              return LspTextEdit(
                range: LspRange(
                  start: LspPosition(line: line, character: start),
                  end: LspPosition(line: line, character: text.length - end),
                ),
                newText: lines[line].substring(start, lines[line].length - end),
              );
            }(),
      ];
    }
    final (start, end) = _sameEnds(before, after);
    LspPosition position(int offset) {
      final above = before.substring(0, offset).split('\n');
      return LspPosition(line: above.length - 1, character: above.last.length);
    }

    return <LspTextEdit>[
      LspTextEdit(
        range: LspRange(start: position(start), end: position(before.length - end)),
        newText: after.substring(start, after.length - end),
      ),
    ];
  }

  /// How many characters [a] and [b] have in common at the start, and after that at the end.
  static (int, int) _sameEnds(String a, String b) {
    final shorter = math.min(a.length, b.length);
    var start = 0;
    while (start < shorter && a.codeUnitAt(start) == b.codeUnitAt(start)) {
      start++;
    }
    var end = 0;
    while (end < shorter - start &&
        a.codeUnitAt(a.length - 1 - end) == b.codeUnitAt(b.length - 1 - end)) {
      end++;
    }
    return (start, end);
  }

  /// No change is made from now on; one that is being made ends.
  void dispose() => _disposed = true;
}

/// Writes the files of one change to disk, and puts them back.
final class _Writing {
  _Writing(this._files);

  final ICodeFilesRepository _files;

  /// The stamp of each file as [write] left it, by its path before the change.
  final Map<String, FileStamp> stamps = <String, FileStamp>{};

  /// The files that [putBack] gave their old text again, by the same path.
  final Map<String, FileContent> restored = <String, FileContent>{};

  /// What takes back the writes so far, in their order, each with the file's path before the change.
  final List<(String, Future<void> Function())> _back = <(String, Future<void> Function())>[];

  /// Writes [found], first the renamed file, then those that are not open, then the open ones; stops
  /// at the first that fails.
  Future<WriteFailed?> write(List<_Found> found) async {
    int order(_Found file) => file.step.from != file.step.to
        ? 0
        : file.document == null
        ? 1
        : 2;
    final ordered = found.indexed.toList()
      ..sort((a, b) {
        final byKind = order(a.$2).compareTo(order(b.$2));
        return byKind != 0 ? byKind : a.$1.compareTo(b.$1);
      });
    for (final (_, (:step, :document, :onDisk)) in ordered) {
      if (onDisk == null) continue;
      try {
        await _writeFile(step, document, onDisk);
      } on FileChangedOnDiskException {
        return WriteFailed(step.from, 'Changed on disk meanwhile', changedMeanwhile: true);
      } on io.FileSystemException catch (error) {
        return WriteFailed(step.from, describeFileError(error));
      } on io.IOException catch (error) {
        return WriteFailed(step.from, '$error');
      }
    }
    return null;
  }

  Future<void> _writeFile(FileChangeStep step, CodeDocument? document, FileContent onDisk) async {
    final (:from, :to, :before, :after) = step;
    if (from != to) {
      await _files.rename(from, to);
      _back.add((from, () => _files.rename(to, from)));
    }
    if (after == before) {
      final now = await _files.stamp(to);
      if (now != onDisk.stamp) throw FileChangedOnDiskException(to, now);
      stamps[from] = onDisk.stamp;
      return;
    }
    // An open file is saved with one line break, as always.
    final text = document == null
        ? after
        : withLineFeeds(after).replaceAll('\n', document.editing.options.lineBreak.value);
    final written = stamps[from] = await _files.write(to, text, expected: onDisk.stamp);
    _back.add((
      from,
      () async {
        final stamp = await _files.write(to, onDisk.text, expected: written);
        restored[from] = FileContent(text: onDisk.text, stamp: stamp);
      },
    ));
  }

  /// Takes back what was written, the last first, each once. Returns the files, by their paths
  /// before the change, for which that failed, because somebody wrote them since or they cannot be
  /// written: see [WriteFailed.notPutBack].
  Future<List<String>> putBack() async {
    final failed = <String>{};
    void fail(String path, Object error) {
      failed.add(path);
      l.w('ProjectChanges | $path was not put back: $error');
    }

    while (_back.isNotEmpty) {
      final (path, back) = _back.removeLast();
      try {
        await back();
      } on FileChangedOnDiskException catch (error) {
        fail(path, error);
      } on io.IOException catch (error) {
        fail(path, error);
      }
    }
    return failed.toList();
  }
}

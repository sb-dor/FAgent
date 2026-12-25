import 'dart:async';
import 'dart:io' as io;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_closing_label.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/code_view/controller/closing_labels.dart';
import 'package:flutter_code_agent/code_view/controller/code_editing.dart';
import 'package:flutter_code_agent/code_view/controller/same_text.dart';
import 'package:flutter_code_agent/code_view/data/code_files_repository.dart';
import 'package:flutter_code_agent/code_view/models/code_file.dart';
import 'package:path/path.dart' as p;
import 'package:re_editor/re_editor.dart';

/// How the Code view shows a file.
enum CodeDocumentKind {
  /// Text in the editor.
  text,

  /// A picture, read-only.
  image,

  /// Binary or not UTF-8.
  notText,

  /// Over [CodeFilesRepositoryImpl.maxBytes].
  tooLarge,

  /// It could not be read (no permission); [CodeDocument.error] says why.
  unreadable,
}

/// Opens every folded block of [editing], so visible lines are document lines again.
void unfoldAllChunks(CodeLineEditingController editing) {
  var folded = true;
  while (folded) {
    folded = false;
    for (var i = editing.codeLines.length - 1; i >= 0; i--) {
      if (editing.codeLines[i].chunkParent) {
        editing.expandChunk(i);
        folded = true;
      }
    }
  }
}

/// What the system says about a failed read or write.
String describeFileError(io.FileSystemException error) => error.osError?.message ?? error.message;

/// Extensions shown as pictures.
const Set<String> codeImageExtensions = <String>{'png', 'jpg', 'jpeg', 'gif', 'webp'};

/// {@template code_document}
/// One open file of the Code view: its text and undo history in [editing], what it was on disk,
/// and whether it has unsaved edits. The editor widget is only a view on it, so switching tabs keeps
/// the caret, the scroll and the undo history.
/// {@endtemplate}
final class CodeDocument extends ChangeNotifier {
  CodeDocument._({
    required this.path,
    required this.kind,
    required this._files,
    required this.editing,
    this.readOnly = false,
    this.stamp,
    this._error,
  }) : _saved = editing.codeLines {
    editing.addListener(_onEdit);
  }

  /// The text file [path] with the [content] read from it, or written to it, just now.
  factory CodeDocument.read(
    String path,
    FileContent content, {
    required ICodeFilesRepository files,
    bool readOnly = false,
  }) {
    late final CodeDocument document;
    return document = CodeDocument._(
      path: path,
      kind: CodeDocumentKind.text,
      files: files,
      editing: CodeEditing(
        delegate: CodeLineEditingController(
          codeLines: CodeLines.fromText(content.text),
          options: CodeLineOptions(lineBreak: lineBreakOf(content.text)),
          // The controller takes its span builder once; the editor sets [decorator] later.
          spanBuilder:
              ({
                required context,
                required index,
                required codeLine,
                required textSpan,
                required style,
              }) =>
                  document.decorator?.call(
                    context: context,
                    index: index,
                    codeLine: codeLine,
                    textSpan: textSpan,
                    style: style,
                  ) ??
                  textSpan,
        ),
      ),
      readOnly: readOnly,
      stamp: content.stamp,
    );
  }

  /// Opens [path]: reads a text file, classifies the rest. A [readOnly] document is never edited,
  /// saved or reloaded (a file outside the project).
  ///
  /// Throws [io.PathNotFoundException] when the file does not exist.
  static Future<CodeDocument> open(
    String path, {
    required ICodeFilesRepository files,
    bool readOnly = false,
  }) async {
    CodeDocument other(CodeDocumentKind kind, [String? error]) => CodeDocument._(
      path: path,
      kind: kind,
      files: files,
      editing: CodeLineEditingController(),
      readOnly: readOnly,
      error: error,
    );

    final extension = p.extension(path).replaceFirst('.', '').toLowerCase();
    if (codeImageExtensions.contains(extension)) return other(CodeDocumentKind.image);
    final FileContent content;
    try {
      content = await files.read(path);
    } on FileNotTextException {
      return other(CodeDocumentKind.notText);
    } on FileTooLargeException {
      return other(CodeDocumentKind.tooLarge);
    } on io.PathNotFoundException {
      rethrow;
    } on io.FileSystemException catch (error) {
      return other(CodeDocumentKind.unreadable, describeFileError(error));
    }
    return CodeDocument.read(path, content, files: files, readOnly: readOnly);
  }

  /// Draws something over the highlighted lines (the analysis's underlines); set by the editor.
  CodeLineSpanBuilder? decorator;

  /// The analysis's errors and warnings of this file.
  ValueListenable<List<DartDiagnostic>> get diagnostics => _diagnostics;
  final ValueNotifier<List<DartDiagnostic>> _diagnostics = ValueNotifier<List<DartDiagnostic>>(
    const <DartDiagnostic>[],
  );

  /// Errors among [diagnostics].
  int get errorCount => _diagnostics.value.where((d) => d.severity == DartSeverity.error).length;

  /// Warnings among [diagnostics].
  int get warningCount =>
      _diagnostics.value.where((d) => d.severity == DartSeverity.warning).length;

  /// Takes the analysis's [diagnostics] of this file and redraws the lines.
  void setDiagnostics(List<DartDiagnostic> diagnostics) {
    if (_disposed || listEquals(diagnostics, _diagnostics.value)) return;
    _diagnostics.value = List<DartDiagnostic>.unmodifiable(diagnostics);
    editing.forceRepaint();
    notifyListeners();
  }

  /// What the closing brackets close, by document line (`// Column`); it moves with the edits. Empty
  /// while [labelsShown] is off.
  ValueListenable<Map<int, String>> get labels => _labels;
  final ClosingLabels _labels = ClosingLabels();

  /// Takes the server's closing [labels] of the text as it is now.
  void setLabels(List<DartClosingLabel> labels) {
    if (_disposed || readOnly) return;
    _labels.take(labels, editing.codeLines);
  }

  /// Whether there are [labels] (the app setting); turned on again, the last ones of the server come
  /// back.
  bool get labelsShown => _labels.shown;
  set labelsShown(bool value) => _labels.show(editing.codeLines, shown: value);

  /// The line break the file mostly uses, so new lines match it.
  @visibleForTesting
  static TextLineBreak lineBreakOf(String text) {
    final crlf = '\r\n'.allMatches(text).length;
    final lf = '\n'.allMatches(text).length - crlf;
    final cr = '\r'.allMatches(text).length - crlf;
    if (crlf > lf && crlf >= cr) return TextLineBreak.crlf;
    if (cr > lf && cr > crlf) return TextLineBreak.cr;
    return TextLineBreak.lf;
  }

  final ICodeFilesRepository _files;

  /// The file's absolute path.
  final String path;

  /// How the file is shown.
  final CodeDocumentKind kind;

  /// A file outside the project: shown to read and navigate, never edited, saved or reloaded.
  final bool readOnly;

  /// Opens every folded block, so visible lines are document lines again (LSP positions count
  /// the latter).
  void unfoldAll() => unfoldAllChunks(editing);

  /// The editor's text, selection and undo history.
  final CodeLineEditingController editing;

  /// The edits the app makes in the text (formatting) while the listeners of [editing] run, in the
  /// coordinates before them. Empty for a reload, where anything can change; `null` when it is not
  /// the app that edits.
  List<LspTextEdit>? get appEdits => _appEdits;
  List<LspTextEdit>? _appEdits;

  /// Runs [change], which makes [edits] in the text, with [appEdits] set to them.
  void changeAsApp(List<LspTextEdit> edits, VoidCallback change) {
    _appEdits = edits;
    try {
      change();
    } finally {
      _appEdits = null;
    }
  }

  /// The file on disk when it was last read or written; a save expects it unchanged.
  FileStamp? stamp;

  /// The text at the last read or save.
  CodeLines _saved;

  /// Whether the text differs from the last read or save; undoing back to it clears this, and a
  /// fold is no edit.
  bool get dirty => _dirty;
  bool _dirty = false;

  /// Whether something would be lost without a save.
  bool get unsaved => _dirty;

  /// The file changed on disk while this document has unsaved edits.
  bool get changedOnDisk => _changedOnDisk;
  bool _changedOnDisk = false;

  /// The file is gone from disk; the text stays and a save creates it again.
  bool get deleted => _deleted;
  bool _deleted = false;

  /// Why the last save or read failed; `null` once it works.
  String? get error => _error;
  String? _error;

  /// The file on disk that [changedOnDisk] is about; [keepMine] makes the next save expect it, so
  /// a later change asks again.
  FileStamp? _diskStamp;

  /// Completed when the save that is running ends; `null` without one.
  Completer<void>? _saving;

  /// A change on disk nobody looked at yet; during a save, a [hold] or a look at an earlier one it
  /// waits until that is over.
  FileChangeKind? _changeMeanwhile;

  /// [_followDisk] is running.
  bool _following = false;

  /// Completed by [letGo]; `null` when nothing holds the document.
  Completer<void>? _held;

  /// Whether a [hold] is on: an edit now would stop the change it is for.
  bool get held => _held != null;

  /// Until [letGo] the app writes the file itself, as one of several: a change on disk is looked
  /// at only then, and a [save] waits for it. Completes when a save that was running has ended.
  Future<void> hold() {
    _held ??= Completer<void>();
    return _saving?.future ?? Future<void>.value();
  }

  /// Ends [hold]; [restored] is the file on disk when it was written and has its old text again.
  ///
  /// Its stamp is taken only by a document that was read or saved with that very text: one opened
  /// during the write can have the other text, and a save of it must be refused.
  void letGo({FileContent? restored}) {
    final held = _held;
    if (held == null) return;
    _held = null;
    if (restored != null &&
        CodeLines.fromText(restored.text).asString(TextLineBreak.lf) ==
            _saved.asString(TextLineBreak.lf)) {
      stamp = restored.stamp;
    }
    held.complete();
    if (_disposed) return;
    if (_changeMeanwhile case final change?) {
      _changeMeanwhile = null;
      onDiskChange(change).ignore();
    }
  }

  /// The file on disk is [stamp] and has the text of the editor: the app wrote it during a [hold].
  void markSaved(FileStamp stamp) {
    this.stamp = stamp;
    _saved = editing.codeLines;
    _dirty = false;
    _changedOnDisk = false;
    _deleted = false;
    _diskStamp = null;
    _error = null;
    notifyListeners();
  }

  /// [CodeEditing.edits] of the text.
  int get edits => switch (editing) {
    final CodeEditing editing => editing.edits,
    _ => 0,
  };

  /// Its tab was closed: the document cannot be shown again.
  bool get disposed => _disposed;
  bool _disposed = false;

  void _onEdit() {
    if (readOnly) return;
    final codeLines = editing.codeLines;
    _labels.follow(codeLines);
    final dirty = !isSameText(codeLines, _saved);
    if (dirty == _dirty) return;
    _dirty = dirty;
    notifyListeners();
  }

  /// Writes the text to disk.
  ///
  /// Throws [FileChangedOnDiskException] when the file changed since it was read (or came back
  /// after it was deleted), unless [overwrite]; the document is then [changedOnDisk]. Other
  /// failures are kept in [error] and the document stays unsaved. A document without edits that is
  /// still on disk is not written.
  Future<void> save({bool overwrite = false}) async {
    if (kind != CodeDocumentKind.text || readOnly) return;
    while (_held != null) {
      await _held!.future;
    }
    // Closed before this save began to write: its edits were saved by then or thrown away.
    if (_disposed || _saving != null) return;
    if (!_dirty && !_deleted && !overwrite) return;
    final saving = _saving = Completer<void>();
    final codeLines = editing.codeLines;
    try {
      var expected = stamp;
      if (overwrite) {
        expected = null;
      } else if (_deleted) {
        // A deleted file is written only while it is still gone: one that came back is someone
        // else's.
        final current = await _files.stamp(path);
        if (current != null) throw FileChangedOnDiskException(path, current);
        expected = null;
      }
      final written = await _files.write(path, editing.text, expected: expected);
      stamp = written;
      _saved = codeLines;
      _diskStamp = null;
      _changedOnDisk = false;
      _deleted = false;
      _error = null;
      _dirty = !isSameText(editing.codeLines, _saved);
    } on FileChangedOnDiskException catch (error) {
      // The watch may not have told yet (or never will: a link's target outside the project).
      _changeMeanwhile = null;
      _markChanged(error.actual);
      rethrow;
    } on io.FileSystemException catch (error) {
      _error = describeFileError(error);
    } finally {
      _saving = null;
      saving.complete();
    }
    if (_disposed) return;
    notifyListeners();
    if (_changeMeanwhile case final change?) {
      _changeMeanwhile = null;
      await onDiskChange(change);
    }
  }

  /// The file on disk is [actual] (gone when `null`) and not what the unsaved edits started from.
  void _markChanged(FileStamp? actual) {
    if (_disposed) return;
    if (actual == null) {
      _deleted = true;
      _changedOnDisk = false;
    } else {
      _deleted = false;
      _diskStamp = actual;
      _changedOnDisk = true;
    }
    notifyListeners();
  }

  /// Replaces the text with the file on disk, keeping the caret where it still fits.
  Future<void> reloadFromDisk() async {
    await _reload(followDisk: false);
    // It can have changed again during the read, when the edits were still there to keep.
    if (!_disposed) await onDiskChange(FileChangeKind.modified);
  }

  /// Reads the file and shows it. Following the disk on its own ([followDisk]), the reload gives
  /// way to edits typed while the file was read: they stay, and the document is [changedOnDisk].
  Future<void> _reload({required bool followDisk}) async {
    if (kind != CodeDocumentKind.text) return;
    final before = stamp;
    final FileContent content;
    try {
      content = await _files.read(path);
    } on Object catch (error) {
      if (_disposed) return;
      _error = error is io.FileSystemException ? describeFileError(error) : '$error';
      notifyListeners();
      return;
    }
    if (_disposed) return;
    if (followDisk && _isOvertaken(before)) return;
    if (followDisk && _dirty) {
      _markChanged(content.stamp);
      return;
    }
    final selection = editing.selection;
    final read = CodeLines.fromText(content.text);
    changeAsApp(const <LspTextEdit>[], () => editing.text = content.text);
    final last = editing.lineCount - 1;
    if (selection.extentIndex <= last && selection.baseIndex <= last) {
      // The lines can be shorter now.
      int inLine(int index, int offset) => math.min(offset, editing.codeLines[index].text.length);
      editing.selection = selection.copyWith(
        baseOffset: inLine(selection.baseIndex, selection.baseOffset),
        extentOffset: inLine(selection.extentIndex, selection.extentOffset),
      );
    }
    stamp = content.stamp;
    // What was read, not what the editor has by now: a listener can have changed it.
    _dirty = !isSameText(editing.codeLines, read);
    _saved = _dirty ? read : editing.codeLines;
    _changedOnDisk = false;
    _deleted = false;
    _diskStamp = null;
    _error = null;
    notifyListeners();
  }

  /// Keeps the unsaved edits over the changed file: the next save overwrites that version of it,
  /// and a later change asks again.
  void keepMine() {
    stamp = _diskStamp ?? stamp;
    _diskStamp = null;
    _changedOnDisk = false;
    notifyListeners();
  }

  /// The file changed on disk: a document without edits follows it, one with edits is marked
  /// [changedOnDisk]; the app's own write (same stamp) changes nothing.
  ///
  /// Changes are looked at one after the other: of two reads at once the older text could come last.
  Future<void> onDiskChange(FileChangeKind change) async {
    if (kind != CodeDocumentKind.text || readOnly) return;
    _changeMeanwhile = change;
    if (_following) return;
    _following = true;
    try {
      while (_changeMeanwhile != null && !_disposed && _saving == null && _held == null) {
        _changeMeanwhile = null;
        await _followDisk();
      }
    } finally {
      _following = false;
    }
  }

  /// Whether the file was read or written by the app since its [stamp] was [before], or is just
  /// now: what was found on disk meanwhile can be older than that, and is looked at again.
  bool _isOvertaken(FileStamp? before) {
    if (stamp == before && _saving == null && _held == null) return false;
    _changeMeanwhile ??= FileChangeKind.modified;
    return true;
  }

  /// Compares the file on disk with [stamp] and does what [onDiskChange] says.
  Future<void> _followDisk() async {
    final before = stamp;
    final current = await _files.stamp(path);
    if (_disposed || _isOvertaken(before)) return;
    if (current == null) {
      if (_deleted) return;
      _deleted = true;
      notifyListeners();
      return;
    }
    if (current == stamp && !_deleted) return;
    if (_dirty) {
      _markChanged(current);
      return;
    }
    await _reload(followDisk: true);
  }

  @override
  void dispose() {
    _disposed = true;
    _diagnostics.dispose();
    _labels.dispose();
    editing
      ..removeListener(_onEdit)
      ..dispose();
    super.dispose();
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_signature.dart';
import 'package:flutter_code_agent/code_view/controller/caret_surroundings.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/completion_requests.dart';
import 'package:flutter_code_agent/code_view/data/dart_analysis_repository.dart';
import 'package:re_editor/re_editor.dart';

/// {@template code_signature_controller}
/// The parameter hints of one Dart tab: after typing or a completion that leaves `(` or `,` before
/// the caret (or on ⇧⌘Space) it asks the analysis for the signature of the call around the caret,
/// and while one is shown again after every edit and caret move. The signature shown stays until
/// the answer comes; one that arrives after another edit or move is dropped.
/// {@endtemplate}
final class CodeSignatureController extends ChangeNotifier {
  /// {@macro code_signature_controller}
  CodeSignatureController({required this._document, required this._analysis}) {
    _remember();
    _editing.addListener(_onEditing);
  }

  final CodeDocument _document;
  final IDartAnalysisRepository _analysis;

  CodeLineEditingController get _editing => _document.editing;

  /// The signature of the call around the caret; `null` while no card shows.
  DartSignature? get signature => _signature;
  DartSignature? _signature;

  /// An answer that can open the card is on its way, or will be asked for after the pause.
  bool get asking => _wanted && _signature == null;

  /// The card is open or may open: edits and caret moves ask again.
  bool _wanted = false;

  /// The text and the caret the last change left, to tell typing from a move or another edit.
  late CodeLines _lines;
  late CodeLineSelection _selection;
  late CaretSurroundings _around;

  Timer? _delay;

  /// Grows with every edit, move, request and dismissal; an older answer is dropped.
  int _newest = 0;

  void _onEditing() {
    if (identical(_editing.codeLines, _lines) && _editing.selection == _selection) return;
    final before = _lines;
    // An edit of the app can look like typing: a wrap that puts `,` before the caret.
    final typed = _document.appEdits == null && _editing.isTypedSince(before, _around);
    _remember();
    if (!_selection.isCollapsed) {
      dismiss();
      return;
    }
    // Folding the lines the caret is on puts it at the end of the first one, as if typed there.
    if (typed && _isAfterOpening() && _hiddenLines(before) == _hiddenLines(_lines)) _wanted = true;
    if (_wanted) _askSoon();
  }

  void _remember() {
    _lines = _editing.codeLines;
    _selection = _editing.selection;
    _around = _editing.surroundings;
  }

  static int _hiddenLines(CodeLines lines) => lines.lineCount - lines.length;

  /// Whether `(` or `,` is right before the caret.
  bool _isAfterOpening() {
    final before = _editing.beforeCaret;
    return before.endsWith('(') || before.endsWith(',');
  }

  void _askSoon() {
    _newest++;
    _delay?.cancel();
    _delay = Timer(CompletionRequests.requestDelay, () => _ask().ignore());
  }

  /// A completion was accepted: opens the card when that left the caret right after `(` or `,`.
  void offer() {
    if (!_selection.isCollapsed || !_isAfterOpening()) return;
    _wanted = true;
    _askSoon();
  }

  /// Asks for the call around the caret now (⇧⌘Space), whatever is before it.
  void trigger() {
    _wanted = true;
    _ask().ignore();
  }

  Future<void> _ask() async {
    _delay?.cancel();
    final request = ++_newest;
    final answer = await _analysis.signature(
      _document.path,
      _editing.text,
      LspPosition(line: _editing.caretLine, character: _editing.selection.extentOffset),
    );
    if (request != _newest) return;
    _wanted = answer != null;
    _show(answer);
  }

  void _show(DartSignature? signature) {
    if (signature == null && _signature == null) return;
    _signature = signature;
    notifyListeners();
  }

  /// Closes the card; an answer still on the way does not open it again.
  void dismiss() {
    _drop();
    _show(null);
  }

  void _drop() {
    _newest++;
    _delay?.cancel();
    _wanted = false;
  }

  @override
  void dispose() {
    _drop();
    _editing.removeListener(_onEditing);
    super.dispose();
  }
}

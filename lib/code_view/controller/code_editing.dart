import 'package:flutter/widgets.dart';
import 'package:re_editor/re_editor.dart';

/// {@template code_editing}
/// The editor's controller with the app's own changes as undo steps that later typing does not
/// join.
///
/// The editor puts all typing on one line into the last undo step, also when that step is a change
/// the app made there (formatting, a completion, a fix): one ⌘Z would take back both.
/// {@endtemplate}
final class CodeEditing extends CodeLineEditingControllerDelegate {
  /// {@macro code_editing}
  CodeEditing({required super.delegate}) {
    _counted = codeLines;
    addListener(_count);
  }

  /// How often the text changed (a fold counts too), undoing and redoing left out: as long as this
  /// stays the same, what was undone can be redone.
  int get edits => _edits;
  int _edits = 0;
  late CodeLines _counted;

  /// An undo or a redo is running.
  bool _stepping = false;

  void _count() {
    if (identical(codeLines, _counted)) return;
    _counted = codeLines;
    if (!_stepping) _edits++;
  }

  @override
  void undo() => _step(super.undo);

  @override
  void redo() => _step(super.redo);

  void _step(VoidCallback step) {
    _stepping = true;
    step();
    _stepping = false;
  }

  /// The last step is a change of the app: the next typing begins a new one.
  bool _stepEnded = false;

  @override
  void runRevocableOp(VoidCallback op) {
    final before = codeLines;
    super.runRevocableOp(op);
    // An empty operation only clears the editor's mark for a new step.
    if (!identical(codeLines, before)) _stepEnded = true;
  }

  @override
  void replaceSelection(String replacement, [CodeLineSelection? selection]) =>
      runRevocableOp(() => super.replaceSelection(replacement, selection));

  @override
  set text(String value) => runRevocableOp(() => super.text = value);

  /// The keyboard's input. One that leaves the text as it is (the caret, a composing range) makes
  /// no step.
  @override
  void edit(TextEditingValue newValue) {
    final typed = !selection.isSameLine || newValue.text != startLine.text;
    if (!_stepEnded || !typed) return super.edit(newValue);
    _stepEnded = false;
    super.runRevocableOp(() => super.edit(newValue));
  }
}

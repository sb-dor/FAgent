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
  CodeEditing({required super.delegate});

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

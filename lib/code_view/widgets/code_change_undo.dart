import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/project_changes.dart';
import 'package:flutter_code_agent/code_view/models/project_change.dart';
import 'package:flutter_code_agent/code_view/widgets/code_when_action.dart';
import 'package:re_editor/re_editor.dart';

/// {@template code_change_undo}
/// Around the editor [child] of [document]: ⌘Z and ⇧⌘Z are about one of [changes], in all its files,
/// while the document is as that one left it. Else they are the editor's.
///
/// While files are written the keys do nothing. After a refusal the next ⌘Z changes this file only,
/// which leaves half a change: so it has to be pressed again, a key that is still held does not
/// count.
/// {@endtemplate}
class CodeChangeUndo extends StatefulWidget {
  /// {@macro code_change_undo}
  const CodeChangeUndo({
    required this.document,
    required this.changes,
    required this.onUndo,
    required this.child,
    super.key,
  });

  /// The file in the editor.
  final CodeDocument document;

  /// The changes of several files of the project.
  final ProjectChanges? changes;

  /// Takes a change back in all its files, or makes it again with `redo`; `false` when that was
  /// refused.
  final Future<bool> Function(ProjectChange change, {required bool redo})? onUndo;

  /// The editor.
  final Widget child;

  @override
  State<CodeChangeUndo> createState() => _CodeChangeUndoState();
}

class _CodeChangeUndoState extends State<CodeChangeUndo> {
  /// The key that was refused is still held.
  bool _refused = false;

  static final Set<LogicalKeyboardKey> _modifiers = <LogicalKeyboardKey>{
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
  };

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  /// Hears of every key before the editor does, and takes none. ⌘ and ⇧ can change while Z is held.
  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent && !_modifiers.contains(event.logicalKey)) _refused = false;
    return false;
  }

  bool get _busy => widget.changes?.busy ?? false;

  /// The change the key is about now; `null` when it is the editor's.
  ProjectChange? _changeFor({required bool redo}) => widget.document.editing.isComposing
      ? null
      : redo
      ? widget.changes?.redoable(widget.document)
      : widget.changes?.undoable(widget.document);

  Future<void> _undo({required bool redo}) async {
    final onUndo = widget.onUndo;
    final change = _changeFor(redo: redo);
    if (_busy || _refused || onUndo == null || change == null) return;
    if (!await onUndo(change, redo: redo)) _refused = true;
  }

  CodeWhenAction<T> _action<T extends Intent>({required bool redo}) => CodeWhenAction<T>(
    enabled: () => _busy || _refused || _changeFor(redo: redo) != null,
    onInvoke: (_) {
      _undo(redo: redo).ignore();
      return null;
    },
  );

  @override
  Widget build(BuildContext context) => Actions(
    actions: <Type, Action<Intent>>{
      CodeShortcutUndoIntent: _action<CodeShortcutUndoIntent>(redo: false),
      CodeShortcutRedoIntent: _action<CodeShortcutRedoIntent>(redo: true),
    },
    child: widget.child,
  );
}

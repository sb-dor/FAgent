import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/code_view/widgets/code_caret_place.dart';
import 'package:re_editor/re_editor.dart';

/// Whether nothing in the app has the focus. When the window loses it, the root scope gets it.
bool get isFocusNowhere {
  final focus = FocusManager.instance;
  return focus.primaryFocus == null || focus.primaryFocus == focus.rootScope;
}

/// What a field over the code, which reads [value], does with the keys all of them have: Enter
/// submits, Esc closes, Tab and ⌘. go no further. `null` for any other key.
KeyEventResult? handleCodeFieldKey(
  KeyEvent event, {
  required TextEditingValue value,
  required VoidCallback onSubmit,
  required VoidCallback onClose,
}) {
  if (event is KeyUpEvent) return KeyEventResult.ignored;
  // The keys are the input method's while it composes a word.
  if (value.isComposingRangeValid) return KeyEventResult.skipRemainingHandlers;
  final pressed = event is KeyDownEvent;
  switch (event.logicalKey) {
    case LogicalKeyboardKey.escape:
      if (pressed) onClose();
    case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
      if (pressed) onSubmit();
    case LogicalKeyboardKey.tab:
      break;
    // Not taken, macOS would turn it into "cancel" for the field.
    case LogicalKeyboardKey.period when HardwareKeyboard.instance.isMetaPressed:
      break;
    default:
      return null;
  }
  return KeyEventResult.handled;
}

/// What a [CodeFieldOverlay] gives its content: the size of the `overlay`, the `place` in it where
/// the field belongs, `close`, which a tap outside calls, and `region`, which has to be around the
/// content but inside its `Positioned`.
typedef CodeFieldFrame = ({
  Size overlay,
  CodeCaretPlace place,
  VoidCallback close,
  Widget Function(Widget content) region,
});

/// {@template code_field_overlay}
/// Shows something with a text field over [child], the editor, while [isOpen]. Whatever closes it,
/// the editor gets the focus back, unless something else in the app has taken it: that closes it
/// too, as a scroll of the code by hand does.
///
/// It is around the editor's shortcuts, so the keys of the field do not reach them.
/// {@endtemplate}
class CodeFieldOverlay extends StatefulWidget {
  /// {@macro code_field_overlay}
  const CodeFieldOverlay({
    required this.controller,
    required this.isOpen,
    required this.onDismiss,
    required this.editorFocus,
    required this.moves,
    required this.placeIn,
    required this.builder,
    required this.child,
    super.key,
  });

  /// Notifies when [isOpen] or the content changes.
  final Listenable controller;

  /// Whether the content is wanted.
  final ValueGetter<bool> isOpen;

  /// Closes it: [isOpen] is `false` after this.
  final VoidCallback onDismiss;

  /// The focus of the code.
  final FocusNode editorFocus;

  /// Notifies when the place may be elsewhere on the screen.
  final Listenable moves;

  /// The place of the field in the overlay's box; `null` without an editor on the screen.
  final CodeCaretPlace? Function(RenderBox overlay) placeIn;

  /// Builds the content, a `Positioned`.
  final Widget Function(BuildContext context, CodeFieldFrame frame) builder;

  /// The editor.
  final Widget child;

  @override
  State<CodeFieldOverlay> createState() => _CodeFieldOverlayState();
}

class _CodeFieldOverlayState extends State<CodeFieldOverlay> {
  final OverlayPortalController _overlay = OverlayPortalController();

  /// Around the content: has the focus while the field has it.
  final FocusNode _focus = FocusNode(canRequestFocus: false, skipTraversal: true);

  bool _open = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onController);
    FocusManager.instance.addListener(_onPrimaryFocus);
  }

  @override
  void didUpdateWidget(CodeFieldOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.controller, widget.controller)) return;
    oldWidget.controller.removeListener(_onController);
    widget.controller.addListener(_onController);
    _onController();
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onPrimaryFocus);
    widget.controller.removeListener(_onController);
    _focus.dispose();
    super.dispose();
  }

  /// Whether the line where the field goes can be seen.
  bool get _isLineInView {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    return overlay != null && (widget.placeIn(overlay)?.isLineInView ?? false);
  }

  void _onController() {
    final open = widget.isOpen();
    final opened = open && !_open;
    final closed = !open && _open;
    _open = open;
    if (closed) {
      if (_focus.hasFocus || isFocusNowhere) widget.editorFocus.requestFocus();
      // A page that covers the code closes the field during a build, when an overlay cannot be
      // hidden; there is nothing in it any more.
      if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _hide());
      } else {
        _hide();
      }
    } else if (opened) {
      if ((widget.editorFocus.hasFocus || isFocusNowhere) && _isLineInView) {
        _overlay.show();
      } else {
        // The user went elsewhere, or scrolled the line away, while the answer was on its way.
        widget.onDismiss();
      }
    }
  }

  void _hide() {
    if (mounted && !_open && _overlay.isShowing) _overlay.hide();
  }

  void _onPrimaryFocus() {
    if (_open && !_focus.hasFocus && !isFocusNowhere) widget.onDismiss();
  }

  /// The wheel, the trackpad: a scroll the app makes to show the caret has no direction.
  bool _onScroll(UserScrollNotification notification) {
    if (_open && notification.direction != ScrollDirection.idle) widget.onDismiss();
    return false;
  }

  /// After the press is through: whatever takes the focus on it keeps it, and the editor, which
  /// gives up its own on a press elsewhere, does not lose what it gets back here.
  void _close() => scheduleMicrotask(() {
    if (mounted && _open) widget.onDismiss();
  });

  Widget _buildContent(BuildContext context) {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    final place = overlay == null ? null : widget.placeIn(overlay);
    if (overlay == null || place == null) return const SizedBox.shrink();
    return Stack(
      children: <Widget>[
        widget.builder(context, (
          overlay: overlay.size,
          place: place,
          close: _close,
          // In the editor's tap group: a click on the content is not one outside the editor.
          region: (content) => CodeEditorTapRegion(
            child: Focus(focusNode: _focus, child: content),
          ),
        )),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _overlay,
    overlayChildBuilder: (context) => Positioned.fill(
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) => _open
            ? ListenableBuilder(
                listenable: widget.moves,
                builder: (context, _) => _buildContent(context),
              )
            : const SizedBox.shrink(),
      ),
    ),
    child: NotificationListener<UserScrollNotification>(
      onNotification: _onScroll,
      // Its own node: one node can be the parent of one overlay only, and the editor has overlays too.
      child: Semantics(container: true, child: widget.child),
    ),
  );
}

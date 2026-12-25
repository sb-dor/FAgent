import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';
import 'package:flutter_code_agent/_core/localization/generated/generated_localization.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/code_view/controller/code_rename_controller.dart';
import 'package:flutter_code_agent/code_view/models/rename_plan.dart';
import 'package:flutter_code_agent/code_view/widgets/code_caret_place.dart';
import 'package:flutter_code_agent/code_view/widgets/code_field_overlay.dart';
import 'package:flutter_code_agent/code_view/widgets/code_rename_field.dart';
import 'package:re_editor/re_editor.dart';

/// What the editor says for [notice].
String codeRenameNoticeText(GeneratedLocalization localization, CodeRenameNotice notice) =>
    switch (notice) {
      CodeRenameNotice.nothing => localization.codeRenameNothing,
      CodeRenameNotice.readOnly => localization.codeReadOnly,
      CodeRenameNotice.generated => localization.codeRenameGenerated,
      CodeRenameNotice.failed => localization.codeSearchFailed,
      CodeRenameNotice.starting => localization.codeAnalyzing,
      CodeRenameNotice.unavailable => localization.codeAnalysisUnavailable,
      CodeRenameNotice.changed => localization.codeRenameChanged,
    };

/// F2: rename the name at the caret.
final class _RenameIntent extends Intent {
  const _RenameIntent();
}

/// {@template code_rename_overlay}
/// Renames on F2 in [child], the editor of one Dart file: shows the [CodeRenameField] of
/// [controller] with its text where the name is in the code (a [CodeFieldOverlay]), and hands on
/// what the server finds.
/// {@endtemplate}
class CodeRenameOverlay extends StatefulWidget {
  /// {@macro code_rename_overlay}
  const CodeRenameOverlay({
    required this.controller,
    required this.editorFocus,
    required this.scroll,
    required this.moves,
    required this.metrics,
    required this.placeOf,
    required this.isBusy,
    required this.onOpen,
    required this.onMessage,
    required this.onRename,
    required this.child,
    super.key,
  });

  /// The rename of the tab; `null` for a file that is only shown to read.
  final CodeRenameController? controller;

  /// The focus of the code.
  final FocusNode editorFocus;

  /// The scrollers of the code.
  final CodeScrollController scroll;

  /// Notifies when the name may be elsewhere on the screen.
  final Listenable moves;

  /// Sizes of the code.
  final CodeMetrics metrics;

  /// The place of a range in the overlay's box, of the caret without one; `null` when it is not on
  /// the screen.
  final CodeCaretPlace? Function(RenderBox overlay, LspRange? range) placeOf;

  /// Whether files are written: F2 and Enter do nothing then.
  final ValueGetter<bool> isBusy;

  /// F2 asks for the field: what is in its way closes.
  final VoidCallback onOpen;

  /// Says why nothing is renamed.
  final ValueChanged<String> onMessage;

  /// Prepares the rename the field found; gives what goes on with it, `null` when nothing does.
  final Future<VoidCallback?> Function(CodeRenameFound found)? onRename;

  /// The editor.
  final Widget child;

  @override
  State<CodeRenameOverlay> createState() => _CodeRenameOverlayState();
}

class _CodeRenameOverlayState extends State<CodeRenameOverlay> {
  final TextEditingController _name = TextEditingController();
  bool _open = false;

  static final Set<LogicalKeyboardKey> _enters = <LogicalKeyboardKey>{
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
  };

  /// The Enter that is down, or was last, is not the code's. One that is down already chose this
  /// file in a list, or renamed it.
  bool _isEnterElsewhere = HardwareKeyboard.instance.logicalKeysPressed.any(_enters.contains);

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_onEarlyKey);
    widget.controller?.addListener(_onController);
  }

  @override
  void didUpdateWidget(CodeRenameOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.controller, widget.controller)) return;
    oldWidget.controller?.removeListener(_onController);
    widget.controller?.addListener(_onController);
    _onController();
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onEarlyKey);
    widget.controller?.removeListener(_onController);
    _name.dispose();
    super.dispose();
  }

  /// Keeps an Enter from the code that is not meant for it. The one that sends the name, or closes
  /// the list, is often still down when the code has the focus again: its repeats would break the
  /// line. Another one while the rename is prepared or written would do that too, and so stop it.
  ///
  /// Asked before the focus tree, where the editor is the first to take the key.
  KeyEventResult _onEarlyKey(KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (_enters.contains(event.logicalKey)) {
      final inCode = widget.editorFocus.hasFocus;
      if (event is KeyDownEvent) {
        _isEnterElsewhere = !inCode || (widget.controller?.preparing ?? false) || widget.isBusy();
      }
      if (inCode && _isEnterElsewhere) return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  RenderBox? get _overlay => Overlay.of(context).context.findRenderObject() as RenderBox?;

  CodeCaretPlace? _placeOf(LspRange? range) => switch (_overlay) {
    final overlay? => widget.placeOf(overlay, range),
    null => null,
  };

  /// The field begins with the old name, selected. That name is brought into view: the one of a
  /// class can be far above the caret in its constructor.
  void _onController() {
    final controller = widget.controller;
    final open = controller?.open ?? false;
    if (controller != null && open && !_open) {
      final CodeRenameController(:name, :range) = controller;
      _name.value = TextEditingValue(
        text: name,
        selection: TextSelection(baseOffset: 0, extentOffset: name.length),
      );
      // Not when the user scrolled the caret away while the answer was on its way.
      if (_placeOf(null)?.isLineInView ?? false) _reveal(_placeOf(range));
    }
    _open = open;
  }

  /// Scrolls until [place] is in view: at once, while the editor's own way takes some frames and
  /// would go back to the caret.
  void _reveal(CodeCaretPlace? place) {
    if (place == null) return;
    final (caret: name, :view) = place;
    if (name.top < view.top || name.bottom > view.bottom) {
      _scrollBy(widget.scroll.verticalScroller, name.center.dy - view.center.dy);
    }
    if (name.left < view.left || name.left > view.right) {
      _scrollBy(widget.scroll.horizontalScroller, name.left - view.center.dx);
    }
  }

  static void _scrollBy(ScrollController scroller, double delta) {
    if (!scroller.hasClients) return;
    final position = scroller.position;
    position.jumpTo(
      (position.pixels + delta).clamp(position.minScrollExtent, position.maxScrollExtent),
    );
  }

  /// Opens the field over the name at the caret, or says why there is none.
  Future<void> _show() async {
    if (widget.isBusy()) return;
    final controller = widget.controller;
    if (controller == null) {
      widget.onMessage(Localization.of(context).codeReadOnly);
      return;
    }
    widget.onOpen();
    widget.editorFocus.requestFocus();
    _reveal(_placeOf(null));
    final (:notice, :message) = await controller.show();
    if (!mounted) return;
    if (message != null) widget.onMessage(message);
    _say(notice);
  }

  /// Looks for what [name] changes and hands that on: it is for the text of this moment.
  Future<void> _submit(String name) async {
    final controller = widget.controller;
    final onRename = widget.onRename;
    if (controller == null || onRename == null) return;
    final answer = await controller.submit(name);
    if (!mounted || answer == null) return;
    _say(answer.notice);
    if (answer.found case final found?) (await controller.prepare(found, onRename))?.call();
  }

  void _say(CodeRenameNotice? notice) {
    if (!mounted || notice == null) return;
    widget.onMessage(codeRenameNoticeText(Localization.of(context), notice));
  }

  Widget _buildField(CodeRenameController controller, CodeFieldFrame frame) => ListenableBuilder(
    listenable: _name,
    builder: (context, _) {
      final (:overlay, :place, :close, :region) = frame;
      final (caret: name, :view) = place;
      final width = math.min(
        CodeRenameField.widthFor(widget.metrics.widthOf(_name.text)),
        overlay.width,
      );
      final top = name.top - CodeRenameField.inset.dy;
      final bottom = name.bottom + CodeRenameField.inset.dy;
      final isMessageBelow = bottom + CodeRenameField.messageHeight <= overlay.height;
      return Positioned(
        // Not over the line numbers when the name begins left of what is scrolled into view.
        left: (math.max(name.left, view.left) - CodeRenameField.inset.dx).clamp(
          0,
          overlay.width - width,
        ),
        top: isMessageBelow ? math.max(0, top) : null,
        bottom: isMessageBelow ? null : math.max(0, overlay.height - bottom),
        child: region(
          CodeRenameField(
            controller: controller,
            name: _name,
            width: width,
            style: widget.metrics.style,
            isMessageBelow: isMessageBelow,
            onSubmit: (name) => _submit(name).ignore(),
            onClose: close,
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final editor = Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.f2): _RenameIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _RenameIntent: CallbackAction<_RenameIntent>(
            onInvoke: (_) {
              _show().ignore();
              return null;
            },
          ),
        },
        child: widget.child,
      ),
    );
    final controller = widget.controller;
    if (controller == null) return editor;
    return CodeFieldOverlay(
      controller: controller,
      isOpen: () => controller.open,
      onDismiss: controller.dismiss,
      editorFocus: widget.editorFocus,
      moves: widget.moves,
      placeIn: (overlay) => controller.open ? widget.placeOf(overlay, controller.range) : null,
      builder: (context, frame) => _buildField(controller, frame),
      child: editor,
    );
  }
}

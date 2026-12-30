import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/dart_analysis/analyzed_files.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/code_view/controller/code_actions_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_navigation_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_rename_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_signature_controller.dart';
import 'package:flutter_code_agent/code_view/controller/dart_analysis_controller.dart';
import 'package:flutter_code_agent/code_view/controller/dart_completion_controller.dart';
import 'package:flutter_code_agent/code_view/controller/project_changes.dart';
import 'package:flutter_code_agent/code_view/models/project_change.dart';
import 'package:flutter_code_agent/code_view/models/rename_plan.dart';
import 'package:flutter_code_agent/code_view/widgets/code_actions_menu.dart';
import 'package:flutter_code_agent/code_view/widgets/code_caret_place.dart';
import 'package:flutter_code_agent/code_view/widgets/code_change_undo.dart';
import 'package:flutter_code_agent/code_view/widgets/code_closing_labels.dart';
import 'package:flutter_code_agent/code_view/widgets/code_completion_list.dart';
import 'package:flutter_code_agent/code_view/widgets/code_diagnostic_spans.dart';
import 'package:flutter_code_agent/code_view/widgets/code_find_panel.dart';
import 'package:flutter_code_agent/code_view/widgets/code_highlight.dart';
import 'package:flutter_code_agent/code_view/widgets/code_hover_card.dart';
import 'package:flutter_code_agent/code_view/widgets/code_light_bulb.dart';
import 'package:flutter_code_agent/code_view/widgets/code_line_numbers.dart';
import 'package:flutter_code_agent/code_view/widgets/code_link_line.dart';
import 'package:flutter_code_agent/code_view/widgets/code_message.dart';
import 'package:flutter_code_agent/code_view/widgets/code_pointer_position.dart';
import 'package:flutter_code_agent/code_view/widgets/code_rename_overlay.dart';
import 'package:flutter_code_agent/code_view/widgets/code_signature_card.dart';
import 'package:flutter_code_agent/code_view/widgets/code_when_action.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

/// {@template code_editor_view}
/// The editor on one text [document]: line numbers, folding, highlighting in the app's colors and
/// find (⌘F); for a Dart file with an [analysis], completion and parameter hints at the caret, the
/// hover card, and through [onJump] the declaration of a name or, on the declaration, its uses
/// (F12, ⌘-click), the class of its type (⇧⌘-click) and find references (⇧F12), the menu of
/// fixes and changes (⌘. or the light bulb left of the line numbers), and through [onRename] a new
/// name (F2); for `pubspec.yaml` the same without parameter hints, that menu and F2, and F12 and
/// both clicks go to the definition. While ⌘ is held, the Dart name under the pointer looks like a
/// link.
/// After a closing bracket of a Dart file a gray label says what it closes.
/// [find], [scroll] and [focus] belong to the document's tab, so they outlive this widget when
/// another tab is shown.
/// {@endtemplate}
class CodeEditorView extends StatefulWidget {
  /// {@macro code_editor_view}
  const CodeEditorView({
    required this.document,
    required this.find,
    required this.scroll,
    required this.focus,
    required this.onSave,
    this.analysis,
    this.onJump,
    this.onRename,
    this.changes,
    this.onUndo,
    this.messageInset,
    this.autofocus = true,
    this.revealCaret = true,
    super.key,
  });

  /// The shown file.
  final CodeDocument document;

  /// Find state of the tab.
  final CodeFindController find;

  /// Scroll position of the tab.
  final CodeScrollController scroll;

  /// Keyboard focus of the tab.
  final FocusNode focus;

  /// ⌘S inside the editor.
  final VoidCallback onSave;

  /// The project's Dart analysis; completion needs it and a file the server knows.
  final DartAnalysisController? analysis;

  /// Opens what a click, F12 or ⇧F12 found; `false` when nothing could be opened (the file is
  /// gone), so the editor says nothing was found.
  final Future<bool> Function(CodeJump jump)? onJump;

  /// Prepares the rename the field of F2 found, which shows as a search; gives what goes on with
  /// it (a question, the change), `null` when nothing does.
  final Future<VoidCallback?> Function(CodeRenameFound found)? onRename;

  /// The changes of several files: ⌘Z and ⇧⌘Z are theirs while [document] is as one left it.
  final ProjectChanges? changes;

  /// Takes a change of [changes] back in all its files, or makes it again with `redo`; `false` when
  /// that was refused.
  final Future<bool> Function(ProjectChange change, {required bool redo})? onUndo;

  /// The room at the bottom that messages of the whole Code view take: the editor's own go above
  /// them.
  final ValueListenable<double>? messageInset;

  /// Whether the editor takes the focus when it appears; a later change does nothing.
  final bool autofocus;

  /// Whether an editor that appears scrolls to the caret when that is out of view.
  final bool revealCaret;

  /// How long "No definition found" and the like stay; "Searching…" stays as long as the search.
  static const Duration messageDuration = Duration(seconds: 2);

  /// Font size of the code.
  static const double fontSize = 13;

  /// The editor's line height, as re_editor's default `fontHeight`.
  static const double lineHeight = 1.4;

  /// The editor's padding, as re_editor's default.
  static const double padding = 5;

  /// What a scrollbar takes at its edge: its width in re_editor and its margin.
  static const double scrollbarStrip = 10;

  @override
  State<CodeEditorView> createState() => _CodeEditorViewState();
}

/// ⌃Space: open the completion list.
final class _CompleteIntent extends Intent {
  const _CompleteIntent();
}

/// ⇧⌘Space: open the parameter hints.
final class _SignatureIntent extends Intent {
  const _SignatureIntent();
}

/// F12: go to definition, or to the uses on the definition itself.
final class _DefinitionIntent extends Intent {
  const _DefinitionIntent();
}

/// ⇧⌥F: format the file.
final class _FormatIntent extends Intent {
  const _FormatIntent();
}

/// ⇧F12: find references.
final class _ReferencesIntent extends Intent {
  const _ReferencesIntent();
}

/// ⌘.: open the menu of fixes and changes.
final class _ActionsIntent extends Intent {
  const _ActionsIntent();
}

/// Esc outside the editor's own handling: close the list or a card, or end the snippet.
final class _DismissIntent extends Intent {
  const _DismissIntent();
}

class _CodeEditorViewState extends State<CodeEditorView> {
  final GlobalKey _editorKey = GlobalKey();
  final GlobalKey _gutterKey = GlobalKey();
  final OverlayPortalController _overlay = OverlayPortalController();
  final OverlayPortalController _hoverOverlay = OverlayPortalController();
  final OverlayPortalController _signatureOverlay = OverlayPortalController();
  late final bool _autofocus = widget.autofocus;
  final CodeMetrics _metrics = CodeMetrics(
    const TextStyle(
      fontFamily: AppText.monoFamily,
      fontSize: CodeEditorView.fontSize,
      height: CodeEditorView.lineHeight,
    ),
  );

  /// The lines the editor has laid out, for the closing labels.
  final ValueNotifier<CodeIndicatorValueNotifier?> _lines =
      ValueNotifier<CodeIndicatorValueNotifier?>(null);
  DartCompletionController? _completion;
  CodeSignatureController? _signature;
  CodeNavigationController? _navigation;
  CodeActionsController? _actions;
  CodeRenameController? _rename;

  /// "No definition found" or the like at the bottom of the editor, for
  /// [CodeEditorView.messageDuration].
  String? _message;
  Timer? _messageTimer;

  /// The primary button is down with ⌘ held: where it went down, the name there and whether ⇧ was
  /// held too. A release at the same place is a click.
  ({int pointer, Offset at, LspPosition position, bool toType})? _press;

  /// Whether the menu of fixes was open when a button last went down.
  bool _pressedWithMenu = false;

  /// Where the pointer is while it is over the editor, global.
  Offset? _pointer;

  /// Whether ⌘ was held at the last key event.
  bool _commandHeld = HardwareKeyboard.instance.isMetaPressed;
  late final AppLifecycleListener _lifecycle;

  /// What moves the code under a resting pointer: both scrollers and the find panel. Listened to
  /// while there is a navigation.
  Listenable? _moves;

  @override
  void initState() {
    super.initState();
    widget.focus.addListener(_onFocus);
    FocusManager.instance.addListener(_onPrimaryFocus);
    HardwareKeyboard.instance.addHandler(_onKey);
    // After ⌘Tab the app does not hear that ⌘ was released.
    _lifecycle = AppLifecycleListener(onInactive: () => _navigation?.linkAt(null));
    _attach();
    if (widget.revealCaret) _revealCaret();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Another page covers the code: the workspace hides it with Offstage and a disabled TickerMode.
    if (TickerMode.valuesOf(context).enabled) return;
    _navigation?.dropJump();
    _actions?.dismiss();
    _rename?.dismiss();
  }

  @override
  void didUpdateWidget(CodeEditorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.focus, widget.focus)) {
      oldWidget.focus.removeListener(_onFocus);
      widget.focus.addListener(_onFocus);
    }
    if (!identical(oldWidget.document, widget.document) ||
        !identical(oldWidget.analysis, widget.analysis)) {
      _detach();
      _attach();
    }
    if (!identical(oldWidget.document, widget.document)) _revealCaret();
  }

  /// Without the focus the list and the parameter hints close: the overlay would show them over a
  /// page that hides the editor.
  void _onFocus() {
    if (widget.focus.hasFocus) return;
    _completion?.dismiss();
    _signature?.dismiss();
  }

  /// The focus went from the editor to something else in the app: what the user asked for before
  /// must not open now and take it. When the window loses the focus, the root scope gets it.
  void _onPrimaryFocus() {
    final focus = FocusManager.instance;
    final primary = focus.primaryFocus;
    if (widget.focus.hasFocus || primary == null || primary == focus.rootScope) return;
    _navigation?.dropJump();
    if (_rename?.asking ?? false) _rename?.dismiss();
  }

  void _attach() {
    final analysis = widget.analysis;
    if (analysis == null || !isAnalyzedFile(widget.document.path)) return;
    // A read-only file is never edited: no parameter hints, and no completion, which inserts text
    // past the editor's own read-only gate.
    if (!widget.document.readOnly) {
      // The hints first: they have to see what was typed before a snippet copies it into a mirror.
      if (isDartFile(widget.document.path)) {
        _signature = analysis.signatureFor(widget.document)..addListener(_onSignature);
        _actions = analysis.actionsFor(widget.document)..addListener(_onActions);
        _rename = analysis.renameFor(widget.document)..addListener(_onRename);
      }
      _completion = analysis.completionFor(widget.document)..addListener(_onCompletion);
    }
    _navigation = analysis.navigationFor(widget.document)..addListener(_onNavigation);
    _moves = Listenable.merge(<Listenable>[
      widget.scroll.verticalScroller,
      widget.scroll.horizontalScroller,
      widget.find,
    ])..addListener(_linkPointer);
    final document = widget.document;
    document.decorator =
        ({
          required context,
          required index,
          required codeLine,
          required textSpan,
          required style,
        }) => diagnosticSpans(
          textSpan: textSpan,
          // A folded block above hides lines: the diagnostics count document lines.
          line: switch (document.editing.codeLines.index2lineIndex(index)) {
            < 0 => index,
            final line => line,
          },
          diagnostics: document.diagnostics.value,
          colors: context.colors,
        );
    document.editing.forceRepaint();
  }

  /// Whether names are links now: ⌘ is held over a Dart file.
  bool get _linking => HardwareKeyboard.instance.isMetaPressed && isDartFile(widget.document.path);

  /// With ⌘ held and the window active, the name under the pointer is the link; else none is.
  void _linkPointer() {
    final pointer = _pointer;
    final active = switch (WidgetsBinding.instance.lifecycleState) {
      null || AppLifecycleState.resumed => true,
      _ => false,
    };
    _navigation?.linkAt(pointer != null && active && _linking ? _positionAt(pointer) : null);
  }

  /// ⌘ went down or up: the pointer need not move. The key is never taken.
  bool _onKey(KeyEvent event) {
    final held = HardwareKeyboard.instance.isMetaPressed;
    if (held == _commandHeld) return false;
    _commandHeld = held;
    if (_linking) _navigation?.cancelHover();
    _linkPointer();
    return false;
  }

  void _showMessage(String message) {
    if (!mounted) return;
    _messageTimer?.cancel();
    setState(() => _message = message);
    _messageTimer = Timer(CodeEditorView.messageDuration, _clearMessage);
  }

  void _clearMessage() {
    _messageTimer?.cancel();
    if (mounted && _message != null) setState(() => _message = null);
  }

  /// Opens what [ask] finds, or says that there is nothing or that the search did not finish.
  Future<void> _jump(Future<CodeJump?> Function(CodeNavigationController navigation) ask) async {
    final navigation = _navigation;
    final onJump = widget.onJump;
    if (navigation == null || onJump == null) return;
    _clearMessage();
    final jump = await ask(navigation);
    if (!mounted || jump == null) return;
    final localization = Localization.of(context);
    if (jump.failed) {
      _showMessage(localization.codeSearchFailed);
      return;
    }
    final missing = switch (jump.kind) {
      CodeJumpKind.definitions => localization.codeNoDefinition,
      CodeJumpKind.typeDefinitions => localization.codeNoClass,
      CodeJumpKind.references => localization.codeNoReferences,
    };
    if (jump.locations.isEmpty) {
      _showMessage(missing);
      return;
    }
    final opened = await onJump(jump);
    if (!opened) _showMessage(missing);
  }

  /// The menu takes the place of everything else at the caret.
  void _onActions() {
    if (!(_actions?.open ?? false)) return;
    _completion?.dismiss();
    _signature?.dismiss();
    _navigation?.dismissHover();
  }

  /// The field takes the place of everything else at the caret.
  void _onRename() {
    if (!(_rename?.open ?? false)) return;
    _completion?.dismiss();
    _signature?.dismiss();
    _navigation?.dismissHover();
  }

  /// Opens the menu of fixes and changes at the caret, or says why there is none.
  Future<void> _openActions() async {
    if (widget.document.readOnly) {
      _showMessage(Localization.of(context).codeReadOnly);
      return;
    }
    final actions = _actions;
    if (actions == null) return;
    _clearMessage();
    _rename?.dismiss();
    widget.focus.requestFocus();
    widget.document.editing.makeCursorCenterIfInvisible();
    _showNotice(await actions.show());
  }

  /// A click on the light bulb. One that closed the menu, as every press outside it does, does not
  /// open it again.
  void _onBulb() {
    if (_pressedWithMenu) return;
    // After a press the editor asks for the focus once more in a future of its own: that would
    // close the menu.
    Future<void>(() async {
      if (mounted) await _openActions();
    }).ignore();
  }

  void _showNotice(CodeActionsNotice? notice) {
    if (!mounted || notice == null) return;
    _showMessage(codeActionsNoticeText(Localization.of(context), notice));
  }

  /// Applies what a [choice] in the menu gives: its edits are for the text of this moment.
  Future<void> _change(Future<CodeActionsOutcome> choice) async {
    final completion = _completion;
    final (:edits, :notice, :message) = await choice;
    if (!mounted || !identical(completion, _completion)) return;
    completion?.applyEdits(edits);
    // A command takes time: the focus can be elsewhere by now.
    _onFocus();
    if (message != null) _showMessage(message);
    _showNotice(notice);
  }

  void _onPointerMove(PointerMoveEvent event) {
    // A drag goes on outside the editor.
    if (_pointer == null) return;
    _pointer = event.position;
    _linkPointer();
  }

  /// The name is read here, before the editor gets the event: it can scroll to the caret it puts.
  void _onPointerDown(PointerDownEvent event) {
    _press = null;
    _pressedWithMenu = _actions?.open ?? false;
    final keyboard = HardwareKeyboard.instance;
    if (event.kind != PointerDeviceKind.mouse ||
        event.buttons != kPrimaryButton ||
        !keyboard.isMetaPressed) {
      return;
    }
    final position = _positionAt(event.position);
    if (position == null) return;
    _press = (
      pointer: event.pointer,
      at: event.position,
      position: position,
      toType: keyboard.isShiftPressed,
    );
  }

  /// A ⌘-click: the editor has put the caret on the clicked name by the next frame.
  void _onPointerUp(PointerUpEvent event) {
    final press = _press;
    _press = null;
    if (press == null ||
        press.pointer != event.pointer ||
        (event.position - press.at).distance > kPrecisePointerPanSlop) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (press.toType && isDartFile(widget.document.path)) {
        // With ⇧ the editor has extended the selection to the click.
        final editing = widget.document.editing;
        editing.selection = CodeLineSelection.collapsed(
          index: editing.selection.extentIndex,
          offset: editing.selection.extentOffset,
        );
      }
      _jump((navigation) => navigation.jumpFrom(press.position, toType: press.toType)).ignore();
    });
    // The caret moved on the press, so the release alone draws nothing: without a frame of its own
    // the jump would wait for the caret to blink.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _onNavigation() {
    if (!mounted) return;
    final showing = _navigation?.hover != null;
    if (showing && !_hoverOverlay.isShowing) {
      _hoverOverlay.show();
    } else if (!showing && _hoverOverlay.isShowing) {
      _hoverOverlay.hide();
    }
    setState(() {});
  }

  /// The card itself listens to the controller; here it only comes and goes.
  void _onSignature() {
    if (!mounted) return;
    final showing = _signature?.signature != null;
    if (showing && !_signatureOverlay.isShowing) {
      _navigation?.dismissHover();
      _signatureOverlay.show();
    } else if (!showing && _signatureOverlay.isShowing) {
      _signatureOverlay.hide();
    }
  }

  /// The document position under a pointer at [global]; `null` when no text is there.
  LspPosition? _positionAt(Offset global) {
    final editor = _editorBox;
    if (editor == null || !editor.attached) return null;
    final gutter = _gutterKey.currentContext?.findRenderObject() as RenderBox?;
    final vertical = widget.scroll.verticalScroller;
    final horizontal = widget.scroll.horizontalScroller;
    return codePositionAt(
      widget.document.editing,
      editor.globalToLocal(global),
      gutterWidth: gutter?.size.width ?? 0,
      metrics: _metrics,
      padding: CodeEditorView.padding,
      scrollX: horizontal.hasClients ? horizontal.offset : 0,
      scrollY: vertical.hasClients ? vertical.offset : 0,
      topInset: _findHeight,
    );
  }

  RenderBox? get _editorBox => _editorKey.currentContext?.findRenderObject() as RenderBox?;

  double get _gutterWidth =>
      (_gutterKey.currentContext?.findRenderObject() as RenderBox?)?.size.width ?? 0;

  /// Where [range] is in the editor's box now; `null` when a folded block hides it.
  Rect? _rectOf(LspRange range) {
    final vertical = widget.scroll.verticalScroller;
    final horizontal = widget.scroll.horizontalScroller;
    return codeRangeRect(
      widget.document.editing,
      range,
      gutterWidth: _gutterWidth,
      metrics: _metrics,
      padding: CodeEditorView.padding,
      scrollX: horizontal.hasClients ? horizontal.offset : 0,
      scrollY: vertical.hasClients ? vertical.offset : 0,
      topInset: _findHeight,
    );
  }

  /// Where the code is in the editor's box now, for the closing labels.
  CodeLinesPlace _placeOfLines() {
    final CodeScrollController(horizontalScroller: horizontal, verticalScroller: vertical) =
        widget.scroll;
    final left = _gutterWidth;
    final Size(:width, :height) = _editorBox?.size ?? Size.zero;
    bool scrolls(ScrollController scroller) =>
        scroller.hasClients && scroller.position.maxScrollExtent > 0;
    return (
      left: left,
      right: scrolls(vertical) ? width - CodeEditorView.scrollbarStrip : width,
      bottom: scrolls(horizontal) ? height - CodeEditorView.scrollbarStrip : height,
      lineStart: left + CodeEditorView.padding - (horizontal.hasClients ? horizontal.offset : 0),
      findPanel: codeFindPanelRect(widget.find.value, width, readOnly: widget.document.readOnly),
    );
  }

  /// Where the name [link] is in the editor now; `null` when a folded block hides it.
  CodeLinkPlace? _placeOfLink(LspRange link) {
    final name = _rectOf(link);
    return name == null ? null : (name: name, code: Offset(_gutterWidth, _findHeight));
  }

  /// Where [range] is in [overlay], the caret without one, and the part of the editor with code.
  CodeCaretPlace? _placeOf(RenderBox overlay, LspRange? range) {
    final caret = _placeIn(overlay);
    if (caret == null) return null;
    final code = Rect.fromLTRB(
      caret.view.left + _gutterWidth,
      caret.view.top,
      caret.view.right,
      caret.view.bottom,
    );
    if (range == null) return (caret: caret.caret, view: code);
    final name = _rectOf(range)?.shift(caret.view.topLeft - Offset(0, _findHeight));
    return name == null ? null : (caret: name, view: code);
  }

  /// The pointer moved over the editor: the hover card is about the name under it. None opens over
  /// the parameter hints or beside the menu or the rename field, nor while names are links.
  void _onPointerHover(PointerHoverEvent event) {
    _pointer = event.position;
    _linkPointer();
    final navigation = _navigation;
    if (_hintsInView || (_actions?.open ?? false) || (_rename?.open ?? false)) {
      navigation?.dismissHover();
      return;
    }
    navigation?.pointerAt(_positionAt(event.position), event.position, opens: !_linking);
  }

  void _onPointerExit(PointerExitEvent _) {
    _pointer = null;
    _navigation
      ?..linkAt(null)
      ..pointerLeft();
  }

  Widget _buildHover(BuildContext overlayContext) {
    final navigation = _navigation;
    final hover = navigation?.hover;
    final overlay = Overlay.of(overlayContext).context.findRenderObject() as RenderBox?;
    if (navigation == null || hover == null || overlay == null) return const SizedBox.shrink();
    final at = overlay.globalToLocal(hover.anchor);
    final left = at.dx.clamp(
      0.0,
      (overlay.size.width - CodeHoverCard.maxWidth).clamp(0.0, double.infinity),
    );
    // Below the pointer, above it when there is no room for the tallest card.
    final below = at.dy + 18;
    final top = below + CodeHoverCard.maxHeight > overlay.size.height
        ? (at.dy - 6 - CodeHoverCard.maxHeight).clamp(0.0, double.infinity)
        : below;
    return Positioned(
      left: left,
      top: top,
      child: CodeEditorTapRegion(
        child: CodeHoverCard(
          info: hover,
          onEnter: navigation.keepHover,
          onExit: navigation.pointerLeft,
        ),
      ),
    );
  }

  void _detach() {
    _moves?.removeListener(_linkPointer);
    _moves = null;
    _completion
      ?..removeListener(_onCompletion)
      ..dispose();
    _completion = null;
    _signature
      ?..removeListener(_onSignature)
      ..dispose();
    _signature = null;
    _actions
      ?..removeListener(_onActions)
      ..dispose();
    _actions = null;
    _rename
      ?..removeListener(_onRename)
      ..dispose();
    _rename = null;
    _navigation
      ?..removeListener(_onNavigation)
      ..dispose();
    _navigation = null;
    if (_overlay.isShowing) _overlay.hide();
    if (_hoverOverlay.isShowing) _hoverOverlay.hide();
    if (_signatureOverlay.isShowing) _signatureOverlay.hide();
    widget.document.decorator = null;
  }

  /// The list itself listens to the controller; here it only comes and goes, so that a change of it
  /// does not build the editor again.
  void _onCompletion() {
    if (!mounted) return;
    final open = _completion?.open ?? false;
    if (open && !_overlay.isShowing) {
      _overlay.show();
    } else if (!open && _overlay.isShowing) {
      _overlay.hide();
    }
  }

  /// A file opened at a line before the editor was laid out scrolls there once it is.
  void _revealCaret() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) widget.document.editing.makeCursorCenterIfInvisible();
  });

  @override
  void dispose() {
    _messageTimer?.cancel();
    HardwareKeyboard.instance.removeHandler(_onKey);
    _lifecycle.dispose();
    widget.focus.removeListener(_onFocus);
    FocusManager.instance.removeListener(_onPrimaryFocus);
    _detach();
    _metrics.dispose();
    _lines.dispose();
    super.dispose();
  }

  double get _findHeight =>
      codeFindPanelHeight(widget.find.value, readOnly: widget.document.readOnly);

  CodeCaretPlace? _placeIn(RenderBox? overlay) => codeCaretPlace(
    widget.document,
    overlay: overlay,
    editor: _editorBox,
    gutter: _gutterKey.currentContext?.findRenderObject() as RenderBox?,
    metrics: _metrics,
    padding: CodeEditorView.padding,
    topInset: _findHeight,
    scroll: widget.scroll,
  );

  /// Whether the parameter hints are open and their line is in view.
  bool get _hintsInView =>
      _signature?.signature != null &&
      (_placeIn(Overlay.of(context).context.findRenderObject() as RenderBox?)?.isLineInView ??
          false);

  Widget _buildSignature(BuildContext _) {
    final signature = _signature;
    if (signature == null) return const SizedBox.shrink();
    final completion = _completion;
    return Positioned.fill(
      child: CodeSignatureOverlay(
        controller: signature,
        moves: Listenable.merge(<Listenable?>[
          widget.document.editing,
          widget.scroll.verticalScroller,
          widget.scroll.horizontalScroller,
          widget.find,
          completion,
        ]),
        placeIn: _placeIn,
        listHeight: () => completion != null && completion.open
            ? CodeCompletionList.heightFor(completion.items.length)
            : null,
      ),
    );
  }

  Widget _buildList(BuildContext overlayContext) {
    final completion = _completion;
    if (completion == null || !completion.open) return const SizedBox.shrink();
    final overlay = overlayContext.findRenderObject() as RenderBox?;
    final place = _placeIn(overlay);
    if (overlay == null || place == null) return const SizedBox.shrink();
    final position = place.listPosition(
      Size(CodeCompletionList.width, CodeCompletionList.heightFor(completion.items.length)),
      overlay.size,
    );
    return Positioned(
      left: position.dx,
      top: position.dy,
      // In the editor's tap group: a click on a row keeps the keyboard in the editor.
      child: CodeEditorTapRegion(
        onTapOutside: (_) => completion.dismiss(),
        child: CodeCompletionList(
          items: completion.items,
          highlighted: completion.highlighted,
          onSelected: (item) => _insert(completion.select(item)).ignore(),
        ),
      ),
    );
  }

  /// Once a completion is inserted, the call it leaves the caret in shows its parameters.
  Future<void> _insert(Future<bool> insertion) async {
    final signature = _signature;
    final inserted = await insertion;
    if (!mounted) return;
    // Looking up its import takes time: the focus can be elsewhere by now, or another file here.
    if (!widget.focus.hasFocus) {
      _onFocus();
    } else if (inserted && identical(signature, _signature)) {
      signature?.offer();
    }
  }

  Map<Type, Action<Intent>> _completionActions(DartCompletionController completion) =>
      <Type, Action<Intent>>{
        CodeShortcutCursorMoveIntent: CodeWhenAction<CodeShortcutCursorMoveIntent>(
          enabled: () => completion.open,
          consumes: (intent) =>
              intent.direction == AxisDirection.up || intent.direction == AxisDirection.down,
          onInvoke: (intent) {
            completion.move(intent.direction == AxisDirection.up ? -1 : 1);
            return null;
          },
        ),
        CodeShortcutNewLineIntent: CodeWhenAction<CodeShortcutNewLineIntent>(
          enabled: () => completion.open,
          onInvoke: (_) {
            _insert(completion.accept()).ignore();
            return null;
          },
        ),
        CodeShortcutIndentIntent: CodeWhenAction<CodeShortcutIndentIntent>(
          enabled: () => completion.open || completion.snippet != null,
          onInvoke: (_) {
            completion.open ? _insert(completion.accept()).ignore() : completion.nextStop();
            return null;
          },
        ),
        CodeShortcutOutdentIntent: CodeWhenAction<CodeShortcutOutdentIntent>(
          enabled: () => completion.snippet != null,
          onInvoke: (_) {
            completion.previousStop();
            return null;
          },
        ),
      };

  /// Esc has something to close: the list, the parameter hints, one of the two that is about to
  /// open, what ⌘. or F2 started, a snippet or the hover card.
  bool _dismissible(DartCompletionController? completion) =>
      (_actions?.asking ?? false) ||
      (_rename?.asking ?? false) ||
      (completion?.open ?? false) ||
      (completion?.asking ?? false) ||
      _hintsInView ||
      (_signature?.asking ?? false) ||
      completion?.snippet != null ||
      _navigation?.hover != null;

  /// Closes one thing: the list, else what ⌘. or F2 started, else the parameter hints in view, else
  /// the snippet, else the hover card. What ⌘. or F2 started never goes on after it. Past the list,
  /// hints out of view close too, and nothing that is about to open does.
  void _dismiss(DartCompletionController? completion) {
    final asking = (_actions?.asking ?? false) || (_rename?.asking ?? false);
    if (asking) {
      _actions?.dismiss();
      _rename?.dismiss();
    }
    if (completion != null && completion.open) {
      completion.dismiss();
      return;
    }
    if (asking) return;
    final hinted = _hintsInView;
    completion?.dismiss();
    _signature?.dismiss();
    if (hinted) return;
    if (completion?.snippet != null) {
      completion!.endSnippet();
    } else {
      _navigation?.dismissHover();
    }
  }

  /// The open field says it itself.
  bool get _isRenameSearching => switch (_rename) {
    CodeRenameController(:final asking, :final searching) => asking && searching,
    null => false,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final muted = AppText.mono(
      context,
      size: CodeEditorView.fontSize,
    ).copyWith(color: colors.muted);
    final completion = _completion;
    final editor = CodeEditor(
      controller: widget.document.editing,
      readOnly: widget.document.readOnly,
      findController: widget.find,
      scrollController: widget.scroll,
      focusNode: widget.focus,
      autofocus: _autofocus,
      wordWrap: false,
      padding: const EdgeInsets.all(CodeEditorView.padding),
      style: CodeEditorStyle(
        fontSize: CodeEditorView.fontSize,
        fontFamily: AppText.monoFamily,
        fontHeight: CodeEditorView.lineHeight,
        textColor: colors.text,
        hintTextColor: colors.muted,
        backgroundColor: colors.bg,
        selectionColor: colors.accentSoft,
        highlightColor: colors.warnSoft,
        cursorColor: colors.accent,
        cursorLineColor: colors.surfaceAlt,
        chunkIndicatorColor: colors.muted,
        codeTheme: codeHighlightTheme(colors, widget.document.path),
      ),
      // A layer of its own, as the code has: what changes around the editor does not paint it.
      indicatorBuilder: (context, editing, chunks, notifier) {
        _lines.value = notifier;
        return RepaintBoundary(
          child: Row(
            key: _gutterKey,
            children: <Widget>[
              if (_actions case final actions?)
                CodeLightBulb(
                  editing: editing,
                  notifier: notifier,
                  bulb: actions.bulb,
                  fixColor: colors.warn,
                  changeColor: colors.muted,
                  onTap: _onBulb,
                ),
              CodeLineNumbers(
                controller: editing,
                notifier: notifier,
                textStyle: muted,
                focusedTextStyle: muted.copyWith(color: colors.text),
              ),
              DefaultCodeChunkIndicator(width: 18, controller: chunks, notifier: notifier),
            ],
          ),
        );
      },
      findBuilder: (context, find, readOnly) => CodeFindPanel(controller: find, readOnly: readOnly),
      shortcutOverrideActions: <Type, Action<Intent>>{
        CodeShortcutSaveIntent: CallbackAction<CodeShortcutSaveIntent>(
          onInvoke: (_) {
            widget.onSave();
            return null;
          },
        ),
      },
    );
    final navigation = _navigation;
    final moves = _moves;
    if (navigation == null || moves == null) return KeyedSubtree(key: _editorKey, child: editor);
    // The editor asks the nearest `Actions` above it before its own handling, so these take ↑↓,
    // Enter, Tab, ⇧Tab and Esc only while the list or a snippet is there.
    final code = CodeChangeUndo(
      document: widget.document,
      changes: widget.changes,
      onUndo: widget.onUndo,
      child: Shortcuts(
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.space, control: true): _CompleteIntent(),
          SingleActivator(LogicalKeyboardKey.space, shift: true, meta: true): _SignatureIntent(),
          SingleActivator(LogicalKeyboardKey.escape): _DismissIntent(),
          SingleActivator(LogicalKeyboardKey.f12): _DefinitionIntent(),
          SingleActivator(LogicalKeyboardKey.f12, shift: true): _ReferencesIntent(),
          SingleActivator(LogicalKeyboardKey.keyF, shift: true, alt: true): _FormatIntent(),
          SingleActivator(LogicalKeyboardKey.period, meta: true): _ActionsIntent(),
        },
        child: Actions(
          actions: <Type, Action<Intent>>{
            if (completion != null) ...<Type, Action<Intent>>{
              ..._completionActions(completion),
              _CompleteIntent: CallbackAction<_CompleteIntent>(
                onInvoke: (_) {
                  completion.trigger();
                  return null;
                },
              ),
            },
            if (_signature case final signature?)
              _SignatureIntent: CallbackAction<_SignatureIntent>(
                onInvoke: (_) {
                  signature.trigger();
                  return null;
                },
              ),
            CodeShortcutEscIntent: CodeWhenAction<CodeShortcutEscIntent>(
              enabled: () => _dismissible(completion),
              onInvoke: (_) {
                _dismiss(completion);
                return null;
              },
            ),
            if (isDartFile(widget.document.path))
              _ActionsIntent: CallbackAction<_ActionsIntent>(
                onInvoke: (_) {
                  _openActions().ignore();
                  return null;
                },
              ),
            _FormatIntent: CallbackAction<_FormatIntent>(
              onInvoke: (_) {
                if (widget.analysis case final analysis?) {
                  analysis.format(widget.document).ignore();
                }
                return null;
              },
            ),
            _DefinitionIntent: CallbackAction<_DefinitionIntent>(
              onInvoke: (_) {
                _jump((navigation) => navigation.jumpFromCaret()).ignore();
                return null;
              },
            ),
            _ReferencesIntent: CallbackAction<_ReferencesIntent>(
              onInvoke: (_) {
                _jump((navigation) => navigation.referencesAtCaret()).ignore();
                return null;
              },
            ),
            _DismissIntent: CodeWhenAction<_DismissIntent>(
              enabled: () => _dismissible(completion),
              onInvoke: (_) {
                _dismiss(completion);
                return null;
              },
            ),
          },
          child: OverlayPortal(
            controller: _overlay,
            overlayChildBuilder: (overlayContext) => Positioned.fill(
              child: ListenableBuilder(
                listenable: Listenable.merge(<Listenable?>[completion]),
                builder: (context, _) =>
                    Stack(children: <Widget>[_buildList(Overlay.of(overlayContext).context)]),
              ),
            ),
            child: OverlayPortal(
              controller: _hoverOverlay,
              overlayChildBuilder: (overlayContext) =>
                  Positioned.fill(child: Stack(children: <Widget>[_buildHover(overlayContext)])),
              child: OverlayPortal(
                controller: _signatureOverlay,
                overlayChildBuilder: _buildSignature,
                child: Stack(
                  children: <Widget>[
                    Positioned.fill(
                      child: MouseRegion(
                        onEnter: (event) {
                          _pointer = event.position;
                          _linkPointer();
                        },
                        onHover: _onPointerHover,
                        onExit: _onPointerExit,
                        child: KeyedSubtree(key: _editorKey, child: editor),
                      ),
                    ),
                    if (isDartFile(widget.document.path) && !widget.document.readOnly)
                      Positioned.fill(
                        child: RepaintBoundary(
                          child: CodeClosingLabels(
                            labels: widget.document.labels,
                            editing: widget.document.editing,
                            lines: _lines,
                            placeOf: _placeOfLines,
                            moves: moves,
                            // As high as the code, not as the line numbers.
                            textStyle: muted.copyWith(height: CodeEditorView.lineHeight),
                          ),
                        ),
                      ),
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: CodeLinkLine(
                            link: navigation.link,
                            placeOf: _placeOfLink,
                            baseline: _metrics.baseline,
                            color: colors.accent,
                            moves: moves,
                          ),
                        ),
                      ),
                    ),
                    // Over the editor, not around it: so it gets a press before the editor does, and
                    // passes it on. The hand is here too: the first cursor that is not deferred wins,
                    // and the editor has its own.
                    Positioned.fill(
                      child: ValueListenableBuilder<LspRange?>(
                        valueListenable: navigation.link,
                        builder: (context, link, child) => MouseRegion(
                          opaque: false,
                          hitTestBehavior: HitTestBehavior.translucent,
                          cursor: link == null ? MouseCursor.defer : SystemMouseCursors.click,
                          child: child,
                        ),
                        child: Listener(
                          behavior: HitTestBehavior.translucent,
                          onPointerDown: _onPointerDown,
                          onPointerMove: _onPointerMove,
                          onPointerUp: _onPointerUp,
                          onPointerCancel: (_) => _press = null,
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 12,
                      child: ListenableBuilder(
                        listenable: Listenable.merge(<Listenable?>[
                          navigation.searching,
                          _rename,
                          widget.messageInset,
                        ]),
                        builder: (context, _) =>
                            switch (navigation.searching.value || _isRenameSearching
                            ? Localization.of(context).codeSearching
                            : _message) {
                              final message? => Padding(
                                padding: EdgeInsets.only(bottom: widget.messageInset?.value ?? 0),
                                child: Center(child: CodeMessage(text: message)),
                              ),
                              null => const SizedBox.shrink(),
                            },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!isDartFile(widget.document.path)) return code;
    final actions = _actions;
    // Around the menu of fixes: F2 works in it too.
    return CodeRenameOverlay(
      controller: _rename,
      editorFocus: widget.focus,
      scroll: widget.scroll,
      moves: moves,
      metrics: _metrics,
      placeOf: _placeOf,
      isBusy: () => widget.changes?.busy ?? false,
      onOpen: () {
        _clearMessage();
        actions?.dismiss();
      },
      onMessage: _showMessage,
      onRename: widget.onRename,
      child: actions == null
          ? code
          : CodeActionsOverlay(
              controller: actions,
              editorFocus: widget.focus,
              moves: moves,
              placeIn: _placeIn,
              onChoose: (row) => _change(actions.choose(row)).ignore(),
              onName: (name) => _change(actions.submitName(name)).ignore(),
              child: code,
            ),
    );
  }
}

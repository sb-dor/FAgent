import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/dart_analysis/analyzed_files.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_navigation_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_signature_controller.dart';
import 'package:flutter_code_agent/code_view/controller/dart_analysis_controller.dart';
import 'package:flutter_code_agent/code_view/controller/dart_completion_controller.dart';
import 'package:flutter_code_agent/code_view/widgets/code_caret_place.dart';
import 'package:flutter_code_agent/code_view/widgets/code_completion_list.dart';
import 'package:flutter_code_agent/code_view/widgets/code_diagnostic_spans.dart';
import 'package:flutter_code_agent/code_view/widgets/code_find_panel.dart';
import 'package:flutter_code_agent/code_view/widgets/code_highlight.dart';
import 'package:flutter_code_agent/code_view/widgets/code_hover_card.dart';
import 'package:flutter_code_agent/code_view/widgets/code_line_numbers.dart';
import 'package:flutter_code_agent/code_view/widgets/code_pointer_position.dart';
import 'package:flutter_code_agent/code_view/widgets/code_signature_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

/// {@template code_editor_view}
/// The editor on one text [document]: line numbers, folding, highlighting in the app's colors and
/// find (⌘F); for a Dart file with an [analysis], completion and parameter hints at the caret, the
/// hover card, and go to definition (F12, ⌘-click) and find references (⇧F12) through [onJump]; for
/// `pubspec.yaml` the same without parameter hints.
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
    this.autofocus = true,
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

  /// Opens what go to definition ([references] `false`) or find references found; `false` when
  /// nothing could be opened (the file is gone), so the editor says nothing was found.
  final Future<bool> Function(CodeJump jump, {required bool references})? onJump;

  /// Whether the editor takes the focus when it appears; a later change does nothing.
  final bool autofocus;

  /// How long "No definition found" stays.
  static const Duration messageDuration = Duration(seconds: 2);

  /// Font size of the code.
  static const double fontSize = 13;

  /// The editor's line height, as re_editor's default `fontHeight`.
  static const double lineHeight = 1.4;

  /// The editor's padding, as re_editor's default.
  static const double padding = 5;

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

/// F12: go to definition.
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

/// Esc outside the editor's own handling: close the list or a card, or end the snippet.
final class _DismissIntent extends Intent {
  const _DismissIntent();
}

/// A [CallbackAction] that takes its key only while [enabled] says so; otherwise the editor
/// handles the key as always.
final class _WhenAction<T extends Intent> extends CallbackAction<T> {
  _WhenAction({required this.enabled, required super.onInvoke, this.consumes});

  final bool Function() enabled;
  final bool Function(T intent)? consumes;

  @override
  bool get isActionEnabled => enabled();

  @override
  bool isEnabled(T intent) => enabled() && (consumes?.call(intent) ?? true);

  @override
  bool consumesKey(T intent) => enabled() && (consumes?.call(intent) ?? true);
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
  DartCompletionController? _completion;
  CodeSignatureController? _signature;
  CodeNavigationController? _navigation;

  /// "No definition found" at the bottom of the editor, for [CodeEditorView.messageDuration].
  String? _message;
  Timer? _messageTimer;

  @override
  void initState() {
    super.initState();
    widget.focus.addListener(_onFocus);
    _attach();
    _revealCaret();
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

  void _attach() {
    final analysis = widget.analysis;
    if (analysis == null || !isAnalyzedFile(widget.document.path)) return;
    // A read-only file is never edited: no parameter hints, and no completion, which inserts text
    // past the editor's own read-only gate.
    if (!widget.document.readOnly) {
      // The hints first: they have to see what was typed before a snippet copies it into a mirror.
      if (isDartFile(widget.document.path)) {
        _signature = analysis.signatureFor(widget.document)..addListener(_onSignature);
      }
      _completion = analysis.completionFor(widget.document)..addListener(_onCompletion);
    }
    _navigation = analysis.navigationFor(widget.document)..addListener(_onNavigation);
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

  void _showMessage(String message) {
    if (!mounted) return;
    _messageTimer?.cancel();
    setState(() => _message = message);
    _messageTimer = Timer(CodeEditorView.messageDuration, () {
      if (mounted) setState(() => _message = null);
    });
  }

  /// Go to definition, or find references, for the name at the caret.
  Future<void> _jump({required bool references}) async {
    final navigation = _navigation;
    final onJump = widget.onJump;
    if (navigation == null || onJump == null) return;
    final jump = references
        ? await navigation.referencesAtCaret()
        : await navigation.definitionAtCaret();
    if (!mounted || jump == null) return;
    final localization = Localization.of(context);
    final missing = references ? localization.codeNoReferences : localization.codeNoDefinition;
    if (jump.locations.isEmpty) {
      _showMessage(missing);
      return;
    }
    final opened = await onJump(jump, references: references);
    if (!opened) _showMessage(missing);
  }

  /// A ⌘-click: the editor has put the caret on the clicked name by the next frame.
  void _onPointerUp(PointerUpEvent event) {
    if (event.kind != PointerDeviceKind.mouse || !HardwareKeyboard.instance.isMetaPressed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _jump(references: false).ignore();
    });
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

  /// The pointer moved over the editor: the document position under it, for the hover card. None
  /// opens over the parameter hints.
  void _onPointerHover(PointerHoverEvent event) {
    final navigation = _navigation;
    if (_hintsInView) {
      navigation?.dismissHover();
      return;
    }
    final editor = _editorKey.currentContext?.findRenderObject() as RenderBox?;
    if (navigation == null || editor == null || !editor.attached) return;
    final gutter = _gutterKey.currentContext?.findRenderObject() as RenderBox?;
    final vertical = widget.scroll.verticalScroller;
    final horizontal = widget.scroll.horizontalScroller;
    navigation.pointerAt(
      codePositionAt(
        widget.document.editing,
        editor.globalToLocal(event.position),
        gutterWidth: gutter?.size.width ?? 0,
        charWidth: _metrics.character.width,
        lineHeight: _metrics.character.height,
        padding: CodeEditorView.padding,
        scrollX: horizontal.hasClients ? horizontal.offset : 0,
        scrollY: vertical.hasClients ? vertical.offset : 0,
        topInset: _findHeight,
      ),
      event.position,
    );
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
    _completion
      ?..removeListener(_onCompletion)
      ..dispose();
    _completion = null;
    _signature
      ?..removeListener(_onSignature)
      ..dispose();
    _signature = null;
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
    widget.focus.removeListener(_onFocus);
    _detach();
    super.dispose();
  }

  double get _findHeight =>
      codeFindPanelHeight(widget.find.value, readOnly: widget.document.readOnly);

  CodeCaretPlace? _placeIn(RenderBox? overlay) => codeCaretPlace(
    widget.document,
    overlay: overlay,
    editor: _editorKey.currentContext?.findRenderObject() as RenderBox?,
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
        CodeShortcutCursorMoveIntent: _WhenAction<CodeShortcutCursorMoveIntent>(
          enabled: () => completion.open,
          consumes: (intent) =>
              intent.direction == AxisDirection.up || intent.direction == AxisDirection.down,
          onInvoke: (intent) {
            completion.move(intent.direction == AxisDirection.up ? -1 : 1);
            return null;
          },
        ),
        CodeShortcutNewLineIntent: _WhenAction<CodeShortcutNewLineIntent>(
          enabled: () => completion.open,
          onInvoke: (_) {
            _insert(completion.accept()).ignore();
            return null;
          },
        ),
        CodeShortcutIndentIntent: _WhenAction<CodeShortcutIndentIntent>(
          enabled: () => completion.open || completion.snippet != null,
          onInvoke: (_) {
            completion.open ? _insert(completion.accept()).ignore() : completion.nextStop();
            return null;
          },
        ),
        CodeShortcutOutdentIntent: _WhenAction<CodeShortcutOutdentIntent>(
          enabled: () => completion.snippet != null,
          onInvoke: (_) {
            completion.previousStop();
            return null;
          },
        ),
      };

  /// Esc has something to close: the list, the parameter hints, one of the two that is about to
  /// open, a snippet or the hover card.
  bool _dismissible(DartCompletionController? completion) =>
      (completion?.open ?? false) ||
      (completion?.asking ?? false) ||
      _hintsInView ||
      (_signature?.asking ?? false) ||
      completion?.snippet != null ||
      _navigation?.hover != null;

  /// Closes one thing: the list, else the parameter hints in view, else the snippet, else the hover
  /// card. Past the list, hints out of view close too, and nothing that is about to open does.
  void _dismiss(DartCompletionController? completion) {
    if (completion != null && completion.open) {
      completion.dismiss();
      return;
    }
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
      indicatorBuilder: (context, editing, chunks, notifier) => RepaintBoundary(
        child: Row(
          key: _gutterKey,
          children: <Widget>[
            CodeLineNumbers(
              controller: editing,
              notifier: notifier,
              textStyle: muted,
              focusedTextStyle: muted.copyWith(color: colors.text),
            ),
            DefaultCodeChunkIndicator(width: 18, controller: chunks, notifier: notifier),
          ],
        ),
      ),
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
    if (_navigation == null) return KeyedSubtree(key: _editorKey, child: editor);
    // The editor asks the nearest `Actions` above it before its own handling, so these take ↑↓,
    // Enter, Tab, ⇧Tab and Esc only while the list or a snippet is there.
    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.space, control: true): _CompleteIntent(),
        SingleActivator(LogicalKeyboardKey.space, shift: true, meta: true): _SignatureIntent(),
        SingleActivator(LogicalKeyboardKey.escape): _DismissIntent(),
        SingleActivator(LogicalKeyboardKey.f12): _DefinitionIntent(),
        SingleActivator(LogicalKeyboardKey.f12, shift: true): _ReferencesIntent(),
        SingleActivator(LogicalKeyboardKey.keyF, shift: true, alt: true): _FormatIntent(),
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
          CodeShortcutEscIntent: _WhenAction<CodeShortcutEscIntent>(
            enabled: () => _dismissible(completion),
            onInvoke: (_) {
              _dismiss(completion);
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
              _jump(references: false).ignore();
              return null;
            },
          ),
          _ReferencesIntent: CallbackAction<_ReferencesIntent>(
            onInvoke: (_) {
              _jump(references: true).ignore();
              return null;
            },
          ),
          _DismissIntent: _WhenAction<_DismissIntent>(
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
                    child: Listener(
                      onPointerUp: _onPointerUp,
                      child: MouseRegion(
                        onHover: _onPointerHover,
                        onExit: (_) => _navigation?.pointerLeft(),
                        child: KeyedSubtree(key: _editorKey, child: editor),
                      ),
                    ),
                  ),
                  if (_message case final message?)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 12,
                      child: Center(child: _EditorMessage(message: message)),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EditorMessage extends StatelessWidget {
  const _EditorMessage({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surface,
          border: Border.all(color: colors.border),
          borderRadius: BorderRadius.circular(AppRadius.small),
          boxShadow: <BoxShadow>[BoxShadow(color: colors.shadow, blurRadius: 6)],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Text(
            message,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.text),
          ),
        ),
      ),
    );
  }
}

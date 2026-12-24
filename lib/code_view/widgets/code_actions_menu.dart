import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_code_action.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/generated/generated_localization.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/code_view/controller/code_actions_controller.dart';
import 'package:flutter_code_agent/code_view/widgets/code_caret_place.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

/// What the editor says for [notice].
String codeActionsNoticeText(GeneratedLocalization localization, CodeActionsNotice notice) =>
    switch (notice) {
      CodeActionsNotice.nothing => localization.codeActionsNothing,
      CodeActionsNotice.failed => localization.codeSearchFailed,
      CodeActionsNotice.otherFiles => localization.codeActionsOtherFiles,
      CodeActionsNotice.starting => localization.codeAnalyzing,
      CodeActionsNotice.unavailable => localization.codeAnalysisUnavailable,
    };

/// {@template code_actions_menu}
/// The menu of fixes and changes: a field that filters, the rows in groups with headings, the
/// highlighted one tinted; for an extraction one field for the name, with the reason below it when
/// the name cannot be used. The field takes the focus when the menu appears. ↑↓, Enter, Esc, Tab
/// and ⌘. go no further than the menu; a tap outside closes it.
/// {@endtemplate}
class CodeActionsMenu extends StatefulWidget {
  /// {@macro code_actions_menu}
  const CodeActionsMenu({
    required this.controller,
    required this.onChoose,
    required this.onName,
    required this.onClose,
    super.key,
  });

  /// The menu of the tab.
  final CodeActionsController controller;

  /// Chooses the row with this index.
  final ValueChanged<int> onChoose;

  /// Extracts under this name.
  final ValueChanged<String> onName;

  /// Closes the menu.
  final VoidCallback onClose;

  /// Width of the menu.
  static const double width = 360;

  /// Height of the part with the field.
  static const double fieldHeight = 36;

  /// Height of a row and of a heading.
  static const double rowHeight = 24;

  /// Rows and headings shown before the menu scrolls.
  static const int visibleRows = 10;

  /// Height of the part that says why a name cannot be used, for two lines.
  static const double errorHeight = 40;

  static const double _padding = 4;

  /// Height of the menu as [controller] has it now.
  static double heightFor(CodeActionsController controller) {
    if (controller.naming != null) {
      return fieldHeight + (controller.nameError == null ? 0 : errorHeight);
    }
    // Without a row there is a line that says so.
    final count = _itemsOf(controller.rows).length.clamp(1, visibleRows);
    return fieldHeight + count * rowHeight + 2 * _padding;
  }

  @override
  State<CodeActionsMenu> createState() => _CodeActionsMenuState();
}

/// A line of the menu: the row with this index, or the heading of the group it begins.
typedef _Item = ({int row, bool heading});

List<_Item> _itemsOf(List<DartCodeAction> rows) => <_Item>[
  for (var row = 0; row < rows.length; row++) ...<_Item>[
    if (row == 0 || rows[row].group != rows[row - 1].group) (row: row, heading: true),
    (row: row, heading: false),
  ],
];

class _CodeActionsMenuState extends State<CodeActionsMenu> {
  final TextEditingController _filter = TextEditingController();

  /// A field of its own, so that ⌘Z in the name does not bring back the filter.
  final TextEditingController _name = TextEditingController();
  final FocusNode _focus = FocusNode();
  final ScrollController _scroll = ScrollController();

  CodeActionsController get _controller => widget.controller;

  /// Whether the menu asked for a name at the last change of the controller.
  bool _naming = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onController);
    _filter.addListener(_onFilter);
    // Not `autofocus`: the editor has the focus.
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _controller.removeListener(_onController);
    _filter.dispose();
    _name.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onFilter() => _controller.filter(_filter.text);

  void _onController() {
    final naming = _controller.naming != null;
    if (naming && !_naming) {
      final name = _controller.suggestedName;
      _name.value = TextEditingValue(
        text: name,
        selection: TextSelection(baseOffset: 0, extentOffset: name.length),
      );
    }
    _naming = naming;
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  /// Keeps the highlighted row in view as ↑↓ move it, with the heading right above it.
  void _reveal() {
    if (!_scroll.hasClients) return;
    final items = _itemsOf(_controller.rows);
    final first = items.indexWhere((item) => item.row == _controller.highlighted);
    final last = items.lastIndexWhere((item) => item.row == _controller.highlighted);
    if (first < 0) return;
    final position = _scroll.position;
    final top = first * CodeActionsMenu.rowHeight;
    final bottom = (last + 1) * CodeActionsMenu.rowHeight + 2 * CodeActionsMenu._padding;
    if (top < position.pixels) {
      _scroll.jumpTo(top);
    } else if (bottom > position.pixels + position.viewportDimension) {
      _scroll.jumpTo(bottom - position.viewportDimension);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    // The keys are the input method's while it composes a word.
    if ((_naming ? _name : _filter).value.isComposingRangeValid) {
      return KeyEventResult.skipRemainingHandlers;
    }
    final pressed = event is KeyDownEvent;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.escape:
        if (pressed) widget.onClose();
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (pressed) _submit();
      case LogicalKeyboardKey.arrowDown when !_naming:
        _controller.move(1);
      case LogicalKeyboardKey.arrowUp when !_naming:
        _controller.move(-1);
      case LogicalKeyboardKey.tab:
        break;
      // Not taken, macOS would turn it into "cancel" for the field.
      case LogicalKeyboardKey.period when HardwareKeyboard.instance.isMetaPressed:
        break;
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _submit() => _naming ? widget.onName(_name.text) : widget.onChoose(_controller.highlighted);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // A tap on a row, or in the field's own menu, leaves the focus in the field.
    return TextFieldTapRegion(
      onTapOutside: (_) => widget.onClose(),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: Material(
          color: colors.surface,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.medium),
            side: BorderSide(color: colors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: ListenableBuilder(
            listenable: _controller,
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _buildField(context),
                if (_controller.nameError case final error?)
                  _buildError(context, error)
                else if (_controller.naming == null)
                  Flexible(child: _buildRows(context)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildField(BuildContext context) {
    final localization = Localization.of(context);
    return SizedBox(
      height: CodeActionsMenu.fieldHeight,
      child: Padding(
        padding: const EdgeInsets.all(CodeActionsMenu._padding),
        child: TextField(
          controller: _naming ? _name : _filter,
          focusNode: _focus,
          // The menu closes and gives the focus back itself.
          onTapOutside: (_) {},
          style: Theme.of(context).textTheme.bodySmall,
          decoration: InputDecoration(
            hintText: _naming ? localization.codeActionsName : localization.codeActionsFilter,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          ),
        ),
      ),
    );
  }

  Widget _buildError(BuildContext context, CodeNameError error) {
    final taken = error.taken;
    return SizedBox(
      height: CodeActionsMenu.errorHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Text(
          taken == null
              ? error.message ?? ''
              : Localization.of(context).codeActionsNameTaken(taken),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.colors.danger),
        ),
      ),
    );
  }

  Widget _buildRows(BuildContext context) {
    final localization = Localization.of(context);
    final rows = _controller.rows;
    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: CodeActionsMenu._padding),
        child: SizedBox(
          height: CodeActionsMenu.rowHeight,
          child: _Line(
            text: _controller.searching
                ? localization.codeSearching
                : localization.codeActionsNoMatch,
            color: context.colors.muted,
          ),
        ),
      );
    }
    final items = _itemsOf(rows);
    return ListView.builder(
      controller: _scroll,
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: CodeActionsMenu._padding),
      itemExtent: CodeActionsMenu.rowHeight,
      itemCount: items.length,
      itemBuilder: (context, index) {
        final (:row, :heading) = items[index];
        final action = rows[row];
        return heading
            ? _Line(
                text: switch (action.group) {
                  DartActionGroup.fix => localization.codeActionsFixes,
                  DartActionGroup.change => localization.codeActionsChange,
                  DartActionGroup.file => localization.codeActionsFile,
                },
                color: context.colors.muted,
                weight: FontWeight.w600,
              )
            : InkWell(
                canRequestFocus: false,
                onTap: () => widget.onChoose(row),
                child: ColoredBox(
                  color: row == _controller.highlighted
                      ? context.colors.accentSoft
                      : context.colors.surface,
                  child: _Line(text: action.title, color: context.colors.text),
                ),
              );
      },
    );
  }
}

/// One line of text in the menu.
class _Line extends StatelessWidget {
  const _Line({required this.text, required this.color, this.weight});

  final String text;
  final Color color;
  final FontWeight? weight;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color, fontWeight: weight),
      ),
    ),
  );
}

/// {@template code_actions_overlay}
/// Shows the [CodeActionsMenu] of [controller] over [child], the editor, at the caret. Whatever
/// closes the menu, the editor gets the focus back, unless something else in the app has taken it:
/// that closes the menu too, as a scroll of the code by hand does.
///
/// It is around the editor's shortcuts, so the keys of the menu do not reach them.
/// {@endtemplate}
class CodeActionsOverlay extends StatefulWidget {
  /// {@macro code_actions_overlay}
  const CodeActionsOverlay({
    required this.controller,
    required this.editorFocus,
    required this.moves,
    required this.placeIn,
    required this.onChoose,
    required this.onName,
    required this.child,
    super.key,
  });

  /// The menu of the tab.
  final CodeActionsController controller;

  /// The focus of the code.
  final FocusNode editorFocus;

  /// Notifies when the caret may be elsewhere on the screen.
  final Listenable moves;

  /// The place at the caret in the overlay's box; `null` without an editor on the screen.
  final CodeCaretPlace? Function(RenderBox overlay) placeIn;

  /// Chooses the row with this index.
  final ValueChanged<int> onChoose;

  /// Extracts under this name.
  final ValueChanged<String> onName;

  /// The editor.
  final Widget child;

  @override
  State<CodeActionsOverlay> createState() => _CodeActionsOverlayState();
}

class _CodeActionsOverlayState extends State<CodeActionsOverlay> {
  final OverlayPortalController _overlay = OverlayPortalController();

  /// Around the menu: has the focus while the field has it.
  final FocusNode _menuFocus = FocusNode(canRequestFocus: false, skipTraversal: true);

  bool _open = false;
  bool _naming = false;

  /// The tallest the menu was at this place: it keeps the place while typing makes it shorter.
  double _height = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onController);
    FocusManager.instance.addListener(_onPrimaryFocus);
  }

  @override
  void didUpdateWidget(CodeActionsOverlay oldWidget) {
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
    _menuFocus.dispose();
    super.dispose();
  }

  /// Whether nothing in the app has the focus. When the window loses it, the root scope gets it.
  static bool get _isFocusNowhere {
    final focus = FocusManager.instance;
    return focus.primaryFocus == null || focus.primaryFocus == focus.rootScope;
  }

  /// Whether the caret's line, where the menu goes, can be seen.
  bool get _isLineInView {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    return overlay != null && (widget.placeIn(overlay)?.isLineInView ?? false);
  }

  void _onController() {
    final controller = widget.controller;
    final opened = controller.open && !_open;
    final closed = !controller.open && _open;
    final naming = controller.naming != null;
    final height = CodeActionsMenu.heightFor(controller);
    _height = opened || naming != _naming ? height : math.max(_height, height);
    _open = controller.open;
    _naming = naming;
    if (closed) {
      if (_menuFocus.hasFocus || _isFocusNowhere) widget.editorFocus.requestFocus();
      // A page that covers the code closes the menu during a build, when an overlay cannot be
      // hidden; there is nothing in it any more.
      if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _hide());
      } else {
        _hide();
      }
    } else if (opened) {
      if ((widget.editorFocus.hasFocus || _isFocusNowhere) && _isLineInView) {
        _overlay.show();
      } else {
        // The user went elsewhere, or scrolled the line away, while the menu was on its way.
        controller.dismiss();
      }
    }
  }

  void _hide() {
    if (mounted && !_open && _overlay.isShowing) _overlay.hide();
  }

  void _onPrimaryFocus() {
    if (_open && !_menuFocus.hasFocus && !_isFocusNowhere) widget.controller.dismiss();
  }

  /// The wheel, the trackpad: a scroll the app makes to show the caret has no direction.
  bool _onScroll(UserScrollNotification notification) {
    if (_open && notification.direction != ScrollDirection.idle) widget.controller.dismiss();
    return false;
  }

  /// After the press is through: whatever takes the focus on it keeps it, and the editor, which
  /// gives up its own on a press elsewhere, does not lose what it gets back here.
  void _close() => scheduleMicrotask(() {
    if (mounted && _open) widget.controller.dismiss();
  });

  Widget _buildMenu(BuildContext context) {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    final place = overlay == null ? null : widget.placeIn(overlay);
    if (overlay == null || place == null) return const SizedBox.shrink();
    final size = Size(
      math.min(CodeActionsMenu.width, overlay.size.width),
      math.min(_height, overlay.size.height),
    );
    final position = place.listPosition(size, overlay.size);
    return Stack(
      children: <Widget>[
        Positioned(
          left: position.dx,
          top: position.dy,
          width: size.width,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: size.height),
            // In the editor's tap group: a click on a row is not one outside the editor.
            child: CodeEditorTapRegion(
              child: Focus(
                focusNode: _menuFocus,
                child: CodeActionsMenu(
                  controller: widget.controller,
                  onChoose: widget.onChoose,
                  onName: widget.onName,
                  onClose: _close,
                ),
              ),
            ),
          ),
        ),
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
                builder: (context, _) => _buildMenu(context),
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

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/code_view/controller/code_actions_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

/// {@template code_light_bulb}
/// The column of the light bulb in the editor's gutter: a bulb beside the line of [bulb] while that
/// line is in view, and a click on it calls [onTap]. Elsewhere the column does nothing. It paints on
/// its own, so a bulb that comes or goes draws nothing else of the editor again.
/// {@endtemplate}
class CodeLightBulb extends LeafRenderObjectWidget {
  /// {@macro code_light_bulb}
  const CodeLightBulb({
    required this.editing,
    required this.notifier,
    required this.bulb,
    required this.fixColor,
    required this.changeColor,
    required this.onTap,
    super.key,
  });

  /// The text; a folded block counts its hidden lines.
  final CodeLineEditingController editing;

  /// The lines in view and where they are, from the editor's `indicatorBuilder`.
  final CodeIndicatorValueNotifier notifier;

  /// The bulb and its document line; `null` for none.
  final ValueListenable<CodeBulb?> bulb;

  /// Color of a bulb that tells of a fix.
  final Color fixColor;

  /// Color of the other bulb, an outline.
  final Color changeColor;

  /// Called when the primary button goes down and up on the bulb.
  final VoidCallback onTap;

  /// Width of the column, with or without a bulb.
  static const double width = 18;

  /// Size of the icon.
  static const double iconSize = 14;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderCodeLightBulb(
    editing: editing,
    notifier: notifier,
    bulb: bulb,
    fixColor: fixColor,
    changeColor: changeColor,
    onTap: onTap,
  );

  @override
  void updateRenderObject(BuildContext context, covariant RenderObject renderObject) {
    (renderObject as _RenderCodeLightBulb)
      ..editing = editing
      ..notifier = notifier
      ..bulb = bulb
      ..fixColor = fixColor
      ..changeColor = changeColor
      ..onTap = onTap;
  }
}

final class _RenderCodeLightBulb extends RenderBox implements MouseTrackerAnnotation {
  _RenderCodeLightBulb({
    required this._editing,
    required this._notifier,
    required this._bulb,
    required this._fixColor,
    required this._changeColor,
    required this.onTap,
  });

  VoidCallback onTap;

  /// The icon of a fix, laid out in the current color.
  TextPainter? _fixIcon;

  /// The icon of a change.
  TextPainter? _changeIcon;

  /// The pointer whose primary button went down on the bulb.
  int? _pressed;

  /// Needs no listener: an edit takes the bulb away.
  CodeLineEditingController get editing => _editing;
  CodeLineEditingController _editing;
  set editing(CodeLineEditingController value) {
    if (identical(_editing, value)) return;
    _editing = value;
    markNeedsPaint();
  }

  CodeIndicatorValueNotifier get notifier => _notifier;
  CodeIndicatorValueNotifier _notifier;
  set notifier(CodeIndicatorValueNotifier value) {
    if (identical(_notifier, value)) return;
    if (attached) {
      _notifier.removeListener(_onLines);
      value.addListener(_onLines);
    }
    _notifier = value;
    markNeedsPaint();
  }

  ValueListenable<CodeBulb?> get bulb => _bulb;
  ValueListenable<CodeBulb?> _bulb;
  set bulb(ValueListenable<CodeBulb?> value) {
    if (identical(_bulb, value)) return;
    if (attached) {
      _bulb.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _bulb = value;
    markNeedsPaint();
  }

  Color get fixColor => _fixColor;
  Color _fixColor;
  set fixColor(Color value) {
    if (_fixColor == value) return;
    _fixColor = value;
    _dropIcons();
    markNeedsPaint();
  }

  Color get changeColor => _changeColor;
  Color _changeColor;
  set changeColor(Color value) {
    if (_changeColor == value) return;
    _changeColor = value;
    _dropIcons();
    markNeedsPaint();
  }

  /// Every scroll and caret move tells: without a bulb there is nothing to draw.
  void _onLines() {
    if (_bulb.value != null) markNeedsPaint();
  }

  void _dropIcons() {
    _fixIcon?.dispose();
    _changeIcon?.dispose();
    _fixIcon = _changeIcon = null;
  }

  static TextPainter _layOut(IconData icon, Color color) {
    return TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          inherit: false,
          color: color,
          fontSize: CodeLightBulb.iconSize,
          height: 1,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  /// The part of the column beside the line of the bulb; `null` without a bulb and while its line is
  /// out of view.
  Rect? get _place {
    final bulb = _bulb.value;
    if (bulb == null) return null;
    final index = _editing.codeLines.lineIndex2Index(bulb.line).index;
    for (final paragraph in _notifier.value?.paragraphs ?? const <CodeLineRenderParagraph>[]) {
      if (paragraph.index == index) {
        return Rect.fromLTWH(0, paragraph.top, size.width, paragraph.preferredLineHeight);
      }
    }
    return null;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _notifier.addListener(_onLines);
    _bulb.addListener(markNeedsPaint);
    // Both may have changed meanwhile.
    markNeedsPaint();
  }

  @override
  void detach() {
    _notifier.removeListener(_onLines);
    _bulb.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _dropIcons();
    super.dispose();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  void performLayout() {
    size = constraints.constrain(Size(CodeLightBulb.width, constraints.maxHeight));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final place = _place;
    if (place == null) return;
    final icon = _bulb.value!.isFix
        ? _fixIcon ??= _layOut(Icons.lightbulb, _fixColor)
        : _changeIcon ??= _layOut(Icons.lightbulb_outline, _changeColor);
    final canvas = context.canvas
      ..save()
      ..clipRect(offset & size);
    icon.paint(canvas, offset + place.center - icon.size.center(Offset.zero));
    canvas.restore();
  }

  @override
  bool hitTestSelf(Offset position) => _place?.contains(position) ?? false;

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerDownEvent) {
      _pressed = event.buttons == kPrimaryButton ? event.pointer : null;
    } else if (event is PointerUpEvent && event.pointer == _pressed) {
      _pressed = null;
      if (hitTestSelf(globalToLocal(event.position))) onTap();
    }
  }

  // The column is only hit on the bulb, so the hand is there alone.
  @override
  MouseCursor get cursor => SystemMouseCursors.click;

  @override
  PointerEnterEventListener? get onEnter => null;

  @override
  PointerExitEventListener? get onExit => null;

  @override
  bool get validForMouseTracker => attached;
}

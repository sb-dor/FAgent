import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:re_editor/re_editor.dart';

/// {@template code_line_numbers}
/// The line numbers of the editor, in place of re_editor's `DefaultCodeLineNumber`: the same look
/// and the same click that selects a line, but a number is laid out once and kept, not at every
/// paint. Like the code beside them, the numbers do not follow the text scale.
/// {@endtemplate}
class CodeLineNumbers extends LeafRenderObjectWidget {
  /// {@macro code_line_numbers}
  const CodeLineNumbers({
    required this.controller,
    required this.notifier,
    required this.textStyle,
    required this.focusedTextStyle,
    super.key,
  });

  /// The text whose lines are counted; a folded block counts its hidden lines.
  final CodeLineEditingController controller;

  /// The lines in view and where they are, from the editor's `indicatorBuilder`.
  final CodeIndicatorValueNotifier notifier;

  /// Style of a number.
  final TextStyle textStyle;

  /// Style of the number of the caret's line.
  final TextStyle focusedTextStyle;

  /// As wide as this many digits at least.
  static const int minDigits = 3;

  /// How many laid out numbers are kept, unless more lines than that are in view.
  static const int keptNumbers = 300;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderCodeLineNumbers(
    controller: controller,
    notifier: notifier,
    textStyle: textStyle,
    focusedTextStyle: focusedTextStyle,
  );

  @override
  void updateRenderObject(BuildContext context, covariant RenderObject renderObject) {
    (renderObject as _RenderCodeLineNumbers)
      ..controller = controller
      ..notifier = notifier
      ..textStyle = textStyle
      ..focusedTextStyle = focusedTextStyle;
  }
}

/// A number and whether it is the focused one.
typedef _Number = ({int number, bool focused});

final class _RenderCodeLineNumbers extends RenderBox with RelayoutWhenSystemFontsChangeMixin {
  _RenderCodeLineNumbers({
    required this._controller,
    required this._notifier,
    required this._textStyle,
    required this._focusedTextStyle,
  }) : _digits = _digitsOf(_controller);

  /// The numbers laid out in the current styles, the one drawn longest ago first.
  final Map<_Number, TextPainter> _painters = <_Number, TextPainter>{};

  /// Digits of the last line's number, or [CodeLineNumbers.minDigits].
  int _digits;

  static int _digitsOf(CodeLineEditingController controller) =>
      math.max(CodeLineNumbers.minDigits, controller.lineCount.toString().length);

  CodeLineEditingController get controller => _controller;
  CodeLineEditingController _controller;
  set controller(CodeLineEditingController value) {
    if (identical(_controller, value)) return;
    if (attached) {
      _controller.removeListener(_onText);
      value.addListener(_onText);
    }
    _controller = value;
    _onText();
  }

  CodeIndicatorValueNotifier get notifier => _notifier;
  CodeIndicatorValueNotifier _notifier;
  set notifier(CodeIndicatorValueNotifier value) {
    if (identical(_notifier, value)) return;
    if (attached) {
      _notifier.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _notifier = value;
    markNeedsPaint();
  }

  TextStyle get textStyle => _textStyle;
  TextStyle _textStyle;
  set textStyle(TextStyle value) {
    if (_textStyle == value) return;
    _textStyle = value;
    _dropNumbers();
    markNeedsLayout();
  }

  TextStyle get focusedTextStyle => _focusedTextStyle;
  TextStyle _focusedTextStyle;
  set focusedTextStyle(TextStyle value) {
    if (_focusedTextStyle == value) return;
    _focusedTextStyle = value;
    _dropNumbers();
    markNeedsPaint();
  }

  void _onText() {
    final digits = _digitsOf(_controller);
    if (digits != _digits) {
      _digits = digits;
      markNeedsLayout();
    }
    // A fold changes the numbers below it.
    markNeedsPaint();
  }

  void _dropNumbers() {
    for (final painter in _painters.values) {
      painter.dispose();
    }
    _painters.clear();
  }

  TextPainter _layOut(String text, TextStyle style) => TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();

  /// The laid out [number], from now on the one drawn last.
  TextPainter _painterOf(_Number number) => _painters[number] =
      _painters.remove(number) ??
      _layOut('${number.number}', number.focused ? _focusedTextStyle : _textStyle);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _controller.addListener(_onText);
    _notifier.addListener(markNeedsPaint);
    // The text may have changed meanwhile.
    _onText();
  }

  @override
  void detach() {
    _controller.removeListener(_onText);
    _notifier.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _dropNumbers();
    super.dispose();
  }

  @override
  void systemFontsDidChange() {
    _dropNumbers();
    super.systemFontsDidChange();
  }

  @override
  void performLayout() {
    final widest = _layOut('0' * _digits, _textStyle);
    size = constraints.constrain(Size(widest.width, constraints.maxHeight));
    widest.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final value = _notifier.value;
    // Before the editor's first layout nothing is known about the lines.
    if (value == null || value.paragraphs.isEmpty) return;
    final canvas = context.canvas
      ..save()
      ..clipRect(offset & size);
    var line = _controller.index2lineIndex(value.paragraphs.first.index);
    for (final paragraph in value.paragraphs) {
      final painter = _painterOf((
        number: line + 1,
        focused: paragraph.index == value.focusedIndex,
      ));
      painter.paint(canvas, offset + Offset(size.width - painter.width, paragraph.offset.dy));
      line += _controller.codeLines[paragraph.index].lineCount;
    }
    canvas.restore();
    final kept = math.max(CodeLineNumbers.keptNumbers, value.paragraphs.length);
    while (_painters.length > kept) {
      _painters.remove(_painters.keys.first)!.dispose();
    }
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is! PointerDownEvent) return;
    final y = globalToLocal(event.position).dy;
    for (final paragraph in _notifier.value?.paragraphs ?? const <CodeLineRenderParagraph>[]) {
      if (y > paragraph.top && y < paragraph.bottom) {
        _controller.selectLine(paragraph.index);
        return;
      }
    }
  }
}

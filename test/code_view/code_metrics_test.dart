import 'package:flutter/painting.dart';
import 'package:flutter_code_agent/code_view/widgets/code_caret_place.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const style = TextStyle(fontSize: 13, height: 1.4);

  Size measured(String text) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    addTearDown(painter.dispose);
    return painter.size;
  }

  test('sizes are those of the text laid out', () {
    final metrics = CodeMetrics(style);

    expect(metrics.character, measured('M'));
    for (final text in <String>['', '  final a', '  final ab', 'Привет', '  final a']) {
      expect(metrics.widthOf(text), measured(text).width, reason: text);
    }
  });

  test('the same caret is measured once, however often it is asked for', () {
    final metrics = CodeMetrics(style);
    for (var i = 0; i < 3; i++) {
      metrics
        ..character
        ..widthOf('  final a');
    }
    expect(metrics.layouts, 2);

    metrics
      ..widthOf('  final ab')
      ..character;
    expect(metrics.layouts, 3);
  });

  test('the baseline is that of a line of the editor, which has a strut', () {
    final painter = TextPainter(
      text: const TextSpan(text: 'M', style: style),
      textDirection: TextDirection.ltr,
      strutStyle: StrutStyle(
        fontSize: style.fontSize,
        height: style.height,
        forceStrutHeight: true,
      ),
    )..layout();
    addTearDown(painter.dispose);

    expect(
      CodeMetrics(style).baseline,
      closeTo(painter.computeDistanceToActualBaseline(TextBaseline.alphabetic), 0.001),
    );
  });
}

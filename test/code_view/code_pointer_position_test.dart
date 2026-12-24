import 'package:flutter/painting.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';
import 'package:flutter_code_agent/code_view/widgets/code_caret_place.dart';
import 'package:flutter_code_agent/code_view/widgets/code_pointer_position.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

void main() {
  const gutter = 40.0;
  const padding = 5.0;
  const style = TextStyle(fontSize: 13, height: 1.4);
  late CodeMetrics metrics;
  late double char;
  late double line;

  setUp(() {
    metrics = CodeMetrics(style);
    addTearDown(metrics.dispose);
    Size(width: char, height: line) = metrics.character;
  });

  CodeLineEditingController editing() => CodeLineEditingController(
    codeLines: CodeLines.fromText(
      'void a() {\n  first();\n  second();\n}\nvoid b() {\n  third();\n}\n',
    ),
  );

  /// The middle of [column] on visual [row].
  Offset at(int row, int column) =>
      Offset(gutter + padding + column * char + char / 2, padding + row * line + line / 2);

  LspPosition? position(
    CodeLineEditingController editing,
    Offset local, {
    double scrollX = 0,
    double scrollY = 0,
    double topInset = 0,
  }) => codePositionAt(
    editing,
    local,
    gutterWidth: gutter,
    metrics: metrics,
    padding: padding,
    scrollX: scrollX,
    scrollY: scrollY,
    topInset: topInset,
  );

  test('a point on the text gives its document line and column', () {
    expect(position(editing(), at(1, 4)), const LspPosition(line: 1, character: 4));
  });

  test('vertical scroll moves the line', () {
    expect(
      position(editing(), at(2, 2), scrollY: 2 * line),
      const LspPosition(line: 4, character: 2),
    );
  });

  test('horizontal scroll moves the column', () {
    expect(
      position(editing(), at(1, 4), scrollX: 3 * char),
      const LspPosition(line: 1, character: 7),
    );
  });

  test('the find panel above the text shifts it down', () {
    final shifted = at(1, 4) + const Offset(0, 44);
    expect(position(editing(), shifted, topInset: 44), const LspPosition(line: 1, character: 4));
  });

  test('a folded block above counts its hidden lines', () {
    final folded = editing()..collapseChunk(0, 3);
    // The fold hides lines 1–2: visual line 2 is document line 4 (`void b() {`).
    expect(position(folded, at(2, 2)), const LspPosition(line: 4, character: 2));
  });

  test('past the end of a line, left of the text or below the last line is null', () {
    expect(position(editing(), at(0, 40)), isNull);
    expect(position(editing(), Offset(gutter - 2, padding + line / 2)), isNull);
    expect(position(editing(), at(30, 0)), isNull);
  });

  test('scrolled code under the line numbers or the find panel is not under the pointer', () {
    expect(position(editing(), Offset(gutter - 2, padding + line / 2), scrollX: 3 * char), isNull);
    expect(
      position(editing(), const Offset(gutter + 20, 30), scrollY: 2 * line, topInset: 44),
      isNull,
    );
  });

  group('codeRangeRect', () {
    LspRange range(int line, int start, int end, {int? endLine}) => LspRange(
      start: LspPosition(line: line, character: start),
      end: LspPosition(line: endLine ?? line, character: end),
    );

    Rect? rect(
      CodeLineEditingController editing,
      LspRange range, {
      double scrollX = 0,
      double scrollY = 0,
      double topInset = 0,
    }) => codeRangeRect(
      editing,
      range,
      gutterWidth: gutter,
      metrics: metrics,
      padding: padding,
      scrollX: scrollX,
      scrollY: scrollY,
      topInset: topInset,
    );

    test('is on the text, as high as the line', () {
      expect(
        rect(editing(), range(1, 2, 7)),
        rectMoreOrLessEquals(
          Rect.fromLTWH(gutter + padding + 2 * char, padding + line, 5 * char, line),
          epsilon: 0.001,
        ),
      );
    });

    test('moves with the scroll and the find panel, also out of the view', () {
      expect(
        rect(editing(), range(1, 2, 7), scrollX: 30, scrollY: 50, topInset: 44),
        rectMoreOrLessEquals(
          Rect.fromLTWH(gutter + padding + 2 * char - 30, padding + line - 6, 5 * char, line),
          epsilon: 0.001,
        ),
      );
    });

    test('a folded block above takes its hidden lines away; a line in it has none', () {
      final folded = editing()..collapseChunk(0, 3);

      expect(rect(folded, range(4, 5, 6))?.top, padding + 2 * line);
      expect(rect(folded, range(0, 5, 6))?.top, padding);
      expect(rect(folded, range(1, 2, 7)), isNull);
      expect(rect(folded, range(2, 2, 7)), isNull);
    });

    test('a line the text does not have, or a range over two lines, has none', () {
      expect(rect(editing(), range(40, 0, 1)), isNull);
      expect(rect(editing(), range(1, 2, 1, endLine: 2)), isNull);
    });

    for (final folded in const <bool>[false, true]) {
      test('a point in it is in the range${folded ? ', below a folded block' : ''}', () {
        final text = editing();
        if (folded) text.collapseChunk(0, 3);
        final name = range(5, 2, 7);
        final place = rect(text, name, scrollX: 12, scrollY: 7, topInset: 44)!;

        LspPosition? under(Offset point) =>
            position(text, point, scrollX: 12, scrollY: 7, topInset: 44);
        expect(under(place.topLeft + const Offset(0.1, 0.1)), name.start);
        expect(
          under(place.bottomRight - const Offset(0.1, 0.1)),
          const LspPosition(line: 5, character: 6),
        );
        expect(under(place.centerRight + const Offset(0.1, 0)), name.end);
      });
    }
  });

  group('on a line with characters of other widths', () {
    for (final (name, before) in const <(String, String)>[
      ('CJK', "f('漢字かな', "),
      ('a joined emoji', "f('👨‍👩‍👧', "),
      ('flags', "f('🇫🇷🇩🇪', "),
      ('a combined accent', "f('e\u0301e\u0301', "),
      ('Cyrillic', "f('Привет', "),
    ]) {
      test('$name: every point of a name is in it, and its rectangle is where it is drawn', () {
        final text = CodeLineEditingController(
          codeLines: CodeLines.fromText('a\n${before}other);'),
        );
        addTearDown(text.dispose);
        final painter = TextPainter(
          text: TextSpan(text: '${before}other);', style: style),
          textDirection: TextDirection.ltr,
        )..layout();
        addTearDown(painter.dispose);
        final start = before.length;
        final drawn = painter
            .getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: start + 5))
            .single
            .toRect();

        final place = codeRangeRect(
          text,
          LspRange(
            start: LspPosition(line: 1, character: start),
            end: LspPosition(line: 1, character: start + 5),
          ),
          gutterWidth: gutter,
          metrics: metrics,
          padding: padding,
          scrollX: 12,
          topInset: 44,
        )!;

        expect(place.left, moreOrLessEquals(gutter + padding + drawn.left - 12, epsilon: 0.001));
        expect(place.width, moreOrLessEquals(drawn.width, epsilon: 0.001));
        for (var i = 0; i < 5; i++) {
          for (final part in const <double>[0.05, 0.5, 0.95]) {
            final x = gutter + padding - 12 + drawn.left + (i + part) * drawn.width / 5;
            expect(
              position(text, Offset(x, 44 + padding + 1.5 * line), scrollX: 12, topInset: 44),
              LspPosition(line: 1, character: start + i),
            );
          }
        }
        // Past the end of the line there is no text.
        expect(
          position(text, Offset(gutter + padding + painter.width + 1, padding + 1.5 * line)),
          isNull,
        );
      });
    }

    test('a character of several parts is one place', () {
      const family = '👨‍👩‍👧';
      final text = CodeLineEditingController(codeLines: CodeLines.fromText('a$family b'));
      addTearDown(text.dispose);

      final columns = <int?>{
        for (var x = 0.0; x < 12 * char; x += char / 4)
          position(text, Offset(gutter + padding + x, padding + line / 2))?.character,
      };

      expect(columns, <int?>{0, 1, 1 + family.length, 2 + family.length, null});
    });

    test('moves over one line lay it out once; an ASCII line is never laid out', () {
      final text = CodeLineEditingController(
        codeLines: CodeLines.fromText("final name = other;\nf('漢字', other);"),
      );
      addTearDown(text.dispose);
      final before = metrics.layouts;
      void moveOver(int row, int start) {
        for (var column = 0; column < 12; column++) {
          position(text, at(row, column));
          codeRangeRect(
            text,
            LspRange(
              start: LspPosition(line: row, character: start),
              end: LspPosition(line: row, character: start + 5),
            ),
            gutterWidth: gutter,
            metrics: metrics,
            padding: padding,
          );
        }
      }

      moveOver(0, 13);
      expect(metrics.layouts, before);
      moveOver(1, 8);
      expect(metrics.layouts, before + 1);
    });
  });
}

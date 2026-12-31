import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/_core/widget/steady_sliver_list.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// Rows by their height, the newest last.
  Widget list(List<double> heights, ScrollController scroll) => Directionality(
    textDirection: TextDirection.ltr,
    child: CustomScrollView(
      controller: scroll,
      reverse: true,
      slivers: <Widget>[
        SliverPadding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          sliver: SteadySliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final row = heights.length - 1 - index;
                return SizedBox(key: ValueKey<int>(row), height: heights[row]);
              },
              childCount: heights.length,
              findChildIndexCallback: (key) => heights.length - 1 - (key as ValueKey<int>).value,
            ),
          ),
        ),
      ],
    ),
  );

  late ScrollController scroll;
  setUp(() {
    scroll = ScrollController();
    addTearDown(scroll.dispose);
  });

  double top(WidgetTester tester, int row) => tester.getTopLeft(find.byKey(ValueKey<int>(row))).dy;

  /// The row that crosses the upper edge of the window.
  int topRow(WidgetTester tester, int count) {
    for (var row = 0; row < count; row++) {
      final found = find.byKey(ValueKey<int>(row));
      if (found.evaluate().isNotEmpty && tester.getRect(found).bottom > 0) return row;
    }
    throw StateError('no row in sight');
  }

  testWidgets('at the end it follows the newest row', (tester) async {
    await tester.pumpWidget(list(List<double>.filled(30, 100), scroll));
    await tester.pumpWidget(list(<double>[...List<double>.filled(30, 100), 80], scroll));
    expect(scroll.offset, 0);
    expect(tester.getRect(find.byKey(const ValueKey<int>(30))).bottom, 600 - 16);
  });

  testWidgets('scrolled up it holds the place, whatever comes below', (tester) async {
    final heights = List<double>.filled(30, 100, growable: true);
    await tester.pumpWidget(list(heights, scroll));
    for (final offset in <double>[60, 250, 900]) {
      scroll.jumpTo(offset);
      await tester.pump();
      final row = topRow(tester, heights.length);
      final before = top(tester, row);

      heights.last += 70;
      await tester.pumpWidget(list(heights, scroll));
      expect(top(tester, row), moreOrLessEquals(before), reason: 'grown, at $offset');

      heights.add(400);
      await tester.pumpWidget(list(heights, scroll));
      expect(top(tester, row), moreOrLessEquals(before), reason: 'new, at $offset');

      heights.last = 30;
      await tester.pumpWidget(list(heights, scroll));
      expect(top(tester, row), moreOrLessEquals(before), reason: 'smaller, at $offset');
    }
  });

  testWidgets('also when more comes at once than the window holds', (tester) async {
    final random = Random(3);
    for (final (offset, count) in <(double, int)>[(60, 9), (900, 9), (900, 60), (2500, 200)]) {
      final heights = <double>[for (var i = 0; i < 60; i++) 20.0 + random.nextInt(300)];
      await tester.pumpWidget(list(heights, scroll));
      scroll.jumpTo(offset);
      await tester.pump();
      final row = topRow(tester, heights.length);
      final before = top(tester, row);
      heights.addAll(<double>[for (var i = 0; i < count; i++) 20.0 + random.nextInt(900)]);
      await tester.pumpWidget(list(heights, scroll));
      expect(top(tester, row), moreOrLessEquals(before), reason: '$count at $offset');
      scroll.jumpTo(0);
      await tester.pump();
      expect(scroll.offset, 0);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a long answer that is read while it is written stays', (tester) async {
    final heights = <double>[100, 100, 2000];
    await tester.pumpWidget(list(heights, scroll));
    scroll.jumpTo(700);
    await tester.pump();
    final before = top(tester, 2);
    for (var i = 0; i < 5; i++) {
      heights.last += 300;
      await tester.pumpWidget(list(heights, scroll));
      expect(top(tester, 2), moreOrLessEquals(before));
    }
  });

  testWidgets('it scrolls as any list does, also with rows that changed out of sight', (
    tester,
  ) async {
    final random = Random(7);
    final heights = <double>[for (var i = 0; i < 200; i++) 20.0 + random.nextInt(300)];
    await tester.pumpWidget(list(heights, scroll));
    var steps = 0;
    for (; steps < 400 && scroll.position.extentAfter > 0; steps++) {
      final row = topRow(tester, heights.length);
      final before = top(tester, row);
      final offset = scroll.offset;
      scroll.jumpTo(min(offset + 150, scroll.position.maxScrollExtent));
      await tester.pump();
      if (find.byKey(ValueKey<int>(row)).evaluate().isNotEmpty) {
        expect(top(tester, row), moreOrLessEquals(before + scroll.offset - offset));
      }
      if (steps.isEven) heights.last = 20.0 + random.nextInt(300);
      await tester.pumpWidget(list(heights, scroll));
    }
    expect(top(tester, 0), 16);

    for (; steps < 1200 && scroll.offset > 0; steps++) {
      scroll.jumpTo(max(scroll.offset - 150, 0));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
    expect(scroll.offset, 0);
    expect(tester.getRect(find.byKey(const ValueKey<int>(199))).bottom, 600 - 16);
  });

  testWidgets('one large step towards the end after the newest row changed', (tester) async {
    for (final change in <void Function(List<double>)>[
      (heights) => heights.last -= 15,
      (heights) => heights.last += 47,
      (heights) => heights.addAll(<double>[30, 50, 60]),
    ]) {
      for (var up = 300.0; up <= 1000; up += 100) {
        for (var down = 100.0; down < min(up - 50, 540); down += 20) {
          final heights = List<double>.filled(100, 40, growable: true);
          final scroll = ScrollController();
          await tester.pumpWidget(list(heights, scroll));
          scroll.jumpTo(up);
          await tester.pump();
          change(heights);
          await tester.pumpWidget(list(heights, scroll));
          // The oldest row that is still in sight after the step.
          final row = topRow(tester, heights.length) + (down / 40).ceil();
          final before = top(tester, row);
          scroll.jumpTo(scroll.offset - down);
          await tester.pump();
          expect(tester.takeException(), isNull, reason: 'up $up, down $down');
          expect(top(tester, row), before - down, reason: 'up $up, down $down');
          await tester.pumpWidget(const SizedBox());
          scroll.dispose();
        }
      }
    }
  });

  testWidgets('any change at any place is laid out', (tester) async {
    for (var seed = 0; seed < 300; seed++) {
      final random = Random(seed);
      // Every third feed has many small rows, which is where most of them change place at once.
      final most = seed % 3 == 0 ? 40 : 900;
      double height() =>
          (random.nextInt(4) == 0 ? 8 + random.nextInt(most) : 8 + random.nextInt(min(200, most)))
              .toDouble();
      final heights = <double>[for (var i = 0; i < 20 + random.nextInt(80); i++) height()];
      final scroll = ScrollController();
      await tester.pumpWidget(list(heights, scroll));
      for (var step = 0; step < 6; step++) {
        scroll.jumpTo(random.nextDouble() * scroll.position.maxScrollExtent);
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'seed $seed, scroll $step');
        // How long the feed is was a guess until its last rows were laid out.
        while (scroll.offset > scroll.position.maxScrollExtent) {
          scroll.jumpTo(scroll.position.maxScrollExtent);
          await tester.pump();
        }
        final row = topRow(tester, heights.length);
        switch (random.nextInt(4)) {
          case 0:
            for (var i = random.nextInt(300); i >= 0; i--) {
              heights.add(height());
            }
          case 1:
            heights.last = height();
          case 2:
            for (var i = row + 1; i < heights.length; i++) {
              heights[i] = height();
            }
          case _:
            if (heights.length - row > 3) heights.removeRange(row + 2, heights.length - 1);
        }
        await tester.pumpWidget(list(heights, scroll));
        expect(tester.takeException(), isNull, reason: 'seed $seed, change $step');
      }
      await tester.pumpWidget(const SizedBox());
      scroll.dispose();
    }
  });
}

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/widget/app_markdown.dart';
import 'package:flutter_code_agent/_core/widget/copy_on_hover.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_app.dart';

void main() {
  late List<String> copied;

  setUp(() => copied = <String>[]);

  Future<TestGesture> pump(WidgetTester tester, Widget child) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map<Object?, Object?>)['text']! as String);
      }
      return null;
    });
    await tester.pumpWidget(
      testApp(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 400, child: child),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(790, 590));
    addTearDown(mouse.removePointer);
    return mouse;
  }

  testWidgets('the button is there under the pointer and says that it copied', (tester) async {
    final mouse = await pump(tester, const CopyOnHover(text: 'the text', child: Text('shown')));
    expect(find.byTooltip('Copy'), findsNothing);

    await mouse.moveTo(tester.getCenter(find.byType(CopyOnHover)));
    await tester.pump();
    await tester.tap(find.byTooltip('Copy'));
    await tester.pump();
    expect(copied, <String>['the text']);
    expect(find.byIcon(Icons.check), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.byIcon(Icons.check), findsNothing);
    expect(find.byTooltip('Copy'), findsOneWidget);

    await mouse.moveTo(const Offset(790, 590));
    await tester.pump();
    expect(find.byTooltip('Copy'), findsNothing);
  });

  testWidgets('it can go away while it says that', (tester) async {
    final mouse = await pump(tester, const CopyOnHover(text: 'x', child: Text('shown')));
    await mouse.moveTo(tester.getCenter(find.byType(CopyOnHover)));
    await tester.pump();
    await tester.tap(find.byTooltip('Copy'));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a block of code is copied without its fence', (tester) async {
    final mouse = await pump(
      tester,
      const AppMarkdown(
        data: 'Look:\n\n```dart\nfinal a = 1;\nfinal b = 2;\n```\n',
        selectable: true,
        copyableCode: true,
      ),
    );
    await mouse.moveTo(tester.getCenter(find.textContaining('final a', findRichText: true).first));
    await tester.pump();
    // In the corner of the block, which is as wide as the text.
    expect(tester.getTopRight(find.byTooltip('Copy')).dx, greaterThan(380));
    await tester.tap(find.byTooltip('Copy'));
    await tester.pump();
    expect(copied, <String>['final a = 1;\nfinal b = 2;']);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a block of code in a list has room for it too', (tester) async {
    await pump(
      tester,
      const AppMarkdown(
        data: '- run\n\n  ```bash\n  ls\n  ```\n',
        selectable: true,
        copyableCode: true,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(CopyOnHover)).width, greaterThan(300));
  });

  testWidgets('elsewhere a block of code has no button', (tester) async {
    final mouse = await pump(tester, const AppMarkdown(data: '```\nfinal a = 1;\n```'));
    await mouse.moveTo(tester.getCenter(find.textContaining('final a', findRichText: true).first));
    await tester.pump();
    expect(find.byTooltip('Copy'), findsNothing);
  });
}

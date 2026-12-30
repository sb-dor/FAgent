import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/widget/path_menu.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_app.dart';

void main() {
  late List<String> copied;

  setUp(() => copied = <String>[]);

  Future<void> open(
    WidgetTester tester, {
    String path = '/p/lib/main.dart',
    String? root = '/p',
    VoidCallback? onReveal,
    VoidCallback? onOpenExternally,
    VoidCallback? onClose,
  }) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map<Object?, Object?>)['text']! as String);
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      testApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showPathMenu(
              context: context,
              position: const Offset(10, 10),
              path: path,
              root: root,
              onReveal: onReveal,
              onOpenExternally: onOpenExternally,
              onClose: onClose,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String title) async {
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
  }

  testWidgets('copies the path, and the path in the project', (tester) async {
    await open(tester);
    await choose(tester, 'Copy path');
    await open(tester);
    await choose(tester, 'Copy relative path');
    expect(copied, <String>['/p/lib/main.dart', 'lib/main.dart']);
  });

  testWidgets('a path outside the project has no relative one', (tester) async {
    await open(tester, path: '/q/a.dart');
    expect(find.text('Copy path'), findsOneWidget);
    expect(find.text('Copy relative path'), findsNothing);
  });

  testWidgets('offers only what there is something to do with', (tester) async {
    await open(tester);
    expect(find.text('Show in Finder'), findsNothing);
    expect(find.text('Open in default app'), findsNothing);
    expect(find.text('Close'), findsNothing);
  });

  testWidgets('calls what was chosen', (tester) async {
    final calls = <String>[];
    for (final title in <String>['Close', 'Open in default app', 'Show in Finder']) {
      await open(
        tester,
        onClose: () => calls.add('close'),
        onOpenExternally: () => calls.add('open'),
        onReveal: () => calls.add('reveal'),
      );
      await choose(tester, title);
    }
    expect(calls, <String>['close', 'open', 'reveal']);
  });
}

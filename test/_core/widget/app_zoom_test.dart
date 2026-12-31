import 'package:flutter_code_agent/_core/utils/global_rect.dart';
import 'package:flutter_code_agent/_core/widget/app_menu.dart';
import 'package:flutter_code_agent/_core/widget/app_zoom.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_app.dart';

void main() {
  Widget zoomed(double zoom, Widget child) => testApp(
    child,
    builder: (_, app) => AppZoom(zoom: zoom, child: app!),
  );

  testWidgets('the window is laid out in the room that is left', (tester) async {
    useDesktopView(tester);
    late Size size;
    final field = TextEditingController();
    addTearDown(field.dispose);
    Widget page() => Column(
      children: <Widget>[
        Builder(
          builder: (context) {
            size = MediaQuery.sizeOf(context);
            return const SizedBox(key: Key('box'), width: 100, height: 50);
          },
        ),
        TextField(controller: field),
        const TextField(key: Key('own state')),
      ],
    );
    await tester.pumpWidget(zoomed(1, page()));
    expect(size, const Size(1280, 800));
    await tester.enterText(find.byKey(const Key('own state')), 'kept');

    await tester.pumpWidget(zoomed(1.25, page()));
    expect(size, const Size(1024, 640));
    final box = find.byKey(const Key('box'));
    expect(tester.getBottomRight(box) - tester.getTopLeft(box), const Offset(125, 62.5));
    expect(find.text('kept'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('not so large that the window has no room', (tester) async {
    tester.view
      ..physicalSize = const Size(1080, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late (Size, double) seen;
    await tester.pumpWidget(
      zoomed(
        1.5,
        Builder(
          builder: (context) {
            seen = (MediaQuery.sizeOf(context), AppZoom.limitOf(context));
            return const SizedBox();
          },
        ),
      ),
    );
    expect(seen.$1.width, closeTo(900, 0.01));
    expect(seen.$1.height, closeTo(750, 0.01));
    expect(seen.$2, closeTo(1.2, 0.001));
  });

  testWidgets('a menu stands at its button and takes clicks', (tester) async {
    useDesktopView(tester);
    String? picked;
    await tester.pumpWidget(
      zoomed(
        1.3,
        Align(
          alignment: const Alignment(0.5, -0.5),
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final box = context.findRenderObject()! as RenderBox;
                picked = await showAppMenu<String>(
                  context: context,
                  anchor: box.globalRect,
                  width: 200,
                  sections: const <AppMenuSection<String>>[
                    AppMenuSection<String>(
                      items: <AppMenuItem<String>>[AppMenuItem<String>(value: 'a', title: 'First')],
                    ),
                  ],
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final button = tester.getRect(find.byType(TextButton));
    final row = tester.getRect(find.text('First'));
    expect(row.top, inInclusiveRange(button.bottom, button.bottom + 40));
    expect(row.left, inInclusiveRange(button.left, button.left + 60));

    await tester.tap(find.text('First'));
    await tester.pumpAndSettle();
    expect(picked, 'a');
  });
}

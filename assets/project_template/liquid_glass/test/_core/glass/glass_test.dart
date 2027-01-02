import 'package:flutter_test/flutter_test.dart';
import 'package:g1455/g1455.dart';
import 'package:material_ui/material_ui.dart';
import 'package:{{package}}/_core/glass/clear_of_glass.dart';
import 'package:{{package}}/_core/glass/floating_glass.dart';
import 'package:{{package}}/_core/glass/glass_panels_host.dart';
import 'package:{{package}}/_core/glass/glass_setting.dart';

import 'fake_glass_platform.dart';

/// An app with a list under a panel of 100 at the top and one of 80 at the bottom.
Widget _app({required GlassSetting? setting, bool highContrast = false}) => MaterialApp(
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(highContrast: highContrast),
    child: GlassPanelsHost(setting: setting, child: child!),
  ),
  home: Scaffold(
    body: Stack(
      children: <Widget>[
        ListView(
          children: <Widget>[
            for (var i = 0; i < 40; i++)
              ClearOfGlass(
                top: 100,
                bottom: 80,
                child: ListTile(title: Text('Row $i')),
              ),
          ],
        ),
        const Positioned(
          top: 20,
          left: 16,
          right: 16,
          height: 80,
          child: FloatingGlass(child: Text('Panel')),
        ),
      ],
    ),
  ),
);

GlassTier _tier(WidgetTester tester) => tester.widget<GlassHost>(find.byType(GlassHost)).tier.tier;

void main() {
  final iOS = TargetPlatformVariant.only(TargetPlatform.iOS);

  testWidgets('the panels are glass only when iOS allows it', (tester) async {
    final platform = FakeGlassPlatform();
    final setting = startedGlassSetting(platform);
    addTearDown(setting.dispose);
    await tester.pumpWidget(_app(setting: setting));
    expect(_tier(tester), GlassTier.opaque, reason: 'iOS has not answered yet');

    platform.tell();
    await tester.pump();
    // The first frame of glass has no picture of the page yet.
    await tester.pump();
    expect(_tier(tester), GlassTier.full);

    platform.tell(reducesTransparency: true);
    await tester.pump();
    expect(_tier(tester), GlassTier.opaque);

    platform.tell(isWeak: true);
    await tester.pump();
    expect(_tier(tester), GlassTier.opaque);
  }, variant: iOS);

  testWidgets('with Increase Contrast the panels are opaque', (tester) async {
    final platform = FakeGlassPlatform();
    final setting = startedGlassSetting(platform);
    addTearDown(setting.dispose);
    platform.tell();

    await tester.pumpWidget(_app(setting: setting, highContrast: true));

    expect(_tier(tester), GlassTier.opaque);
  }, variant: iOS);

  testWidgets('without a setting there is no host and the page is as it was', (tester) async {
    expect(hasGlass, isFalse);

    await tester.pumpWidget(_app(setting: null));

    expect(find.byType(GlassHost), findsNothing);
    expect(find.text('Panel'), findsOneWidget);
  }, variant: TargetPlatformVariant.all(excluding: const <TargetPlatform>{TargetPlatform.iOS}));

  testWidgets('a row that is gone to stops clear of the panels', (tester) async {
    await tester.pumpWidget(_app(setting: null));
    final list = tester.getRect(find.byType(ListView));
    final row = find.widgetWithText(ListTile, 'Row 20', skipOffstage: false);
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    final top = position.pixels + tester.getRect(row).top;

    // Under the panel at the top.
    position.jumpTo(top);
    await tester.pump();
    tester.renderObject(row).showOnScreen();
    await tester.pumpAndSettle();
    expect(tester.getRect(row).top, moreOrLessEquals(list.top + 100));

    // Under the panel at the bottom.
    position.jumpTo(top + tester.getSize(row).height - list.height);
    await tester.pump();
    tester.renderObject(row).showOnScreen();
    await tester.pumpAndSettle();
    expect(tester.getRect(row).bottom, moreOrLessEquals(list.bottom - 80));
  });
}

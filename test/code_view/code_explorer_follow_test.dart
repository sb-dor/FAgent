import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/widgets/code_explorer.dart';
import 'package:flutter_code_agent/code_view/widgets/code_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_code_view_state_repository.dart';
import '../support/test_app.dart';

/// The explorer follows the file on screen: its folders open, its row is marked and in view.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const root = '/p';
  const deep = '$root/lib/settings/widgets/settings_screen.dart';
  const near = '$root/lib/a_first.dart';
  const last = '$root/zz_last.dart';
  late MemoryCodeFilesRepository files;
  late CodeWorkspace workspace;

  setUp(() {
    files = MemoryCodeFilesRepository(
      files: <String, String>{
        deep: 'class SettingsScreen {}\n',
        near: 'void first() {}\n',
        last: 'void last() {}\n',
        // More rows than the pane shows, before and after the folder of [deep].
        for (var i = 10; i < 60; i++) '$root/lib/feature_$i/feature.dart': '',
        for (var i = 10; i < 60; i++) '$root/lib/theme_$i/theme.dart': '',
      },
    );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> pump(WidgetTester tester, {bool showExplorer = true}) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(CodeView(workspace: workspace, onOpenExternally: (_) {}, showExplorer: showExplorer)),
    );
    await settle(tester);
  }

  void testCode(String description, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(description, (tester) async {
        workspace = CodeWorkspace(
          projectId: 1,
          root: root,
          files: files,
          state: MemoryCodeViewStateRepository(),
        );
        await body(tester);
        await tester.pumpWidget(const SizedBox.shrink());
        workspace.dispose();
        await tester.pump(const Duration(seconds: 1));
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  Future<void> go(WidgetTester tester, String path) async {
    await tester.runAsync(() => workspace.navigateTo(path));
    await settle(tester);
  }

  Finder row(String name) =>
      find.descendant(of: find.byType(CodeExplorer), matching: find.text(name)).hitTestable();

  ScrollPosition scroll(WidgetTester tester) => tester
      .state<ScrollableState>(
        find.descendant(of: find.byType(CodeExplorer), matching: find.byType(Scrollable)),
      )
      .position;

  /// The names of the marked rows on screen.
  List<String> marked(WidgetTester tester) {
    final soft = tester.element(find.byType(CodeExplorer)).colors.accentSoft;
    return <String>[
      for (final material in tester.widgetList<Material>(
        find.descendant(of: find.byType(CodeExplorer), matching: find.byType(Material)),
      ))
        if (material.color == soft)
          tester
              .widget<Text>(
                find.descendant(of: find.byWidget(material), matching: find.byType(Text)),
              )
              .data!,
    ];
  }

  testCode('a jump opens the folders of the file, marks it and scrolls to it', (tester) async {
    await pump(tester);
    expect(row('settings_screen.dart'), findsNothing);

    await go(tester, deep);

    expect(row('settings_screen.dart'), findsOneWidget);
    expect(marked(tester), <String>['settings_screen.dart']);
    // In the middle, with its folders above it, as in VS Code.
    final pane = tester.getRect(find.byType(CodeExplorer));
    expect(tester.getCenter(row('settings_screen.dart')).dy, closeTo(pane.center.dy, 30));
  });

  testCode('another tab and the way back move the mark and the list', (tester) async {
    await pump(tester);
    await go(tester, deep);
    await go(tester, last);
    expect(marked(tester), <String>['zz_last.dart']);
    expect(row('zz_last.dart'), findsOneWidget);
    expect(row('settings_screen.dart'), findsNothing);

    workspace.tabs.activate(deep);
    await settle(tester);
    expect(marked(tester), <String>['settings_screen.dart']);
    expect(row('settings_screen.dart'), findsOneWidget);

    await tester.runAsync(() => workspace.navigateTo(last));
    await tester.runAsync(workspace.goBack);
    await settle(tester);
    expect(marked(tester), <String>['settings_screen.dart']);
    expect(row('settings_screen.dart'), findsOneWidget);
  });

  testCode('a file that is in view does not move the list', (tester) async {
    await pump(tester);
    await go(tester, deep);
    scroll(tester).jumpTo(scroll(tester).pixels + 40);
    await settle(tester);
    final before = scroll(tester).pixels;
    await tester.tap(row('settings'));
    await settle(tester);
    await tester.tap(row('settings'));
    await settle(tester);

    expect(scroll(tester).pixels, before);

    files.put('$root/lib/settings/widgets/beside.dart', '');
    await settle(tester);
    await tester.tap(row('beside.dart'));
    await settle(tester);
    expect(marked(tester), <String>['beside.dart']);
    expect(scroll(tester).pixels, before);
  });

  testCode('a folder the user closed stays closed until another file is shown', (tester) async {
    await pump(tester);
    await go(tester, deep);

    await tester.tap(row('widgets'));
    await settle(tester);
    expect(row('settings_screen.dart'), findsNothing);
    // Typing tells the tabs' listeners too.
    workspace.tabs.active!.editing.text = 'class SettingsScreen { }\n';
    await settle(tester);
    expect(row('settings_screen.dart'), findsNothing);

    await go(tester, last);
    await go(tester, deep);
    expect(row('settings_screen.dart'), findsOneWidget);
  });

  testCode('an own scroll stays when the folder on screen changes', (tester) async {
    await pump(tester);
    await go(tester, deep);

    scroll(tester).jumpTo(0);
    await settle(tester);
    files.put('$root/lib/created.dart', '');
    await settle(tester);

    expect(row('created.dart'), findsNothing);
    expect(scroll(tester).pixels, 0);
  });

  testCode('an explorer that appears later shows the file at once', (tester) async {
    await pump(tester, showExplorer: false);
    await go(tester, deep);

    await pump(tester);

    expect(marked(tester), <String>['settings_screen.dart']);
    expect(row('settings_screen.dart'), findsOneWidget);
  });

  testCode('a renamed file is followed to its new row', (tester) async {
    const renamed = '$root/lib/theme_59/renamed_screen.dart';
    await pump(tester);
    await go(tester, deep);

    // The tab changes first; the explorer hears of the file with the watch.
    files.put(renamed, 'class Renamed {}\n', notify: false);
    await tester.runAsync(() => workspace.tabs.replaceFile(deep, renamed));
    await settle(tester);

    expect(marked(tester), <String>['renamed_screen.dart']);
    expect(row('renamed_screen.dart'), findsOneWidget);
  });

  testCode('a file outside the project marks nothing and moves nothing', (tester) async {
    files.put('/sdk/framework.dart', 'class Widget {}\n', notify: false);
    await pump(tester);
    await go(tester, deep);
    final before = scroll(tester).pixels;

    await go(tester, '/sdk/framework.dart');

    expect(marked(tester), isEmpty);
    expect(scroll(tester).pixels, before);
    expect(row('settings_screen.dart'), findsOneWidget);
  });

  testCode('closing the last tab takes the mark away', (tester) async {
    await pump(tester);
    await go(tester, near);
    expect(marked(tester), <String>['a_first.dart']);

    workspace.tabs.close(near);
    await settle(tester);

    expect(marked(tester), isEmpty);
  });
}

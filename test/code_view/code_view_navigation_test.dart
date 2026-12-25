import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/code_view/controller/code_navigation_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/controller/file_tree_controller.dart';
import 'package:flutter_code_agent/code_view/models/project_change.dart';
import 'package:flutter_code_agent/code_view/widgets/code_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_code_view_state_repository.dart';
import '../support/memory_dart_analysis_repository.dart';
import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const root = '/p';
  const main = '$root/lib/main.dart';
  const other = '$root/lib/other.dart';
  late MemoryCodeFilesRepository files;
  late CodeWorkspace workspace;

  setUp(() {
    files = MemoryCodeFilesRepository(
      files: <String, String>{main: 'void main() {\n  other();\n}\n', other: 'void other() {}\n'},
    );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> pump(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    workspace = CodeWorkspace(
      projectId: 1,
      root: root,
      files: files,
      state: MemoryCodeViewStateRepository(),
    );
    await tester.pumpWidget(testApp(CodeView(workspace: workspace, onOpenExternally: (_) {})));
    await tester.runAsync(() => workspace.tabs.open(main));
    await settle(tester);
  }

  void testCode(String description, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(description, (tester) async {
        await body(tester);
        await tester.pumpWidget(const SizedBox.shrink());
        workspace.dispose();
        await tester.pump(const Duration(seconds: 1));
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  Future<void> focusAt(WidgetTester tester, CodeLineSelection selection) async {
    await tester.tap(find.byType(CodeEditor));
    await tester.pump();
    workspace.tabs.active!.editing.selection = selection;
    await tester.pump();
  }

  Future<void> keys(WidgetTester tester, LogicalKeyboardKey key, {bool shift = false}) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await settle(tester);
  }

  testCode('⌃- and ⌃⇧- go back to the place a jump left and forward', (tester) async {
    await pump(tester);
    await focusAt(tester, const CodeLineSelection.collapsed(index: 1, offset: 4));

    await tester.runAsync(() => workspace.navigateTo(other));
    await settle(tester);
    expect(workspace.tabs.active?.path, other);
    expect(workspace.history.canGoBack, isTrue);

    await keys(tester, LogicalKeyboardKey.minus);
    expect(workspace.tabs.active?.path, main);
    expect(
      workspace.tabs.active?.editing.selection,
      const CodeLineSelection.collapsed(index: 1, offset: 4),
    );

    await keys(tester, LogicalKeyboardKey.minus, shift: true);
    expect(workspace.tabs.active?.path, other);
  });

  testCode('the back button is disabled without history and goes back with it', (tester) async {
    await pump(tester);
    IconButton back() => tester.widget<IconButton>(
      find.ancestor(of: find.byIcon(Icons.arrow_back), matching: find.byType(IconButton)),
    );
    IconButton forward() => tester.widget<IconButton>(
      find.ancestor(of: find.byIcon(Icons.arrow_forward), matching: find.byType(IconButton)),
    );
    expect(back().onPressed, isNull);
    expect(forward().onPressed, isNull);
    expect(find.byTooltip('Back (⌃-)'), findsOneWidget);
    expect(find.byTooltip('Forward (⌃⇧-)'), findsOneWidget);

    await tester.runAsync(
      () => workspace.navigateTo(other, at: const LspPosition(line: 0, character: 5)),
    );
    await settle(tester);
    expect(back().onPressed, isNotNull);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await settle(tester);
    expect(workspace.tabs.active?.path, main);
    expect(forward().onPressed, isNotNull);
  });

  testCode('a place whose file was deleted is skipped', (tester) async {
    const gone = '$root/lib/gone.dart';
    files.put(gone, 'x\n', notify: false);
    await pump(tester);
    await tester.runAsync(() => workspace.navigateTo(gone));
    await tester.runAsync(() => workspace.navigateTo(other));
    workspace.tabs.close(gone);
    files.files.remove(gone);
    await settle(tester);

    await tester.runAsync(workspace.goBack);
    await settle(tester);
    // gone.dart is skipped: back lands on main.dart.
    expect(workspace.tabs.active?.path, main);
  });

  testCode('one ⌃- after Open all goes back to the file and caret of the click', (tester) async {
    CodeReference row(String path, int line) => (
      path: path,
      label: path,
      line: line,
      column: 0,
      start: 0,
      end: 1,
      text: '',
      created: false,
    );
    await pump(tester);
    await focusAt(tester, const CodeLineSelection.collapsed(index: 1, offset: 4));

    // The file of the click is one of the opened ones, so its caret moves.
    final opened = await tester.runAsync(
      () => workspace.openAll(<CodeReference>[row(other, 0), row(main, 2), row(main, 0)]),
    );
    await settle(tester);
    expect(opened, isTrue);
    expect(workspace.tabs.active?.path, other);
    expect(workspace.tabs.tabs.first.editing.selection.extentIndex, 2);

    await keys(tester, LogicalKeyboardKey.minus);

    expect(workspace.tabs.active?.path, main);
    expect(
      workspace.tabs.active?.editing.selection,
      const CodeLineSelection.collapsed(index: 1, offset: 4),
    );
    expect(workspace.history.canGoBack, isFalse);
  });

  group('a renamed file', () {
    const renamed = '$root/lib/renamed.dart';

    /// The change that gives [other] the name [renamed] and `other` the name `renamed` in both files.
    Future<ProjectChange> rename() async => ProjectChange(<FileChangeStep>[
      for (final path in <String>[main, other])
        await () async {
          final before = await workspace.changes.textOf(path);
          return (
            from: path,
            to: path == other ? renamed : path,
            before: before,
            after: before.replaceAll('other', 'renamed'),
          );
        }(),
    ]);

    List<String> treeFiles() => switch (workspace.tree.state) {
      FileTree$LoadedState(:final rows) => <String>[
        for (final row in rows)
          if (!row.node.isDirectory) row.node.path,
      ],
      _ => const <String>[],
    };

    testCode('is in its tab, the explorer and the way back; an undo brings the old one', (
      tester,
    ) async {
      await pump(tester);
      workspace.tree.reveal(main);
      await tester.runAsync(
        () => workspace.navigateTo(other, at: const LspPosition(line: 0, character: 5)),
      );
      await tester.runAsync(() => workspace.navigateTo(main));
      await settle(tester);
      expect(treeFiles(), <String>[main, other]);

      final change = (await tester.runAsync(rename))!;
      final result = await tester.runAsync(() => workspace.changes.apply(change));
      await settle(tester);

      expect(result!.refusal, isNull);
      expect(workspace.tabs.tabs.map((tab) => tab.path), <String>[main, renamed]);
      expect(treeFiles(), <String>[main, renamed]);
      expect(find.text('other.dart'), findsNothing);
      await tester.runAsync(workspace.goBack);
      await settle(tester);
      expect(workspace.tabs.active!.path, renamed);
      expect(
        workspace.tabs.active!.editing.selection,
        const CodeLineSelection.collapsed(index: 0, offset: 5),
      );

      await tester.runAsync(() => workspace.changes.undo(change));
      await settle(tester);
      expect(workspace.tabs.tabs.map((tab) => tab.path), <String>[main, other]);
      expect(workspace.tabs.active!.path, other);
      expect(treeFiles(), <String>[main, other]);
      await tester.runAsync(workspace.goForward);
      await settle(tester);
      expect(workspace.tabs.active!.path, main);
    });

    for (final (name, away) in <(String, double)>[('in', 60), ('out of', 2000)]) {
      testCode('is scrolled as it was with the caret $name view, and has the keyboard', (
        tester,
      ) async {
        files.put(
          other,
          <String>[
            'void other() {}',
            for (var i = 0; i < 300; i++) '// $i ${'x' * 300}',
          ].join('\n'),
          notify: false,
        );
        await pump(tester);
        await tester.runAsync(() => workspace.tabs.open(other, line: 200, column: 150));
        await settle(tester);
        await tester.tap(find.byType(CodeEditor));
        workspace.tabs.active!.editing.selection = const CodeLineSelection.collapsed(
          index: 199,
          offset: 150,
        );
        await settle(tester);
        final before = workspace.viewOf(workspace.tabs.active!);
        final position = before.scroll.verticalScroller.position;
        position.jumpTo(position.pixels - away);
        before.scroll.horizontalScroller.jumpTo(1200);
        await tester.pump();
        final (down, right) = (
          before.scroll.verticalScroller.offset,
          before.scroll.horizontalScroller.offset,
        );
        expect(down, greaterThan(1000));

        final change = (await tester.runAsync(rename))!;
        await tester.runAsync(() => workspace.changes.apply(change));
        await settle(tester);

        final after = workspace.viewOf(workspace.tabs.active!);
        expect(workspace.tabs.active!.path, renamed);
        expect(after, isNot(same(before)));
        expect(after.scroll.verticalScroller.offset, down);
        expect(after.scroll.horizontalScroller.offset, right);
        expect(after.focus.hasFocus, isTrue);

        // Only then: a jump to the caret shows it, from another tab too.
        await tester.runAsync(() => workspace.navigateTo(main));
        await settle(tester);
        await tester.runAsync(
          () => workspace.navigateTo(renamed, at: const LspPosition(line: 199, character: 150)),
        );
        await settle(tester);
        final top = after.scroll.verticalScroller.offset;
        expect(top + after.scroll.verticalScroller.position.viewportDimension, greaterThan(3264));
      });
    }

    test('has no errors of its old name; the analysis hears of the new one', () async {
      final analysis = MemoryDartAnalysisRepository();
      workspace = CodeWorkspace(
        projectId: 1,
        root: root,
        files: files,
        state: MemoryCodeViewStateRepository(),
        analysis: analysis,
      );
      addTearDown(workspace.close);
      await workspace.tabs.open(other);
      analysis.push(
        const DartFileDiagnostics(other, <DartDiagnostic>[
          DartDiagnostic(
            range: LspRange(
              start: LspPosition(line: 0, character: 0),
              end: LspPosition(line: 0, character: 4),
            ),
            severity: DartSeverity.error,
            message: 'wrong',
          ),
        ]),
      );
      await pumpEventQueue();
      expect(workspace.filesWithErrors.value, <String>{other});
      analysis.calls.clear();

      await workspace.changes.apply(await rename());

      expect(workspace.filesWithErrors.value, isEmpty);
      expect(analysis.calls.where((call) => call.$1 != 'change'), <(String, String, String?)>[
        ('close', other, null),
        ('open', renamed, 'void renamed() {}\n'),
      ]);
    });
  });
}

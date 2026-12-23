import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/widgets/code_completion_list.dart';
import 'package:flutter_code_agent/code_view/widgets/code_line_numbers.dart';
import 'package:flutter_code_agent/code_view/widgets/code_view.dart';
import 'package:flutter_code_agent/snippets/models/snippet_library.dart';
import 'package:flutter_code_agent/snippets/models/snippet_template.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_code_view_state_repository.dart';
import '../support/memory_dart_analysis_repository.dart';
import '../support/memory_snippets_repository.dart';
import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const root = '/p';
  const main = '$root/lib/main.dart';
  const readme = '$root/README.md';
  const pubspec = '$root/pubspec.yaml';
  const outside = '/sdk/lib/row.dart';
  late MemoryCodeFilesRepository files;
  late MemoryDartAnalysisRepository analysis;
  late MemorySnippetsRepository snippets;
  late CodeWorkspace workspace;

  DartCompletion item(
    String label, {
    DartCompletionKind kind = DartCompletionKind.classType,
    String? sort,
  }) => DartCompletion(
    label: label,
    kind: kind,
    insertText: label,
    sortText: sort,
    detail: 'detail of $label',
  );

  final answer = <DartCompletion>[
    item('String', sort: '1'),
    item('StatefulWidget', sort: '2'),
    item('StatelessWidget', sort: '3'),
    item('int', sort: '4'),
  ];

  setUp(() {
    files = MemoryCodeFilesRepository(
      files: <String, String>{
        main: '\n',
        readme: '\n',
        outside: 'row',
        pubspec: '\ndependencies:\n',
      },
    );
    analysis = MemoryDartAnalysisRepository(onComplete: (path, text, position) => answer);
    snippets = MemorySnippetsRepository(
      SnippetLibrary(
        builtin: const <SnippetTemplate>[
          SnippetTemplate(
            prefixes: <String>['row'],
            description: 'Row with children',
            body: r'Row(children: [$0])',
          ),
          SnippetTemplate(
            prefixes: <String>['align'],
            description: 'An alignment',
            body: r'Main.${1|start,end,center|}, ${2:name}',
          ),
        ],
      ),
    );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<CodeDocument> pump(
    WidgetTester tester, {
    String path = main,
    Size size = const Size(1280, 800),
    Locale locale = const Locale('en'),
    bool dark = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    workspace = CodeWorkspace(
      projectId: 1,
      root: root,
      files: files,
      state: MemoryCodeViewStateRepository(),
      analysis: analysis,
      snippets: snippets,
    );
    await tester.pumpWidget(
      testApp(
        CodeView(workspace: workspace, onOpenExternally: (_) {}),
        locale: locale,
        theme: dark ? AppTheme.dark() : AppTheme.light(),
      ),
    );
    final document = (await tester.runAsync(() => workspace.tabs.open(path)))!;
    await settle(tester);
    await tester.tap(find.byType(CodeEditor));
    await tester.pump();
    document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 0);
    await tester.pump();
    return document;
  }

  void testCode(String description, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(description, (tester) async {
        await body(tester);
        await tester.pumpWidget(const SizedBox.shrink());
        workspace.dispose();
        await tester.pump(const Duration(seconds: 1));
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  Future<void> type(WidgetTester tester, CodeDocument document, String text) async {
    document.editing.replaceSelection(text);
    await settle(tester);
  }

  Finder rows() => find.descendant(
    of: find.byType(CodeCompletionList),
    matching: find.byType(CodeCompletionRow),
  );

  List<String> labels(WidgetTester tester) =>
      tester.widgetList<CodeCompletionRow>(rows()).map((row) => row.item.label).toList();

  testCode('typing a letter opens the list with the rows of the answer', (tester) async {
    final document = await pump(tester);

    await type(tester, document, 'S');

    expect(labels(tester), <String>['String', 'StatefulWidget', 'StatelessWidget']);
    expect(find.text('detail of String'), findsOneWidget);
    expect(analysis.calls.where((call) => call.$1 == 'complete'), hasLength(1));
  });

  testCode('typing more narrows it, a name match first', (tester) async {
    final document = await pump(tester);
    await type(tester, document, 'Stat');

    expect(labels(tester), <String>['StatefulWidget', 'StatelessWidget']);

    await type(tester, document, 'el');
    expect(labels(tester), <String>['StatelessWidget']);
  });

  testCode('. opens it with everything', (tester) async {
    final document = await pump(tester);

    await type(tester, document, 'x.');

    expect(labels(tester), hasLength(4));
  });

  testCode('⌃Space opens it with nothing typed', (tester) async {
    await pump(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await settle(tester);

    expect(labels(tester), hasLength(4));
  });

  group('a change of the list', () {
    /// What [change] builds and paints, by the names of the widgets and render objects.
    Future<({List<Widget> built, Set<RenderObject> painted})> work(
      Future<void> Function() change,
    ) async {
      final built = <Widget>[];
      final painted = <RenderObject>{};
      debugOnRebuildDirtyWidget = (element, _) => built.add(element.widget);
      debugOnProfilePaint = painted.add;
      try {
        await change();
      } finally {
        debugOnRebuildDirtyWidget = null;
        debugOnProfilePaint = null;
      }
      return (built: built, painted: painted);
    }

    /// What draws the text and the line numbers.
    void expectEditorUntouched(
      WidgetTester tester,
      ({List<Widget> built, Set<RenderObject> painted}) work,
    ) {
      expect(work.built.whereType<CodeEditor>(), isEmpty);
      expect(work.painted, isNot(contains(tester.renderObject(find.byType(CodeLineNumbers)))));
      expect(
        work.painted.where((object) => '${object.runtimeType}' == '_CodeFieldRender'),
        isEmpty,
      );
    }

    List<DartCompletion> answerOf(String name) => <DartCompletion>[
      for (var i = 0; i < 40; i++) item('Stat$name$i', sort: '$i'.padLeft(3, '0')),
    ];

    setUp(() => analysis.onComplete = (path, text, position) => answerOf('a'));

    testCode('by an answer leaves the editor alone', (tester) async {
      final document = await pump(tester);
      await type(tester, document, 'St');
      final later = Completer<List<DartCompletion>>();
      analysis.onComplete = (path, text, position) => later.future;
      // The key itself changes the text, and its colors come a little later.
      await type(tester, document, 'a');
      await settle(tester);
      expect(labels(tester).first, 'Stata0');

      later.complete(answerOf('ab'));
      final change = await work(() => settle(tester));

      expect(labels(tester).first, 'Statab0');
      expect(change.built.whereType<CodeCompletionRow>(), isNotEmpty);
      expectEditorUntouched(tester, change);
    });

    testCode('by ↓ builds the two rows it moves between', (tester) async {
      final document = await pump(tester);
      await type(tester, document, 'St');

      final change = await work(() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      });

      expect(tester.widget<CodeCompletionRow>(rows().at(1)).highlighted, isTrue);
      expect(change.built.whereType<CodeCompletionRow>().map((row) => row.item.label), <String>[
        'Stata0',
        'Stata1',
      ]);
      expectEditorUntouched(tester, change);
    });

    testCode('that closes it leaves the editor alone', (tester) async {
      final document = await pump(tester);
      await type(tester, document, 'St');

      final change = await work(() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
      });

      expect(rows(), findsNothing);
      expectEditorUntouched(tester, change);
    });

    testCode('builds the rows in view and one past them', (tester) async {
      final document = await pump(tester);
      await type(tester, document, 'St');

      expect(
        find.byType(CodeCompletionRow, skipOffstage: false).evaluate().length,
        CodeCompletionList.visibleRows + 2,
      );
    });
  });

  testCode('a click takes the row that is there now', (tester) async {
    final document = await pump(tester);
    await type(tester, document, 'S');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await type(tester, document, 'tatel');

    await tester.tap(rows().first);
    await settle(tester);

    expect(document.editing.text, 'StatelessWidget\n');
  });

  testCode('accessibility gets a node per row, with its text and a tap', (tester) async {
    final semantics = tester.ensureSemantics();
    final document = await pump(tester);
    await type(tester, document, 'S');

    expect(
      tester.getSemantics(rows().at(1)),
      matchesSemantics(
        label: 'StatefulWidget\ndetail of StatefulWidget',
        textDirection: TextDirection.ltr,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    tester.semantics.tap(find.semantics.byLabel('StatefulWidget\ndetail of StatefulWidget'));
    await settle(tester);
    expect(document.editing.text, 'StatefulWidget\n');
    semantics.dispose();
  });

  testCode('Enter inserts the highlighted row and closes the list', (tester) async {
    final document = await pump(tester);
    await type(tester, document, 'Stat');

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);

    expect(document.editing.text, 'StatefulWidget\n');
    expect(rows(), findsNothing);
  });

  testCode('Tab inserts too, ↓ moves the highlight first', (tester) async {
    final document = await pump(tester);
    await type(tester, document, 'Stat');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await settle(tester);

    expect(document.editing.text, 'StatelessWidget\n');
  });

  testCode('↑ wraps to the last row; Esc closes without inserting', (tester) async {
    final document = await pump(tester);
    await type(tester, document, 'S');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(tester.widget<CodeCompletionRow>(rows().last).highlighted, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);

    expect(rows(), findsNothing);
    expect(document.editing.text, 'S\n');
  });

  testCode('stful inserts the widget with the caret on its name; typing renames State', (
    tester,
  ) async {
    analysis.onComplete = (path, text, position) => <DartCompletion>[
      const DartCompletion(
        label: 'stful',
        kind: DartCompletionKind.snippet,
        isSnippet: true,
        insertText: 'class \${1:MyWidget} extends StatefulWidget {}\n\nclass _\${1:MyWidget}State extends State<\${1:MyWidget}> {}',
      ),
    ];
    final document = await pump(tester);
    await type(tester, document, 'stful');

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(document.editing.selectedText, 'MyWidget');

    await type(tester, document, 'Counter');

    expect(document.editing.text, contains('class Counter extends StatefulWidget {}'));
    expect(document.editing.text, contains('class _CounterState extends State<Counter> {}'));
  });

  testCode('a caret move after Tab updated a transform asks for nothing', (tester) async {
    analysis.onComplete = (path, text, position) => <DartCompletion>[
      const DartCompletion(
        label: 'pair',
        kind: DartCompletionKind.snippet,
        isSnippet: true,
        insertText: r'${1:foo} ${1/(.*)/${1:/upcase}/} ${2:name}',
      ),
    ];
    final document = await pump(tester);
    await type(tester, document, 'pair');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    await type(tester, document, 'bar');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await settle(tester);
    expect(document.editing.text, 'bar BAR name\n');
    int asked() => analysis.calls.where((call) => call.$1 == 'complete').length;
    final before = asked();

    document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 10);
    await settle(tester);

    expect(asked(), before);
  });

  testCode('a stale answer is dropped', (tester) async {
    final first = Completer<List<DartCompletion>>();
    var calls = 0;
    analysis.onComplete = (path, text, position) {
      calls++;
      return calls == 1 ? first.future : <DartCompletion>[item('Stack')];
    };
    final document = await pump(tester);
    await type(tester, document, 'S');
    await type(tester, document, 't');

    first.complete(answer);
    await settle(tester);

    expect(labels(tester), <String>['Stack']);
  });

  testCode('an empty answer opens nothing', (tester) async {
    analysis.onComplete = (path, text, position) => const <DartCompletion>[];
    final document = await pump(tester);

    await type(tester, document, 'S');

    expect(find.byType(CodeCompletionList), findsNothing);
  });

  testCode('a non-Dart file never asks', (tester) async {
    final document = await pump(tester, path: readme);

    await type(tester, document, 'S');

    expect(analysis.calls.where((call) => call.$1 == 'complete'), isEmpty);
    expect(find.byType(CodeCompletionList), findsNothing);
  });

  testCode('pubspec.yaml: Tab takes a package, and Enter its version', (tester) async {
    analysis.onComplete = (path, text, position) => <DartCompletion>[
      if (text.contains('drift: '))
        const DartCompletion(
          label: '^2.36.0',
          kind: DartCompletionKind.variable,
          insertText: '^2.36.0',
          detail: 'latest',
        )
      else
        const DartCompletion(
          label: 'drift: ',
          kind: DartCompletionKind.module,
          filterText: 'drift:',
          insertText: 'drift: ',
        ),
    ];
    final document = await pump(tester, path: pubspec);
    expect(snippets.loads, 0);
    document.editing.selection = const CodeLineSelection.collapsed(index: 2, offset: 0);

    await type(tester, document, '  dr');
    expect(labels(tester), <String>['drift: ']);
    expect(find.byIcon(Icons.inventory_2_outlined), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await settle(tester);
    expect(labels(tester), <String>['^2.36.0']);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);

    expect(document.editing.text, '\ndependencies:\n  drift: ^2.36.0');
    expect(rows(), findsNothing);
  });

  group('Enter after a finished line of pubspec.yaml makes a new line:', () {
    /// The packages of pub.dev, the most popular first.
    const packages = <String>['build_runner', 'flutter_map_marker_popup', 'path', 'git', 'drift'];

    /// Answers as the server does (Dart 3.14.2), its mistakes included: every value inside a
    /// package gets the version of that package.
    List<DartCompletion> serve(String path, String text, LspPosition position) {
      final lines = text.split('\n').sublist(0, position.line + 1);
      final before = lines.last.substring(0, position.character);
      final word = RegExp(r'[^\s"]*$').stringMatch(before)!;
      List<DartCompletion> values(List<String> values) => <DartCompletion>[
        for (final value in values)
          if (value.startsWith(word))
            DartCompletion(label: value, kind: DartCompletionKind.variable, insertText: value),
      ];
      List<DartCompletion> keys(List<String> keys) => <DartCompletion>[
        for (final key in keys)
          if (key.contains(word))
            DartCompletion(
              label: '$key: ',
              kind: DartCompletionKind.module,
              filterText: '$key:',
              insertText: '$key: ',
            ),
      ];
      final isValue = before.contains(':');
      if (before.contains('"')) return const <DartCompletion>[];
      if (before.contains('weight:')) return values(const <String>['100', '700']);
      if (before.contains('material')) return values(const <String>['true', 'false']);
      if (before.contains('- ')) {
        return values(const <String>['.env.example', '.env', 'README.md', 'README.md.txt']);
      }
      if (lines.first == 'description: >-') return keys(const <String>['version', 'flutter']);
      if (isValue) return values(const <String>['^2.36.0']);
      return before.startsWith('    ') ? const <DartCompletion>[] : keys(packages);
    }

    for (final text in const <String>[
      'dependencies:\n  drift: ^2.36.0',
      'dependencies:\n  drift: 2.36.0',
      'dependencies:\n  drift: any',
      'dependencies:\n  drift: "^2.36.0"',
      'dependencies:\n  drift: ">=2.0.0 <3.0.0"',
      'dependencies:\n  drift: >=2.0.0 <3.0.0',
      'dependencies:\n  drift:',
      'dependencies:\n  flutter:\n    sdk: flutter',
      'dependencies:\n  flutter:\n    sdk: ',
      'dependencies:\n  drift:\n    git: ',
      'dependencies:\n  drift:\n    git: https://example.com/drift.git',
      'dependencies:\n  drift:\n    git:\n      url: https://example.com/drift.git',
      'dependencies:\n  drift:\n    git:\n      ref: ',
      'dependencies:\n  drift:\n    path: ',
      'dependencies:\n  drift:\n    path: ../drift',
      'dependencies:\n  drift:\n    version: ^2.36.0',
      'flutter:\n  uses-material-design: true',
      'flutter:\n  assets:\n    - .env',
      'flutter:\n  assets:\n    - README.md',
      'flutter:\n  fonts:\n    - family: X\n      fonts:\n        - weight: 700',
      'description: >-\n  A version',
      'description: >-\n  version',
    ]) {
      testCode(text.split('\n').skip(1).join(' '), (tester) async {
        final lines = text.split('\n');
        files.put(pubspec, '${lines.sublist(0, lines.length - 1).join('\n')}\n', notify: false);
        analysis.onComplete = serve;
        final document = await pump(tester, path: pubspec);
        document.editing.selection = CodeLineSelection.collapsed(
          index: lines.length - 1,
          offset: 0,
        );
        for (final letter in lines.last.split('')) {
          document.editing.replaceSelection(letter);
          await tester.pump(const Duration(milliseconds: 60));
          await tester.pump();
        }

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();

        expect(document.editing.text.trimRight(), text.trimRight());
        expect(document.editing.selection.extentIndex, lines.length);
        expect(rows(), findsNothing);
      });
    }

    testCode('and Backspace on that new line opens no list', (tester) async {
      files.put(pubspec, 'dependencies:\n  drift: ^2.36.0\n', notify: false);
      analysis.onComplete = serve;
      final document = await pump(tester, path: pubspec);
      document.editing.selection = const CodeLineSelection.collapsed(index: 2, offset: 0);

      document.editing.deleteBackward();
      await settle(tester);

      expect(document.editing.text, 'dependencies:\n  drift: ^2.36.0');
      expect(rows(), findsNothing);
    });
  });

  testCode('choosing an auto-import item adds the import', (tester) async {
    analysis
      ..onComplete = ((path, text, position) => <DartCompletion>[
        const DartCompletion(
          label: 'Uuid',
          kind: DartCompletionKind.classType,
          insertText: 'Uuid',
          data: <String, Object?>{'id': 1},
        ),
      ])
      ..onResolve = ((completion) => DartCompletion(
        label: completion.label,
        kind: completion.kind,
        insertText: completion.insertText,
        additionalEdits: const <LspTextEdit>[
          LspTextEdit(
            range: LspRange(
              start: LspPosition(line: 0, character: 0),
              end: LspPosition(line: 0, character: 0),
            ),
            newText: "import 'package:uuid/uuid.dart';\n\n",
          ),
        ],
      ));
    final document = await pump(tester);
    await type(tester, document, 'Uu');

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);

    expect(document.editing.text, "import 'package:uuid/uuid.dart';\n\nUuid\n");
  });

  group('an agent shortens the line of the caret', () {
    Future<CodeDocument> pumpLongLine(WidgetTester tester) async {
      files.put(main, 'final value = compute();\n', notify: false);
      final document = await pump(tester);
      document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 24);
      await tester.pump();
      return document;
    }

    testCode('with the tab in front', (tester) async {
      final document = await pumpLongLine(tester);

      files.put(main, 'x\n');
      await settle(tester);

      expect(tester.takeException(), isNull);
      expect(document.editing.text, 'x\n');
      expect(document.editing.selection.extentOffset, 1);
      await type(tester, document, ' S');
      expect(labels(tester), <String>['String', 'StatefulWidget', 'StatelessWidget']);
    });

    testCode('with another tab in front', (tester) async {
      final document = await pumpLongLine(tester);
      await tester.runAsync(() => workspace.tabs.open(readme));
      await settle(tester);

      files.put(main, 'x\n');
      await settle(tester);
      await tester.runAsync(() => workspace.tabs.open(main));
      await settle(tester);

      expect(tester.takeException(), isNull);
      expect(document.editing.text, 'x\n');
      expect(find.byType(CodeEditor), findsOneWidget);
    });
  });

  group('snippets', () {
    testCode('a row shows the name and the description, Enter inserts it', (tester) async {
      final document = await pump(tester);
      expect(snippets.loads, 1);

      await type(tester, document, 'row');
      expect(labels(tester), <String>['row']);
      expect(find.text('Row with children'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(document.editing.text, 'Row(children: [])\n');
      expect(rows(), findsNothing);
    });

    for (final line in const <String>['// row', "'stack", 'list.row']) {
      testCode('Enter after $line makes a new line', (tester) async {
        snippets.library.value = SnippetLibrary(
          builtin: const <SnippetTemplate>[
            SnippetTemplate(prefixes: <String>['row'], description: 'Row', body: 'Row()'),
            SnippetTemplate(prefixes: <String>['stack'], description: 'Stack', body: 'Stack()'),
          ],
        );
        final document = await pump(tester);
        await type(tester, document, line);
        await tester.pump(const Duration(seconds: 1));
        expect(rows(), findsNothing);

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(tester);

        expect(document.editing.text, '$line\n\n');
      });
    }

    testCode('a read-only Dart file has no list', (tester) async {
      await pump(tester, path: outside);
      expect(workspace.tabs.active!.readOnly, isTrue);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await type(tester, workspace.tabs.active!, 'row');
      await tester.pump(const Duration(seconds: 1));

      expect(rows(), findsNothing);
      expect(snippets.loads, 0);
    });

    testCode('Esc before the list is there keeps it closed', (tester) async {
      final pending = Completer<List<DartCompletion>>();
      analysis.onComplete = (path, text, position) => pending.future;
      final document = await pump(tester);
      document.editing.replaceSelection('row');
      await tester.pump(const Duration(milliseconds: 100));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(seconds: 1));
      pending.complete(answer);
      await settle(tester);

      expect(rows(), findsNothing);
    });

    testCode('at a stop with choices: ↓ Enter takes one, Tab goes on', (tester) async {
      final document = await pump(tester);
      await type(tester, document, 'align');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await settle(tester);
      expect(labels(tester), <String>['start', 'end', 'center']);
      expect(tester.widget<CodeCompletionRow>(rows().first).highlighted, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(document.editing.text, 'Main.end, name\n');
      expect(rows(), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await settle(tester);
      expect(document.editing.selectedText, 'name');
      expect(rows(), findsNothing);
    });

    testCode('a click takes an option', (tester) async {
      final document = await pump(tester);
      await type(tester, document, 'align');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);

      await tester.tap(find.text('center'));
      await settle(tester);

      expect(document.editing.text, 'Main.center, name\n');
      expect(rows(), findsNothing);
    });
  });

  group('final review', () {
    testCode('C1: with a fold above, completion asks for the real line and inserts there', (
      tester,
    ) async {
      files.put(main, 'void a() {\n  x;\n}\nfoo\n', notify: false);
      analysis.onComplete = (path, text, position) => <DartCompletion>[
        const DartCompletion(
          label: 'fooBar',
          kind: DartCompletionKind.function,
          insertText: 'fooBar',
          edit: LspTextEdit(
            range: LspRange(
              start: LspPosition(line: 3, character: 0),
              end: LspPosition(line: 3, character: 3),
            ),
            newText: 'fooBar',
          ),
        ),
      ];
      final document = await pump(tester);
      document.editing
        ..collapseChunk(0, 3)
        ..selection = const CodeLineSelection.collapsed(index: 1, offset: 3);
      await tester.pump();
      expect(document.editing.codeLines.length, lessThan(document.editing.lineCount));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await settle(tester);
      // Every request, the first one with the block still folded too.
      expect(analysis.positions, everyElement(const LspPosition(line: 3, character: 3)));

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(document.editing.text, 'void a() {\n  x;\n}\nfooBar\n');
    });

    testCode('I2: moving the caret before the request goes out asks nothing', (tester) async {
      final document = await pump(tester);
      document.editing.replaceSelection('S');
      document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 0);
      await settle(tester);

      expect(analysis.positions, isEmpty);
      expect(rows(), findsNothing);
    });

    testCode('I2: an answer that arrives after the caret moved opens nothing', (tester) async {
      final pending = Completer<List<DartCompletion>>();
      analysis.onComplete = (path, text, position) => pending.future;
      final document = await pump(tester);
      await type(tester, document, 'S');

      document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 0);
      await tester.pump();
      pending.complete(answer);
      await settle(tester);

      expect(rows(), findsNothing);
    });

    testCode('I3: an answer in flight when a row is accepted does not reopen the list', (
      tester,
    ) async {
      final later = Completer<List<DartCompletion>>();
      var calls = 0;
      analysis.onComplete = (path, text, position) => ++calls == 1 ? answer : later.future;
      final document = await pump(tester);
      await type(tester, document, 'S');
      await type(tester, document, 't');

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      later.complete(answer);
      await settle(tester);

      expect(rows(), findsNothing);
      expect(document.editing.text, 'String\n');
    });

    testCode('I4: clicking a row keeps the keyboard in the editor', (tester) async {
      final document = await pump(tester);
      await type(tester, document, 'Stat');

      await tester.tap(find.text('StatelessWidget'));
      await settle(tester);

      expect(document.editing.text, 'StatelessWidget\n');
      final focused = FocusManager.instance.primaryFocus?.context;
      expect(focused?.findAncestorWidgetOfExactType<CodeEditor>(), isNotNull);
    });
  });

  for (final locale in const <Locale>[Locale('en'), Locale('ru')]) {
    for (final dark in const <bool>[false, true]) {
      testCode('the list fits at 900×600 in ${locale.languageCode}, ${dark ? 'dark' : 'light'}', (
        tester,
      ) async {
        final document = await pump(tester, size: const Size(900, 600), locale: locale, dark: dark);

        await type(tester, document, 'S');

        expect(rows(), findsNWidgets(3));
        expect(tester.takeException(), isNull);
      });
    }
  }
}

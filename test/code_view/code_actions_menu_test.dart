import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_code_action.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_hover.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_signature.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_symbol.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/models/dart_analysis_status.dart';
import 'package:flutter_code_agent/code_view/widgets/code_actions_menu.dart';
import 'package:flutter_code_agent/code_view/widgets/code_completion_list.dart';
import 'package:flutter_code_agent/code_view/widgets/code_editor_view.dart';
import 'package:flutter_code_agent/code_view/widgets/code_hover_card.dart';
import 'package:flutter_code_agent/code_view/widgets/code_signature_card.dart';
import 'package:flutter_code_agent/code_view/widgets/code_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_code_view_state_repository.dart';
import '../support/memory_dart_analysis_repository.dart';
import '../support/test_app.dart';

/// ⌘. with real keys: every key goes to whatever has the focus, typed text to whatever has the
/// text input.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const root = '/p';
  const main = '$root/lib/main.dart';
  const other = '$root/lib/other.dart';
  const pubspec = '$root/pubspec.yaml';
  const outside = '/sdk/lib/row.dart';
  const code = "    return Text('hi');";
  final source = 'class Page {\n  build() {\n$code\n  }\n}\n${'\n' * 200}// end';

  /// The line of [code].
  const line = 2;

  late MemoryCodeFilesRepository files;
  late MemoryDartAnalysisRepository analysis;
  late CodeWorkspace workspace;

  /// What the server offers.
  late FutureOr<List<DartCodeAction>?> Function() offered;

  /// The ranges the server was asked about.
  late List<LspRange> asked;

  /// Whether another page covers the code, as Settings does.
  late ValueNotifier<bool> covered;

  /// The composer beside the code.
  late FocusNode chat;

  /// An action that writes [text] over [start] to [end] of [line].
  DartCodeAction edit(
    String title,
    String text, {
    DartActionGroup group = DartActionGroup.change,
    bool isIgnore = false,
    bool isSnippet = false,
    int line = line,
    int start = 11,
    int end = 21,
  }) => DartCodeAction(
    title: title,
    group: group,
    isIgnore: isIgnore,
    edit: DartWorkspaceEdit.fromJson(<String, Object?>{
      'changes': <String, Object?>{
        'file://$main': <Object?>[
          <String, Object?>{
            'range': <String, Object?>{
              'start': <String, Object?>{'line': line, 'character': start},
              'end': <String, Object?>{'line': line, 'character': end},
            },
            'newText': text,
            if (isSnippet) 'insertTextFormat': 2,
          },
        ],
      },
    }),
  );

  DartCodeAction refactoring(String title, String kind) => DartCodeAction(
    title: title,
    group: DartActionGroup.change,
    command: DartActionCommand('refactor.perform', <Object?>[kind, main, 1, 0, 0, null]),
  );

  final import = edit(
    "Import library 'text.dart'",
    "import 'text.dart';\n",
    group: DartActionGroup.fix,
    line: 0,
    start: 0,
    end: 0,
  );
  final ignore = edit(
    "Ignore 'x' for this line",
    '// ignore: x\n',
    group: DartActionGroup.fix,
    isIgnore: true,
    start: 0,
    end: 0,
  );
  final center = edit('Wrap with Center', "Center(child: Text('hi'))");
  // As the server does it: the text around the code, not over it.
  final padding = DartCodeAction(
    title: 'Wrap with Padding',
    group: DartActionGroup.change,
    edit: DartWorkspaceEdit.fromJson(<String, Object?>{
      'changes': <String, Object?>{
        'file://$main': <Object?>[
          for (final (at, text) in const <(int, String)>[(11, 'Padding(child: '), (21, ')')])
            <String, Object?>{
              'range': <String, Object?>{
                'start': <String, Object?>{'line': line, 'character': at},
                'end': <String, Object?>{'line': line, 'character': at},
              },
              'newText': text,
            },
        ],
      },
    }),
  );
  final widget = edit(
    'Wrap with widget...',
    r"${1:widget}(child: ${2:Text('hi')})",
    isSnippet: true,
  );
  final extractWidget = refactoring('Extract Widget', 'EXTRACT_WIDGET');
  const organize = DartCodeAction(
    title: 'Organize Imports',
    group: DartActionGroup.file,
    command: DartActionCommand('dart.edit.organizeImports', <Object?>[main]),
  );
  final all = <DartCodeAction>[center, organize, ignore, padding, import, widget, extractWidget];

  /// Twelve rows, one group.
  final many = <DartCodeAction>[
    for (var i = 1; i <= 11; i++) edit('Wrap with Box$i', "Box$i(child: Text('hi'))"),
    padding,
  ];

  setUp(() {
    files = MemoryCodeFilesRepository(
      files: <String, String>{
        main: source,
        other: 'void other() {}\n',
        pubspec: 'name: p\n',
        outside: 'class Row {}\n',
      },
    );
    offered = () => all;
    asked = <LspRange>[];
    analysis = MemoryDartAnalysisRepository()
      ..onCodeActions = (path, text, range, fixesOnly) {
        asked.add(range);
        return offered();
      };
    covered = ValueNotifier<bool>(false);
    addTearDown(covered.dispose);
    chat = FocusNode();
    addTearDown(chat.dispose);
  });

  /// Lets answers and reads arrive; takes 60 ms of the test's clock.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  /// Opens [path] with the focus in the code and the caret on [index].
  Future<CodeDocument> pump(
    WidgetTester tester, {
    String path = main,
    int index = line,
    int offset = 13,
    Size size = const Size(1280, 800),
    Locale locale = const Locale('en'),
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
    );
    await tester.pumpWidget(
      testApp(
        ValueListenableBuilder<bool>(
          valueListenable: covered,
          builder: (context, covered, child) => Stack(
            children: <Widget>[
              // As the workspace hides the chat and the code.
              Offstage(
                offstage: covered,
                child: TickerMode(
                  enabled: !covered,
                  child: ExcludeFocus(excluding: covered, child: child!),
                ),
              ),
              if (covered) const Center(child: Text('Settings')),
            ],
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              children: <Widget>[
                if (constraints.maxWidth > 600)
                  SizedBox(
                    width: 200,
                    child: Column(
                      children: <Widget>[
                        TextField(key: const ValueKey<String>('chat'), focusNode: chat),
                        const Text('blank'),
                      ],
                    ),
                  ),
                Expanded(
                  child: CodeView(
                    workspace: workspace,
                    onOpenExternally: (_) {},
                    showExplorer: constraints.maxWidth > 600,
                  ),
                ),
              ],
            ),
          ),
        ),
        locale: locale,
      ),
    );
    if (path != other) await tester.runAsync(() => workspace.tabs.open(other));
    final document = (await tester.runAsync(() => workspace.tabs.open(path)))!;
    await settle(tester);
    await tester.tap(find.byType(CodeEditor));
    // The editor asks for the focus once more right after a press.
    await tester.pump(const Duration(milliseconds: 1));
    document.editing.selection = CodeLineSelection.collapsed(index: index, offset: offset);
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

  /// Presses [key] with the modifiers; whether anything in the app took it.
  Future<bool> press(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    bool meta = false,
    bool shift = false,
    bool alt = false,
    bool control = false,
  }) async {
    final held = <LogicalKeyboardKey>[
      if (meta) LogicalKeyboardKey.metaLeft,
      if (shift) LogicalKeyboardKey.shiftLeft,
      if (alt) LogicalKeyboardKey.altLeft,
      if (control) LogicalKeyboardKey.controlLeft,
    ];
    for (final modifier in held) {
      await tester.sendKeyDownEvent(modifier);
    }
    final taken = await tester.sendKeyDownEvent(key);
    await tester.sendKeyUpEvent(key);
    for (final modifier in held.reversed) {
      await tester.sendKeyUpEvent(modifier);
    }
    await tester.pump();
    return taken;
  }

  /// ⌘.
  Future<bool> pressActions(WidgetTester tester) async {
    final taken = await press(tester, LogicalKeyboardKey.period, meta: true);
    await settle(tester);
    return taken;
  }

  /// ⌘. where there is something to choose.
  Future<void> openMenu(WidgetTester tester) async {
    await pressActions(tester);
    expect(find.byType(CodeActionsMenu), findsOneWidget);
  }

  /// Types [text] as the keyboard does: it goes to the field or the code that has the text input.
  Future<void> type(WidgetTester tester, String text) async {
    final input = tester.testTextInput;
    expect(input.hasAnyClients, isTrue, reason: 'nothing takes the text');
    final state = input.editingState!;
    final before = state['text'] as String;
    final base = state['selectionBase'] as int;
    final extent = state['selectionExtent'] as int;
    final (start, end) = base < extent ? (base, extent) : (extent, base);
    final caret = start + text.length;
    final value = TextEditingValue(
      text: before.replaceRange(start, end, text),
      selection: TextSelection.collapsed(offset: caret),
    );
    if (input.setClientArgs!['enableDeltaModel'] as bool) {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.textInput.name,
        SystemChannels.textInput.codec.encodeMethodCall(
          MethodCall('TextInputClient.updateEditingStateWithDeltas', <Object?>[
            -1,
            <String, Object?>{
              'deltas': <Object?>[
                <String, Object?>{
                  'oldText': before,
                  'deltaText': text,
                  'deltaStart': start,
                  'deltaEnd': end,
                  'selectionBase': caret,
                  'selectionExtent': caret,
                  'selectionAffinity': 'TextAffinity.downstream',
                  'selectionIsDirectional': false,
                  'composingBase': -1,
                  'composingExtent': -1,
                },
              ],
            },
          ]),
        ),
        (_) {},
      );
    } else {
      input.updateEditingValue(value);
    }
    // The client does not tell what it was told.
    if (identical(input.editingState, state)) input.editingState = value.toJSON();
    await settle(tester);
  }

  final menu = find.byType(CodeActionsMenu);
  final field = find.descendant(of: menu, matching: find.byType(TextField));

  /// The titles and headings the menu shows, from the top.
  List<String> shown(WidgetTester tester) => <String>[
    for (final text in tester.widgetList<Text>(
      find.descendant(
        of: find.descendant(of: menu, matching: find.byType(ListView)),
        matching: find.byType(Text),
      ),
    ))
      text.data!,
  ];

  /// The title of the highlighted row.
  String highlighted(WidgetTester tester) => tester
      .widget<Text>(
        find.descendant(
          of: find.descendant(
            of: menu,
            matching: find.byWidgetPredicate(
              (widget) => widget is ColoredBox && widget.color == AppColors.light.accentSoft,
            ),
          ),
          matching: find.byType(Text),
        ),
      )
      .data!;

  String codeOf(CodeDocument document, [int index = line]) =>
      document.editing.codeLines[index].text;

  bool codeHasFocus(CodeDocument document) => workspace.viewOf(document).focus.hasPrimaryFocus;

  /// Nothing changed, the menu is gone and typing goes into the code.
  Future<void> expectBackInCode(WidgetTester tester, CodeDocument document) async {
    expect(menu, findsNothing);
    expect(document.editing.text, source);
    expect(codeHasFocus(document), isTrue);
    await type(tester, 'x');
    expect(document.editing.text, source.replaceFirst('Te', 'Tex'));
  }

  /// Height of a line and width of a character of the code.
  final character = (TextPainter(
    text: const TextSpan(
      text: 'M',
      style: TextStyle(
        fontFamily: AppText.monoFamily,
        fontSize: CodeEditorView.fontSize,
        height: CodeEditorView.lineHeight,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout()).size;

  /// Where [offset] of line [index] is with nothing scrolled, the top of the line.
  Offset placeOf(WidgetTester tester, int index, [int offset = 13]) => Offset(
    tester.getTopRight(find.byType(DefaultCodeChunkIndicator)).dx +
        CodeEditorView.padding +
        offset * character.width,
    tester.getTopLeft(find.byType(CodeEditor)).dy +
        CodeEditorView.padding +
        index * character.height,
  );

  group('⌘. opens', () {
    testCode('the groups with their headings at the caret, the field has the focus', (
      tester,
    ) async {
      final document = await pump(tester);
      expect(await pressActions(tester), isTrue);

      expect(asked.single.start, const LspPosition(line: line, character: 13));
      expect(shown(tester), <String>[
        'Fixes',
        "Import library 'text.dart'",
        "Ignore 'x' for this line",
        'Change the code',
        'Wrap with Center',
        'Wrap with Padding',
        'Wrap with widget...',
        'Extract Widget',
        'Whole file',
        'Organize Imports',
      ]);
      expect(highlighted(tester), "Import library 'text.dart'");
      expect(find.text('Filter'), findsOneWidget);
      expect(tester.widget<TextField>(field).focusNode!.hasPrimaryFocus, isTrue);
      expect(codeHasFocus(document), isFalse);
      final caret = placeOf(tester, line);
      expect(tester.getTopLeft(menu).dx, moreOrLessEquals(caret.dx, epsilon: 1));
      expect(tester.getTopLeft(menu).dy, moreOrLessEquals(caret.dy + character.height, epsilon: 1));
      expect(tester.getSize(menu).width, 360);
      expect(document.editing.text, source);
    });

    testCode('no heading for a group without rows, in Russian too', (tester) async {
      offered = () => <DartCodeAction>[center, organize];
      await pump(tester, locale: const Locale('ru'));
      await openMenu(tester);

      expect(shown(tester), <String>[
        'Изменить код',
        'Wrap with Center',
        'Весь файл',
        'Organize Imports',
      ]);
      expect(find.text('Фильтр'), findsOneWidget);
    });

    testCode('"Searching…" after 300 ms, and what was typed meanwhile filters the answer', (
      tester,
    ) async {
      final answer = Completer<List<DartCodeAction>>();
      offered = () => answer.future;
      await pump(tester);
      await press(tester, LogicalKeyboardKey.period, meta: true);
      await tester.pump(const Duration(milliseconds: 290));
      expect(menu, findsNothing);
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.descendant(of: menu, matching: find.text('Searching…')), findsOneWidget);
      await tester.pump();
      await type(tester, 'pad');
      expect(find.text('No matches'), findsNothing);

      answer.complete(all);
      await settle(tester);
      expect(find.text('Searching…'), findsNothing);
      expect(shown(tester), <String>['Change the code', 'Wrap with Padding']);
    });

    testCode('in place of the completion list, the hints and the hover card', (tester) async {
      analysis
        ..onComplete = ((path, text, position) => <DartCompletion>[
          const DartCompletion(
            label: 'Text',
            kind: DartCompletionKind.classType,
            insertText: 'Text',
          ),
        ])
        ..onSignature = ((path, text, position) => const DartSignature(label: 'Text(String data)'))
        ..onHover = (path, text, position) => const DartHover(markdown: 'A text');
      await pump(tester, offset: 15);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: placeOf(tester, line) + const Offset(0, 5));
      await mouse.moveTo(placeOf(tester, line) + const Offset(3, 6));
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(find.byType(CodeHoverCard), findsOneWidget);
      await press(tester, LogicalKeyboardKey.space, control: true);
      await settle(tester);
      expect(find.byType(CodeCompletionList), findsOneWidget);

      await openMenu(tester);
      expect(menu, findsOneWidget);
      expect(find.byType(CodeHoverCard), findsNothing);
      expect(find.byType(CodeCompletionList), findsNothing);

      // A pointer that rests on a name opens no card beside the menu.
      await mouse.moveTo(placeOf(tester, line) + const Offset(5, 7));
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(menu, findsOneWidget);
      expect(find.byType(CodeHoverCard), findsNothing);

      await press(tester, LogicalKeyboardKey.escape);
      await press(tester, LogicalKeyboardKey.space, meta: true, shift: true);
      await settle(tester);
      expect(find.byType(CodeSignatureCard), findsOneWidget);
      await openMenu(tester);
      expect(menu, findsOneWidget);
      expect(find.byType(CodeSignatureCard), findsNothing);
    });

    testCode('from the find field too, and gives the focus to the code', (tester) async {
      final document = await pump(tester);
      await press(tester, LogicalKeyboardKey.keyF, meta: true);
      await tester.pump();
      expect(codeHasFocus(document), isFalse);
      document.editing.selection = const CodeLineSelection.collapsed(index: line, offset: 13);
      await tester.pump();
      await openMenu(tester);
      await press(tester, LogicalKeyboardKey.escape);
      expect(codeHasFocus(document), isTrue);
    });

    testCode('at a caret that is out of view: the editor scrolls there first', (tester) async {
      await pump(tester);
      final scroll = workspace.viewOf(workspace.tabs.active!).scroll.verticalScroller..jumpTo(2000);
      await tester.pump();
      await openMenu(tester);

      expect(scroll.offset, lessThan(100));
      final caret = placeOf(tester, line).translate(0, -scroll.offset);
      expect(tester.getTopLeft(menu).dy, moreOrLessEquals(caret.dy + character.height, epsilon: 1));
    });

    testCode('at a caret far below, after scrolling down to it', (tester) async {
      await pump(tester, index: 180, offset: 0);
      final scroll = workspace.viewOf(workspace.tabs.active!).scroll.verticalScroller..jumpTo(0);
      await tester.pump();
      await openMenu(tester);

      expect(scroll.offset, greaterThan(1000));
      final caret = placeOf(tester, 180).translate(0, -scroll.offset);
      final top = tester.getTopLeft(menu).dy;
      final bottom = tester.getBottomLeft(menu).dy;
      expect(
        (top - caret.dy - character.height).abs() < 1 || (bottom - caret.dy).abs() < 1,
        isTrue,
        reason: 'the menu ($top to $bottom) touches the line at ${caret.dy}',
      );
    });

    testCode('inside a window smaller than it', (tester) async {
      offered = () => many;
      await pump(tester, size: const Size(340, 260), offset: 20);
      await openMenu(tester);

      final rect = tester.getRect(menu);
      expect(rect.expandToInclude(Offset.zero & const Size(340, 260)).size, const Size(340, 260));
      expect(tester.takeException(), isNull);
      // The last row can still be reached.
      await press(tester, LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(highlighted(tester), 'Wrap with Padding');
      expect(find.text('Wrap with Padding').hitTestable(), findsOneWidget);
    });
  });

  group('the rows', () {
    testCode('typing filters them, Enter applies one and ⌘Z takes it back at once', (tester) async {
      final document = await pump(tester);
      await openMenu(tester);
      await type(tester, 'pad');
      expect(shown(tester), <String>['Change the code', 'Wrap with Padding']);
      expect(document.editing.text, source);

      await press(tester, LogicalKeyboardKey.enter);
      await settle(tester);
      expect(menu, findsNothing);
      expect(codeOf(document), "    return Padding(child: Text('hi'));");
      expect(codeHasFocus(document), isTrue);
      // The caret stays on the same code.
      await type(tester, 'x');
      expect(codeOf(document), "    return Padding(child: Text('hi'));".replaceFirst('Te', 'Tex'));
      await press(tester, LogicalKeyboardKey.keyZ, meta: true);
      await press(tester, LogicalKeyboardKey.keyZ, meta: true);
      expect(document.editing.text, source);
    });

    testCode('none fits: "No matches", and Enter does nothing', (tester) async {
      final document = await pump(tester);
      await openMenu(tester);
      await type(tester, 'zzz');
      expect(find.text('No matches'), findsOneWidget);

      await press(tester, LogicalKeyboardKey.enter);
      await settle(tester);
      expect(menu, findsOneWidget);
      expect(document.editing.text, source);
    });

    testCode('the keys belong to the input method while it composes a word', (tester) async {
      final document = await pump(tester);
      await openMenu(tester);
      const composing = TextEditingValue(
        text: 'w',
        selection: TextSelection.collapsed(offset: 1),
        composing: TextRange(start: 0, end: 1),
      );
      tester.testTextInput.updateEditingValue(composing);
      await tester.pump();
      for (final key in const <LogicalKeyboardKey>[
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.escape,
      ]) {
        expect(await press(tester, key), isFalse);
      }
      expect(menu, findsOneWidget);
      expect(highlighted(tester), 'Wrap with Center');
      expect(document.editing.text, source);
    });

    testCode('↑↓ skip the headings and go round', (tester) async {
      await pump(tester);
      await openMenu(tester);
      final seen = <String>[];
      for (var i = 0; i < 7; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
        seen.add(highlighted(tester));
      }
      expect(seen, <String>[
        "Ignore 'x' for this line",
        'Wrap with Center',
        'Wrap with Padding',
        'Wrap with widget...',
        'Extract Widget',
        'Organize Imports',
        "Import library 'text.dart'",
      ]);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(highlighted(tester), 'Organize Imports');
    });

    testCode('ten lines show, and the highlighted one stays in view', (tester) async {
      offered = () => many;
      final document = await pump(tester);
      await openMenu(tester);
      final list = find.descendant(of: menu, matching: find.byType(ListView));
      expect(tester.getSize(list).height, 10 * 24 + 8);

      for (var i = 0; i < 11; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      await tester.pump();
      expect(find.text('Wrap with Padding').hitTestable(), findsOneWidget);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await tester.pump();
      // Back at the first row, with its heading.
      expect(find.text('Change the code').hitTestable(), findsOneWidget);
      expect(document.editing.text, source);
    });

    testCode('a click on one applies it', (tester) async {
      final document = await pump(tester);
      await openMenu(tester);
      await tester.tap(find.text('Wrap with Center'), kind: PointerDeviceKind.mouse);
      await settle(tester);

      expect(menu, findsNothing);
      expect(codeOf(document), "    return Center(child: Text('hi'));");
      expect(codeHasFocus(document), isTrue);
    });

    testCode('can be found and tapped by accessibility', (tester) async {
      final semantics = tester.ensureSemantics();
      final document = await pump(tester);
      await openMenu(tester);
      tester.semantics.tap(find.semantics.byLabel('Wrap with Center'));
      await settle(tester);
      expect(codeOf(document), "    return Center(child: Text('hi'));");
      semantics.dispose();
    });

    testCode('a long title is one line', (tester) async {
      offered = () => <DartCodeAction>[edit('Wrap with ${'Long' * 50}', 'x')];
      await pump(tester);
      await openMenu(tester);

      final title = find.textContaining('LongLong');
      expect(tester.getSize(title).height, lessThan(24));
      expect(tester.getRect(title).right, lessThan(tester.getRect(menu).right));
      expect(tester.takeException(), isNull);
    });

    testCode('the field stays where it is while typing narrows a menu above the line', (
      tester,
    ) async {
      offered = () => many;
      // No room below for ten rows, but for one.
      await pump(tester, index: 34, offset: 0);
      await openMenu(tester);
      final top = tester.getTopLeft(field);
      expect(top.dy, lessThan(placeOf(tester, 34).dy));

      await type(tester, 'pad');
      expect(shown(tester), hasLength(2));
      expect(tester.getTopLeft(field), top);
    });
  });

  group('nothing changes and typing goes into the code after', () {
    testCode('Esc', (tester) async {
      final document = await pump(tester);
      await openMenu(tester);
      await type(tester, 'pad');
      expect(await press(tester, LogicalKeyboardKey.escape), isTrue);
      await settle(tester);
      await expectBackInCode(tester, document);
    });

    testCode('Esc while it searches', (tester) async {
      final answer = Completer<List<DartCodeAction>>();
      offered = () => answer.future;
      final document = await pump(tester);
      await press(tester, LogicalKeyboardKey.period, meta: true);
      await tester.pump(const Duration(milliseconds: 310));
      await tester.pump();
      await press(tester, LogicalKeyboardKey.escape);
      answer.complete(all);
      await settle(tester);
      await expectBackInCode(tester, document);
    });

    testCode('Esc before the menu is there', (tester) async {
      final answer = Completer<List<DartCodeAction>>();
      offered = () => answer.future;
      final document = await pump(tester);
      await press(tester, LogicalKeyboardKey.period, meta: true);
      await tester.pump(const Duration(milliseconds: 100));
      await press(tester, LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 100));
      answer.complete(all);
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 300));
      await expectBackInCode(tester, document);
    });

    testCode('a wheel that takes the line out of view before the menu is there', (tester) async {
      final answer = Completer<List<DartCodeAction>>();
      offered = () => answer.future;
      final document = await pump(tester);
      final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(placeOf(tester, 30));
      await press(tester, LogicalKeyboardKey.period, meta: true);
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 400)));
      await tester.pump(const Duration(milliseconds: 310));
      await tester.pump();
      expect(menu, findsNothing);
      answer.complete(all);
      await settle(tester);
      expect(workspace.viewOf(document).scroll.verticalScroller.offset, 400);
      await expectBackInCode(tester, document);
    });

    testCode('a tap outside the editor', (tester) async {
      final document = await pump(tester);
      await openMenu(tester);
      await tester.tap(find.text('blank'), kind: PointerDeviceKind.mouse);
      await settle(tester);
      await expectBackInCode(tester, document);
    });

    testCode('a tap outside, once the window has another size', (tester) async {
      final document = await pump(tester);
      await openMenu(tester);
      // Laying out again changes the order in which the editor, the menu and its field hear of it.
      for (final size in const <Size>[Size(1200, 700), Size(1100, 760)]) {
        tester.view.physicalSize = size;
        await tester.pump();
      }
      expect(menu, findsOneWidget);
      await tester.tap(find.text('blank'), kind: PointerDeviceKind.mouse);
      await settle(tester);
      await expectBackInCode(tester, document);
    });

    testCode('a tap in the code, at the caret', (tester) async {
      final document = await pump(tester);
      await openMenu(tester);
      final caret = placeOf(tester, line).translate(1, 4);
      await tester.tapAt(caret, kind: PointerDeviceKind.mouse);
      await settle(tester);
      await expectBackInCode(tester, document);
    });

    testCode('the wheel over the code', (tester) async {
      final document = await pump(tester);
      await openMenu(tester);
      final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(placeOf(tester, 30));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 40)));
      await settle(tester);
      await expectBackInCode(tester, document);
    });

    testCode('two fingers on the trackpad over the code', (tester) async {
      final document = await pump(tester);
      await openMenu(tester);
      final fingers = await tester.createGesture(kind: PointerDeviceKind.trackpad);
      await fingers.panZoomStart(placeOf(tester, 30));
      await fingers.panZoomUpdate(placeOf(tester, 30), pan: const Offset(0, -30));
      await fingers.panZoomUpdate(placeOf(tester, 30), pan: const Offset(0, -60));
      await tester.pump();
      await fingers.panZoomEnd();
      await settle(tester);
      await expectBackInCode(tester, document);
    });
  });

  testCode('a wheel that leaves the line in view before the menu is there: it opens at the line', (
    tester,
  ) async {
    final answer = Completer<List<DartCodeAction>>();
    offered = () => answer.future;
    await pump(tester, index: 10, offset: 0);
    final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(placeOf(tester, 30));
    await press(tester, LogicalKeyboardKey.period, meta: true);
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 40)));
    await tester.pump(const Duration(milliseconds: 100));
    answer.complete(all);
    await settle(tester);

    final line = placeOf(tester, 10).translate(0, -40);
    expect(tester.getTopLeft(menu).dy, moreOrLessEquals(line.dy + character.height, epsilon: 1));
  });

  testCode('the wheel over its own rows scrolls them', (tester) async {
    offered = () => many;
    final document = await pump(tester);
    await openMenu(tester);
    final list = find.descendant(of: menu, matching: find.byType(ListView));
    final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(tester.getCenter(list));
    // The second one at the end of the list.
    for (var i = 0; i < 2; i++) {
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 300)));
      await settle(tester);
    }

    expect(menu, findsOneWidget);
    expect(find.text('Wrap with Padding').hitTestable(), findsOneWidget);
    expect(workspace.viewOf(document).scroll.verticalScroller.offset, 0);
  });

  testCode("the field's own menu leaves it open", (tester) async {
    await pump(tester);
    await openMenu(tester);
    await type(tester, 'pad');
    await tester.tapAt(
      tester.getTopLeft(find.text('pad')).translate(4, 6),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await settle(tester);
    await tester.tap(find.text('Cut'), kind: PointerDeviceKind.mouse);
    await settle(tester);

    expect(menu, findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(highlighted(tester), "Import library 'text.dart'");
  });

  testCode('the end of a scroll that began before leaves it open', (tester) async {
    await pump(tester, index: 20, offset: 0);
    final fingers = await tester.createGesture(kind: PointerDeviceKind.trackpad);
    await fingers.panZoomStart(placeOf(tester, 30));
    for (var i = 1; i <= 5; i++) {
      await fingers.panZoomUpdate(
        placeOf(tester, 30),
        pan: Offset(0, -12.0 * i),
        timeStamp: Duration(milliseconds: 10 * i),
      );
    }
    await fingers.panZoomEnd(timeStamp: const Duration(milliseconds: 55));
    await tester.pump();
    final scroll = workspace.viewOf(workspace.tabs.active!).scroll.verticalScroller;
    expect(scroll.position.isScrollingNotifier.value, isTrue);

    await openMenu(tester);
    await tester.pump(const Duration(seconds: 3));
    expect(scroll.position.isScrollingNotifier.value, isFalse);
    expect(menu, findsOneWidget);
  });

  group('the focus', () {
    testCode('that goes to the chat closes it and stays there', (tester) async {
      final document = await pump(tester);
      await openMenu(tester);
      await tester.tap(find.byKey(const ValueKey<String>('chat')), kind: PointerDeviceKind.mouse);
      await settle(tester);

      expect(menu, findsNothing);
      expect(chat.hasPrimaryFocus, isTrue);
      expect(document.editing.text, source);
    });

    testCode('in the chat before the menu opens: it does not', (tester) async {
      final answer = Completer<List<DartCodeAction>>();
      offered = () => answer.future;
      await pump(tester);
      await press(tester, LogicalKeyboardKey.period, meta: true);
      chat.requestFocus();
      await tester.pump(const Duration(milliseconds: 310));
      await tester.pump();
      expect(menu, findsNothing);
      answer.complete(all);
      await settle(tester);

      expect(menu, findsNothing);
      expect(chat.hasPrimaryFocus, isTrue);
    });

    testCode('put into the code by the app closes it', (tester) async {
      final document = await pump(tester);
      await openMenu(tester);
      workspace.focusEditor();
      await settle(tester);
      await expectBackInCode(tester, document);
    });

    testCode('that the window loses leaves it open', (tester) async {
      addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      await pump(tester);
      await openMenu(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await settle(tester);
      expect(menu, findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      await type(tester, 'pad');
      expect(shown(tester), <String>['Change the code', 'Wrap with Padding']);
    });

    testCode('is in the code again when an agent writes while the window has none', (tester) async {
      addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      final document = await pump(tester);
      await openMenu(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await settle(tester);

      files.put(main, '// new\n$source', notify: false);
      await tester.runAsync(document.reloadFromDisk);
      await settle(tester);
      expect(menu, findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(codeHasFocus(document), isTrue);
    });
  });

  group('while the menu is open', () {
    testCode('the keys of the code do nothing', (tester) async {
      var others = 0;
      analysis
        ..onDefinition = ((path, text, position) {
          others++;
          return <LspLocation>[];
        })
        ..onReferences = ((path, text, position) {
          others++;
          return <LspLocation>[];
        })
        ..onFormat = ((path, text) {
          others++;
          return null;
        })
        ..onComplete = ((path, text, position) {
          others++;
          return <DartCompletion>[];
        })
        ..onSignature = (path, text, position) {
          others++;
          return null;
        };
      final document = await pump(tester);
      await openMenu(tester);
      await type(tester, 'wrap');
      await press(tester, LogicalKeyboardKey.arrowDown);

      expect(await pressActions(tester), isTrue);
      await press(tester, LogicalKeyboardKey.space, control: true);
      await press(tester, LogicalKeyboardKey.space, meta: true, shift: true);
      await press(tester, LogicalKeyboardKey.f12);
      await press(tester, LogicalKeyboardKey.f12, shift: true);
      await press(tester, LogicalKeyboardKey.keyF, shift: true, alt: true);
      expect(await press(tester, LogicalKeyboardKey.tab), isTrue);
      await press(tester, LogicalKeyboardKey.tab, shift: true);
      await settle(tester);

      expect(asked, hasLength(1));
      expect(others, 0);
      expect(menu, findsOneWidget);
      expect(highlighted(tester), 'Wrap with Padding');
      expect(tester.widget<TextField>(field).focusNode!.hasPrimaryFocus, isTrue);
      expect(document.editing.text, source);
    });

    testCode('⌘S saves and ⌘W closes the tab', (tester) async {
      final document = await pump(tester);
      await type(tester, 'x');
      expect(document.dirty, isTrue);
      await openMenu(tester);
      expect(menu, findsOneWidget);
      await press(tester, LogicalKeyboardKey.keyS, meta: true);
      await settle(tester);
      expect(document.dirty, isFalse);

      await press(tester, LogicalKeyboardKey.keyW, meta: true);
      await settle(tester);
      expect(menu, findsNothing);
      expect(workspace.tabs.active!.path, other);
      expect(codeHasFocus(workspace.tabs.active!), isTrue);
    });

    testCode('what macOS makes of ⌘. does not close it', (tester) async {
      await pump(tester);
      await openMenu(tester);
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.textInput.name,
        SystemChannels.textInput.codec.encodeMethodCall(
          const MethodCall('TextInputClient.performSelectors', <Object?>[
            -1,
            <String>['cancelOperation:'],
          ]),
        ),
        (_) {},
      );
      await settle(tester);
      expect(menu, findsOneWidget);
    });

    testCode('Settings over the code: no frame shows it, and the choice is off', (tester) async {
      final document = await pump(tester);
      await openMenu(tester);
      covered.value = true;
      await tester.pump();
      expect(find.byType(CodeActionsMenu, skipOffstage: false), findsNothing);

      covered.value = false;
      await settle(tester);
      expect(menu, findsNothing);
      expect(document.editing.text, source);
    });

    testCode('another tab closes it', (tester) async {
      final document = await pump(tester);
      await openMenu(tester);
      workspace.tabs.activate(other);
      await settle(tester);
      expect(menu, findsNothing);
      expect(codeHasFocus(workspace.tabs.active!), isTrue);
      expect(document.editing.text, source);
    });
  });

  for (final (name, leave) in <(String, void Function())>[
    ('Settings', () => covered.value = true),
    ('another tab', () => workspace.tabs.activate(other)),
  ]) {
    testCode('$name drops the menu and the change on their way', (tester) async {
      final list = Completer<List<DartCodeAction>>();
      offered = () => list.future;
      final document = await pump(tester);
      await press(tester, LogicalKeyboardKey.period, meta: true);
      leave();
      await tester.pump(const Duration(milliseconds: 310));
      list.complete(all);
      await settle(tester);
      expect(find.byType(CodeActionsMenu, skipOffstage: false), findsNothing);

      covered.value = false;
      workspace.tabs.activate(main);
      offered = () => all;
      final result = Completer<DartActionResult>();
      analysis.onPerform = (path, text, command) => result.future;
      await settle(tester);
      workspace.focusEditor();
      await tester.pump();
      await openMenu(tester);
      await type(tester, 'organize');
      await press(tester, LogicalKeyboardKey.enter);
      expect(menu, findsNothing);
      leave();
      await settle(tester);
      result.complete((edit: import.edit, message: null));
      await settle(tester);
      expect(document.editing.text, source);
    });
  }

  group('places to fill in', () {
    testCode('Tab types in the second one', (tester) async {
      final document = await pump(tester);
      await openMenu(tester);
      await type(tester, 'widget...');
      await press(tester, LogicalKeyboardKey.enter);
      await settle(tester);
      expect(document.editing.selectedText, 'widget');

      await type(tester, 'Box');
      await press(tester, LogicalKeyboardKey.tab);
      expect(document.editing.selectedText, "Text('hi')");
      await type(tester, 'null');
      expect(codeOf(document), '    return Box(child: null);');
    });

    testCode('the options of one are shown', (tester) async {
      offered = () => <DartCodeAction>[
        edit('Wrap with Align', r'Align(${1|start,end|}, ${2:x})', isSnippet: true),
      ];
      final document = await pump(tester);
      await openMenu(tester);
      await press(tester, LogicalKeyboardKey.enter);
      await settle(tester);

      expect(document.editing.selectedText, 'start');
      expect(find.byType(CodeCompletionList), findsOneWidget);
    });

    testCode('far away: the editor scrolls there', (tester) async {
      offered = () => <DartCodeAction>[
        edit(
          "Create method 'go'",
          '\nvoid \${1:go}() {\n  \${2:body}\n}\n',
          group: DartActionGroup.fix,
          isSnippet: true,
          line: 200,
          start: 0,
          end: 0,
        ),
      ];
      final document = await pump(tester);
      final scroll = workspace.viewOf(document).scroll.verticalScroller;
      await openMenu(tester);
      expect(scroll.offset, 0);
      await press(tester, LogicalKeyboardKey.enter);
      await settle(tester);

      expect(document.editing.selectedText, 'go');
      expect(document.editing.selection.extentIndex, 201);
      final top = placeOf(tester, 201).dy - scroll.offset;
      final editor = tester.getRect(find.byType(CodeEditor));
      expect(top, greaterThan(editor.top));
      expect(top + character.height, lessThan(editor.bottom));
    });
  });

  group('a name', () {
    late List<(String, Object?)> commands;
    late DartActionResult? result;

    setUp(() {
      commands = <(String, Object?)>[];
      result = (edit: edit('', 'const NewWidget()').edit, message: null);
      analysis
        ..onPerform = ((path, text, command) {
          commands.add((command.name, command.arguments.last));
          return result;
        })
        ..onDocumentSymbols = (path, text) => const <DartSymbol>[
          DartSymbol(
            name: 'Page',
            kind: DartSymbolKind.classLike,
            range: LspRange(
              start: LspPosition(line: 0, character: 0),
              end: LspPosition(line: 4, character: 1),
            ),
            selectionRange: LspRange(
              start: LspPosition(line: 0, character: 6),
              end: LspPosition(line: 0, character: 10),
            ),
          ),
        ];
    });

    Future<CodeDocument> extract(WidgetTester tester, {Locale locale = const Locale('en')}) async {
      final document = await pump(tester, locale: locale);
      await openMenu(tester);
      await type(tester, 'extract');
      await press(tester, LogicalKeyboardKey.enter);
      await settle(tester);
      return document;
    }

    testCode('is asked for with the suggestion selected; a good one is applied', (tester) async {
      final document = await extract(tester);
      final name = tester.widget<TextField>(field).controller!;
      expect(name.text, 'NewWidget');
      expect(name.selection.textInside(name.text), 'NewWidget');
      expect(find.descendant(of: menu, matching: find.byType(ListView)), findsNothing);
      expect(commands, isEmpty);
      expect(document.editing.text, source);

      await type(tester, 'Greeting');
      await press(tester, LogicalKeyboardKey.enter);
      await settle(tester);
      expect(commands.single.$1, 'refactor.perform');
      expect(commands.single.$2, <String, Object?>{'name': 'Greeting'});
      expect(menu, findsNothing);
      expect(codeOf(document), '    return const NewWidget();');
      expect(codeHasFocus(document), isTrue);
      await press(tester, LogicalKeyboardKey.keyZ, meta: true);
      expect(document.editing.text, source);
    });

    testCode('the server does not take: its reason is below the field', (tester) async {
      const reason = "Class name must not contain ' '.";
      result = (edit: null, message: reason);
      final document = await extract(tester);
      final caret = placeOf(tester, line);
      await type(tester, 'A b');
      await press(tester, LogicalKeyboardKey.enter);
      await settle(tester);

      final below = find.descendant(of: menu, matching: find.text(reason));
      expect(tester.getTopLeft(below).dy, greaterThanOrEqualTo(tester.getBottomLeft(field).dy));
      expect(tester.getBottomLeft(below).dy, lessThanOrEqualTo(tester.getBottomLeft(menu).dy));
      expect(tester.getTopLeft(menu).dy, greaterThan(caret.dy));
      expect(tester.widget<TextField>(field).controller!.text, 'A b');
      expect(document.editing.text, source);

      result = (edit: edit('', 'const Ab()').edit, message: null);
      await press(tester, LogicalKeyboardKey.enter);
      await settle(tester);
      expect(codeOf(document), '    return const Ab();');
    });

    testCode('the file has already, in both languages', (tester) async {
      final document = await extract(tester, locale: const Locale('ru'));
      await type(tester, 'Page');
      await press(tester, LogicalKeyboardKey.enter);
      await settle(tester);
      expect(find.text('Page уже есть в этом файле'), findsOneWidget);
      expect(commands, isEmpty);
      expect(document.editing.text, source);
    });

    testCode('can be typed on while it is checked', (tester) async {
      final answer = Completer<DartActionResult>();
      analysis.onPerform = (path, text, command) => answer.future;
      await extract(tester);
      await type(tester, 'A');
      await press(tester, LogicalKeyboardKey.enter);
      await type(tester, 'b');
      expect(tester.widget<TextField>(field).controller!.text, 'Ab');
      answer.complete((edit: null, message: 'no'));
      await settle(tester);
      expect(find.text('no'), findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.text, 'Ab');
    });

    testCode('is not given: Esc closes the whole menu', (tester) async {
      final document = await extract(tester);
      await press(tester, LogicalKeyboardKey.escape);
      await settle(tester);
      await expectBackInCode(tester, document);
      expect(commands, isEmpty);
    });

    testCode('after a click on the row', (tester) async {
      await pump(tester);
      await openMenu(tester);
      await tester.tap(find.text('Extract Widget'), kind: PointerDeviceKind.mouse);
      await settle(tester);
      await type(tester, 'Good');
      expect(tester.widget<TextField>(field).controller!.text, 'Good');
    });
  });

  group('a command', () {
    late Completer<DartActionResult?> answer;

    /// Chooses "Organize Imports".
    Future<CodeDocument> choose(WidgetTester tester) async {
      answer = Completer<DartActionResult?>();
      analysis.onPerform = (path, text, command) => answer.future;
      final document = await pump(tester);
      await openMenu(tester);
      await type(tester, 'organize');
      await press(tester, LogicalKeyboardKey.enter);
      expect(menu, findsNothing);
      expect(codeHasFocus(document), isTrue);
      return document;
    }

    testCode('changes the code when it answers', (tester) async {
      final document = await choose(tester);
      answer.complete((edit: import.edit, message: null));
      await settle(tester);
      expect(document.editing.text, "import 'text.dart';\n$source");
    });

    testCode('is called off by Esc, which keeps the hover card', (tester) async {
      analysis.onHover = (path, text, position) => const DartHover(markdown: 'A text');
      final document = await choose(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: placeOf(tester, line) + const Offset(0, 5));
      await mouse.moveTo(placeOf(tester, line) + const Offset(3, 6));
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(find.byType(CodeHoverCard), findsOneWidget);

      await press(tester, LogicalKeyboardKey.escape);
      expect(find.byType(CodeHoverCard), findsOneWidget);
      answer.complete((edit: import.edit, message: null));
      await settle(tester);
      expect(document.editing.text, source);

      await press(tester, LogicalKeyboardKey.escape);
      expect(find.byType(CodeHoverCard), findsNothing);
    });

    testCode('is called off by the Esc that closes the completion list', (tester) async {
      analysis.onComplete = (path, text, position) => <DartCompletion>[
        const DartCompletion(label: 'Text', kind: DartCompletionKind.classType, insertText: 'Text'),
      ];
      final document = await choose(tester);
      await press(tester, LogicalKeyboardKey.space, control: true);
      await settle(tester);
      expect(find.byType(CodeCompletionList), findsOneWidget);

      await press(tester, LogicalKeyboardKey.escape);
      expect(find.byType(CodeCompletionList), findsNothing);
      answer.complete((edit: import.edit, message: null));
      await settle(tester);
      expect(document.editing.text, source);
    });

    testCode('changes nothing once the user typed on', (tester) async {
      final document = await choose(tester);
      await type(tester, 'x');
      answer.complete((edit: import.edit, message: null));
      await settle(tester);
      expect(document.editing.text, source.replaceFirst('Te', 'Tex'));
    });

    testCode('is not dropped by the chat or a scroll', (tester) async {
      final document = await choose(tester);
      final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(placeOf(tester, 30));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 40)));
      chat.requestFocus();
      await settle(tester);
      answer.complete((edit: import.edit, message: null));
      await settle(tester);
      expect(document.editing.text, "import 'text.dart';\n$source");
      expect(chat.hasPrimaryFocus, isTrue);
    });

    testCode('that answers while the chat has the focus shows no list', (tester) async {
      final document = await choose(tester);
      chat.requestFocus();
      await settle(tester);
      final options = edit('', r'Align(${1|start,end|}, ${2:x})', isSnippet: true);
      answer.complete((edit: options.edit, message: null));
      await settle(tester);
      expect(document.editing.selectedText, 'start');
      expect(find.byType(CodeCompletionList), findsNothing);
      expect(chat.hasPrimaryFocus, isTrue);
    });

    for (final (what, result, message) in <(String, DartActionResult?, String)>[
      ('that failed', null, 'The search did not finish'),
      ('without a change', (edit: null, message: null), 'Nothing to change here'),
      ('with a reason', (edit: null, message: 'Cannot organize'), 'Cannot organize'),
      (
        'that names another file',
        (
          edit: DartWorkspaceEdit.fromJson(<String, Object?>{
            'changes': <String, Object?>{'file://$other': <Object?>[]},
          }),
          message: null,
        ),
        'This change also touches other files',
      ),
    ]) {
      testCode('$what says so at the bottom', (tester) async {
        final document = await choose(tester);
        answer.complete(result);
        await settle(tester);
        expect(find.text(message), findsOneWidget);
        expect(
          tester.getCenter(find.text(message)).dy,
          greaterThan(tester.getCenter(find.byType(CodeEditor)).dy),
        );
        expect(document.editing.text, source);
        await tester.pump(CodeEditorView.messageDuration);
        expect(find.text(message), findsNothing);
      });
    }
  });

  group('no menu', () {
    for (final (what, answer, status, message)
        in <(String, List<DartCodeAction>?, DartAnalysisStatus, String)>[
          (
            'without actions',
            const <DartCodeAction>[],
            const DartAnalysisStatus.ready(),
            'Nothing to change here',
          ),
          (
            'without an answer',
            null,
            const DartAnalysisStatus.ready(),
            'The search did not finish',
          ),
          (
            'before the server runs',
            const <DartCodeAction>[],
            const DartAnalysisStatus.starting(),
            'Analyzing…',
          ),
          (
            'without a server',
            const <DartCodeAction>[],
            const DartAnalysisStatus.unavailable(reason: 'no dart'),
            'Dart analysis unavailable',
          ),
        ]) {
      testCode('$what: "$message" at the bottom', (tester) async {
        offered = () => answer;
        final document = await pump(tester);
        analysis.status.value = status;
        await tester.pump();
        // The footer has some of the same words.
        final before = find.text(message).evaluate().length;
        await pressActions(tester);

        expect(menu, findsNothing);
        expect(find.text(message), findsNWidgets(before + 1));
        expect(codeHasFocus(document), isTrue);
        await tester.pump(CodeEditorView.messageDuration);
        expect(find.text(message), findsNWidgets(before));
      });
    }

    testCode('in a read-only file: "Read-only", and nothing is asked', (tester) async {
      await pump(tester, path: outside, index: 0, offset: 3);
      expect(await pressActions(tester), isTrue);
      expect(menu, findsNothing);
      expect(asked, isEmpty);
      expect(find.text('Read-only'), findsOneWidget);
      await tester.pump(CodeEditorView.messageDuration);
      expect(find.text('Read-only'), findsNothing);
    });

    testCode('in pubspec.yaml, and the key is not taken', (tester) async {
      await pump(tester, path: pubspec, index: 0, offset: 3);
      expect(await pressActions(tester), isFalse);
      expect(menu, findsNothing);
      expect(asked, isEmpty);
    });
  });
}

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_rename.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/widgets/code_editor_view.dart';
import 'package:flutter_code_agent/code_view/widgets/code_rename_dialog.dart';
import 'package:flutter_code_agent/code_view/widgets/code_rename_field.dart';
import 'package:flutter_code_agent/code_view/widgets/code_view.dart';
import 'package:flutter_code_agent/snippets/data/snippets_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:re_editor/re_editor.dart';

import 'memory_code_files_repository.dart';
import 'memory_code_view_state_repository.dart';
import 'memory_dart_analysis_repository.dart';
import 'test_app.dart';

/// Presses [key] with the modifiers; whether anything in the app took it.
Future<bool> pressKey(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool meta = false,
  bool shift = false,
  bool control = false,
}) async {
  final held = <LogicalKeyboardKey>[
    if (meta) LogicalKeyboardKey.metaLeft,
    if (shift) LogicalKeyboardKey.shiftLeft,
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

/// Types [text] as the keyboard does: it goes to the field or the code that has the text input.
Future<void> typeText(WidgetTester tester, String text) async {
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
  await tester.pump();
}

/// Holds [key] with ⌘ down: a press and [repeats] repeats, with [between] after each of them. The
/// key is up again after it.
Future<void> holdKey(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  required int repeats,
  required Future<void> Function() between,
  bool shift = false,
}) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyDownEvent(key);
  await between();
  for (var i = 0; i < repeats; i++) {
    await tester.sendKeyRepeatEvent(key);
    await between();
  }
  await tester.sendKeyUpEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
  await tester.pump();
}

/// Size of a character of the code, as high as a line.
final Size codeCharacter = (TextPainter(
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

/// {@template code_rename_bench}
/// A project with one `CodeView` on the screen, beside a chat, and an analysis that renames as the
/// server does: every place where the word stands, in all files as they are now.
/// {@endtemplate}
final class CodeRenameBench {
  /// {@macro code_rename_bench}
  ///
  /// The project has the files [more] too.
  CodeRenameBench([Map<String, String>? more, this._snippets])
    : files = MemoryCodeFilesRepository(
        files: <String, String>{box: boxText, page: pageText, app: appText, ...?more},
      ) {
    addTearDown(covered.dispose);
    addTearDown(chat.dispose);
    addTearDown(shown.dispose);
    analysis
      ..onPrepareRename = _prepare
      ..onDefinition = _define
      ..onRename = _rename
      ..onImportsFor = _imports;
  }

  /// The project's folder.
  static const String root = '/p';

  /// The file named after the class in it.
  static const String box = '$root/lib/box.dart';

  /// Uses the class and declares `make`.
  static const String page = '$root/lib/page.dart';

  /// Uses the class and its `twice`.
  static const String app = '$root/lib/app.dart';

  /// What [box] reads: `value` is only here, `twice` in [app] too, `Box` in all three.
  static const String boxText = '''
class Box {
  int size = 0;

  int twice() {
    final value = size * 2;
    return value;
  }
}
''';

  /// What [page] reads.
  static const String pageText = "import 'box.dart';\n\nBox make() => Box();\n";

  /// What [app] reads.
  static const String appText = "import 'box.dart';\n\nfinal it = Box().twice();\n";

  /// The snippets the completion list offers; none when `null`.
  final ISnippetsRepository? _snippets;

  /// The project's files.
  final MemoryCodeFilesRepository files;

  /// The analysis; a test can answer in its place.
  final MemoryDartAnalysisRepository analysis = MemoryDartAnalysisRepository();

  /// The Code view's state; made by [pump].
  late final CodeWorkspace workspace;

  /// Whether another page covers the code, as Settings does.
  final ValueNotifier<bool> covered = ValueNotifier<bool>(false);

  /// Whether the code is on the screen; not with "Chat".
  final ValueNotifier<bool> shown = ValueNotifier<bool>(true);

  /// The composer beside the code.
  final FocusNode chat = FocusNode();

  /// Held back by a test: [_rename] answers once it completes.
  Completer<void>? searching;

  /// The new names the server was asked for.
  final List<String> asked = <String>[];

  /// The tab [path].
  CodeDocument tab(String path) => workspace.tabs.tabs.singleWhere((tab) => tab.path == path);

  /// The text of [path] in its tab.
  String textOf(String path) => tab(path).editing.text;

  /// Whether typing goes to the code of the shown tab.
  bool get codeHasFocus => workspace.viewOf(workspace.tabs.active!).focus.hasPrimaryFocus;

  Future<DartRenameStart?> _prepare(String path, String text, LspPosition at) async {
    final line = text.split('\n')[at.line];
    final word = RegExp(r'\w+')
        .allMatches(line)
        .where((word) => word.start <= at.character && at.character <= word.end)
        .firstOrNull;
    if (word == null) return (target: null, message: null);
    return (
      target: (range: _range(at.line, word.start, word.end), name: word.group(0)!),
      message: null,
    );
  }

  Future<List<LspLocation>> _define(String path, String text, LspPosition at) async {
    final name = (await _prepare(path, text, at))?.target?.name;
    return <LspLocation>[
      if (name != null)
        for (final file in _dartFiles)
          for (final edit in _editsOf(await workspace.changes.textOf(file), name, ''))
            LspLocation(path: file, range: edit.range),
    ].take(1).toList();
  }

  Future<DartRenameAnswer?> _rename(String path, String text, LspPosition at, String to) async {
    asked.add(to);
    final name = (await _prepare(path, text, at))!.target!.name;
    await searching?.future;
    if (to.isEmpty || to.contains(' ')) {
      return (edit: null, message: "The name '$to' can't be used.");
    }
    final edits = <String, List<LspTextEdit>>{
      for (final file in _dartFiles)
        if (_editsOf(await workspace.changes.textOf(file), name, to) case final edits
            when edits.isNotEmpty)
          file: edits,
    };
    final from = '$root/lib/${name.toLowerCase()}.dart';
    return (
      edit: DartProjectEdit(
        edits,
        fileRename: name[0] == name[0].toUpperCase() && files.files.containsKey(from)
            ? (from: from, to: '$root/lib/${to.toLowerCase()}.dart')
            : null,
      ),
      message: null,
    );
  }

  Future<DartProjectEdit?> _imports(String from, String to) async =>
      DartProjectEdit(<String, List<LspTextEdit>>{
        for (final file in _dartFiles)
          if (_importsIn(await workspace.changes.textOf(file), from, to) case final edits
              when edits.isNotEmpty)
            file: edits,
      });

  List<String> get _dartFiles => <String>[
    for (final path in files.files.keys)
      if (p.isWithin(root, path) && path.endsWith('.dart')) path,
  ];

  static LspRange _range(int line, int start, int end) => LspRange(
    start: LspPosition(line: line, character: start),
    end: LspPosition(line: line, character: end),
  );

  static List<LspTextEdit> _editsOf(String text, String name, String to) =>
      _all(text, RegExp('\\b$name\\b(?!\\.dart)'), to);

  static List<LspTextEdit> _importsIn(String text, String from, String to) =>
      _all(text, "'${p.basename(from)}'", "'${p.basename(to)}'");

  static List<LspTextEdit> _all(String text, Pattern what, String to) => <LspTextEdit>[
    for (final (index, line) in text.split('\n').indexed)
      for (final match in what.allMatches(line))
        LspTextEdit(range: _range(index, match.start, match.end), newText: to),
  ];

  /// Shows the project with the files [open] in tabs, the last one in front with the focus in its
  /// code.
  Future<void> pump(
    WidgetTester tester, {
    List<String> open = const <String>[page, box],
    Size size = const Size(1280, 800),
    Locale locale = const Locale('en'),
    ThemeData? theme,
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
      snippets: _snippets,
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
          child: Row(
            children: <Widget>[
              if (size.width > 600)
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
                child: ValueListenableBuilder<bool>(
                  valueListenable: shown,
                  builder: (context, shown, _) => shown
                      ? CodeView(
                          workspace: workspace,
                          onOpenExternally: (_) {},
                          showExplorer: size.width > 600,
                        )
                      : const SizedBox.expand(),
                ),
              ),
            ],
          ),
        ),
        locale: locale,
        theme: theme,
      ),
    );
    for (final path in open) {
      await tester.runAsync(() => workspace.tabs.open(path));
    }
    await settle(tester);
    await tester.tap(find.byType(CodeEditor));
    // The editor asks for the focus once more right after a press.
    await tester.pump(const Duration(milliseconds: 1));
  }

  /// Shows the tab [path] with the focus in its code.
  Future<void> show(WidgetTester tester, String path) async {
    workspace.tabs.activate(path);
    await tester.pump();
    workspace.focusEditor();
    await settle(tester);
  }

  /// Lets answers and reads arrive; takes 60 ms of the test's clock.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  /// Lets the files rest, so that the next search does not wait for them.
  Future<void> rest(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
  }

  /// Puts the caret of the shown tab into the [nth] place of [word].
  Future<void> caretOn(WidgetTester tester, String word, {int nth = 0}) async {
    final document = workspace.tabs.active!;
    final (line, match) = <(int, Match)>[
      for (final (index, line) in document.editing.text.split('\n').indexed)
        for (final match in RegExp('\\b$word\\b').allMatches(line)) (index, match),
    ][nth];
    document.editing.selection = CodeLineSelection.collapsed(index: line, offset: match.start + 1);
    await tester.pump();
  }

  /// Presses F2 and waits for its answers; whether anything took the key.
  Future<bool> pressRename(WidgetTester tester) async {
    final taken = await pressKey(tester, LogicalKeyboardKey.f2);
    await settle(tester);
    return taken;
  }

  /// F2 on [word], then [name] and Enter.
  Future<void> rename(WidgetTester tester, String word, String name, {int nth = 0}) async {
    await caretOn(tester, word, nth: nth);
    await pressRename(tester);
    expect(field, findsOneWidget);
    await typeText(tester, name);
    await pressKey(tester, LogicalKeyboardKey.enter);
    await settle(tester);
  }

  /// [rename] with the list confirmed by Enter.
  Future<void> renameAll(WidgetTester tester, String word, String name, {int nth = 0}) async {
    await rename(tester, word, name, nth: nth);
    expect(list, findsOneWidget);
    await pressKey(tester, LogicalKeyboardKey.enter);
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(list, findsNothing);
  }

  /// Takes everything down; the timers of the files and the tabs run out.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    workspace.dispose();
    await tester.pump(const Duration(seconds: 2));
  }

  /// The field over the name.
  final Finder field = find.byType(CodeRenameField);

  /// The list to confirm.
  final Finder list = find.byType(CodeRenameDialog);

  /// Where [offset] of line [index] of the code is with nothing scrolled: the top of the line.
  Offset placeOf(WidgetTester tester, int index, int offset) => Offset(
    tester.getTopRight(find.byType(DefaultCodeChunkIndicator)).dx +
        CodeEditorView.padding +
        offset * codeCharacter.width,
    tester.getTopLeft(find.byType(CodeEditor)).dy +
        CodeEditorView.padding +
        index * codeCharacter.height,
  );
}

/// A test on macOS with a [CodeRenameBench], taken down at its end.
void testRename(
  String description,
  Future<void> Function(WidgetTester tester, CodeRenameBench bench) body, {
  Map<String, String>? files,
}) => testWidgets(description, (tester) async {
  final bench = CodeRenameBench(files);
  await body(tester, bench);
  await bench.close(tester);
}, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

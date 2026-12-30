@Tags(<String>['dart_analysis'])
library;

import 'dart:async';
import 'dart:io' as io;

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_code_action.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/_core/flutter_daemon/flutter_executable.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/code_view/controller/action_edit.dart';
import 'package:flutter_code_agent/code_view/controller/closing_labels.dart';
import 'package:flutter_code_agent/code_view/controller/code_actions_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_creation.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_format.dart';
import 'package:flutter_code_agent/code_view/controller/code_navigation_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_rename_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/controller/dart_completion_controller.dart';
import 'package:flutter_code_agent/code_view/data/code_files_repository.dart';
import 'package:flutter_code_agent/code_view/data/dart_analysis_repository.dart';
import 'package:flutter_code_agent/code_view/models/code_view_state.dart';
import 'package:flutter_code_agent/code_view/models/dart_analysis_status.dart';
import 'package:flutter_code_agent/code_view/models/rename_message.dart';
import 'package:flutter_code_agent/code_view/models/rename_plan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_code_view_state_repository.dart';

/// Opt-in: `DART_LSP_TEST=1 flutter test --tags dart_analysis test/integration/dart_analysis_test.dart`.
///
/// Starts the real `dart language-server` on this repository (a Flutter project) and talks to it
/// about a file that exists only in the editor. The ⌘. menu, the renames and the closing labels have
/// projects of their own in a temporary folder.
void main() {
  final enabled = io.Platform.environment['DART_LSP_TEST'] == '1';
  final root = io.Directory.current.path;
  final file = p.join(root, 'lib', '_dart_analysis_probe.dart');
  final environment = ShellEnvironment(Map<String, String>.of(io.Platform.environment));
  late DartAnalysisRepositoryImpl analysis;

  setUp(() {
    analysis = DartAnalysisRepositoryImpl(root: root, environment: environment);
    addTearDown(analysis.dispose);
  });

  /// Makes the project `probe` in the folder [project], with Flutter from the pub cache. Returns why
  /// that does not work; `null` when it does.
  Future<String?> createProject(String project) async {
    io.File(p.join(project, 'pubspec.yaml')).writeAsStringSync(
      'name: probe\n'
      'environment:\n'
      '  sdk: ^3.12.0\n'
      'dependencies:\n'
      '  flutter:\n'
      '    sdk: flutter\n',
    );
    io.File(p.join(project, 'analysis_options.yaml')).writeAsStringSync('analyzer:\n');
    final flutter = flutterExecutableFor(null, which: environment.which);
    if (flutter == null) return 'flutter is not on the PATH';
    final got = await io.Process.run(
      flutter,
      const <String>['pub', 'get', '--offline'],
      workingDirectory: project,
      environment: environment.variables,
    );
    return got.exitCode == 0
        ? null
        : 'package:flutter cannot be resolved offline: ${got.stdout}${got.stderr}';
  }

  /// Waits for the server to come up and finish its first analysis.
  Future<void> ready() async {
    final deadline = DateTime.now().add(const Duration(minutes: 2));
    while (analysis.status.value is! DartAnalysis$ReadyState) {
      if (analysis.status.value case DartAnalysis$UnavailableState(:final reason)) {
        fail('the server is unavailable: $reason');
      }
      if (DateTime.now().isAfter(deadline))
        fail('the server is not ready: ${analysis.status.value}');
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  test('stful in an empty file returns a snippet whose body contains StatefulWidget', () async {
    analysis.open(file, 'stful');
    await ready();

    var items = const <DartCompletion>[];
    final deadline = DateTime.now().add(const Duration(minutes: 1));
    // The server labels it "Flutter Stateful Widget"; `stful` is what typing matches.
    bool isStful(DartCompletion item) => item.filterText == 'stful';
    while (!items.any(isStful) && DateTime.now().isBefore(deadline)) {
      items = (await analysis.complete(
        file,
        'stful',
        const LspPosition(line: 0, character: 5),
      )).items;
      if (!items.any(isStful)) await Future<void>.delayed(const Duration(milliseconds: 500));
    }

    final stful = items.firstWhere(isStful);
    expect(stful.kind, DartCompletionKind.snippet);
    expect(stful.isSnippet, isTrue);
    expect(stful.insertText, contains('StatefulWidget'));
    expect(stful.insertText, contains(r'${1:'));
  }, skip: enabled ? false : 'Runs the real dart language-server; set DART_LSP_TEST=1');

  /// The text after typing [word] at the end of [before] and taking the server's snippet with that
  /// name, with the editor's line breaks.
  Future<(String, DartCompletionController, CodeDocument)> take(String before, String word) async {
    final document = await CodeDocument.open(
      file,
      files: MemoryCodeFilesRepository(files: <String, String>{file: before}),
    );
    addTearDown(document.dispose);
    analysis.open(file, before);
    await ready();
    final completion = DartCompletionController(document: document, analysis: analysis);
    addTearDown(completion.dispose);
    final lines = document.editing.codeLines;
    document.editing
      ..selection = CodeLineSelection.collapsed(index: lines.length - 1, offset: lines.last.length)
      ..replaceSelection(word);
    bool isSnippet(DartCompletion item) =>
        item.filterText == word && item.kind == DartCompletionKind.snippet;
    final deadline = DateTime.now().add(const Duration(minutes: 1));
    while (!completion.items.any(isSnippet) && DateTime.now().isBefore(deadline)) {
      completion.trigger();
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    await completion.select(completion.items.firstWhere(isSnippet));
    return (document.editing.codeLines.asString(TextLineBreak.lf), completion, document);
  }

  for (final (name, lineBreak) in const <(String, String)>[('LF', '\n'), ('CRLF', '\r\n')]) {
    group("the server's snippets in a file with $name", () {
      // It indents these itself, but not a declaration of the top level.
      for (final (word, inserted) in const <(String, String)>[
        ('for', '  for (var i = 0; i < count; i++) {\n    \n  }'),
        ('if', '  if (condition) {\n    \n  }'),
        ('main', '  void main(List<String> args) {\n    \n  }'),
      ]) {
        test('$word is indented once', () async {
          final before = word == 'main' ? 'int a = 1;\n  ' : 'void f() {\n  ';
          final (text, _, _) = await take(before.replaceAll('\n', lineBreak), word);

          expect(text, '${before.trimRight()}\n$inserted');
        });
      }

      test('stful takes the name of the widget everywhere', () async {
        final (_, completion, document) = await take('int a = 1;$lineBreak', 'stful');
        document.editing.replaceSelection('Card');

        final text = document.editing.codeLines.asString(TextLineBreak.lf);
        expect(text, contains('\nclass Card extends StatefulWidget {\n'));
        expect(text, contains('\n  State<Card> createState() => _CardState();\n}\n'));
        expect(text, contains('\nclass _CardState extends State<Card> {\n'));
        expect(completion.nextStop(), isTrue);
        expect(document.editing.selectedText, 'const Placeholder()');
      });
    }, skip: enabled ? false : 'Runs the real dart language-server; set DART_LSP_TEST=1');
  }

  test('void main() { x; } gets an error on x', () async {
    final published = Completer<DartFileDiagnostics>();
    analysis.diagnostics.listen((diagnostics) {
      if (diagnostics.path == file &&
          diagnostics.diagnostics.any((d) => d.severity == DartSeverity.error) &&
          !published.isCompleted) {
        published.complete(diagnostics);
      }
    });

    analysis.open(file, 'void main() { x; }\n');
    await ready();
    final diagnostics = await published.future.timeout(const Duration(minutes: 1));

    final error = diagnostics.diagnostics.firstWhere((d) => d.severity == DartSeverity.error);
    expect(error.range.start, const LspPosition(line: 0, character: 14));
    expect(error.code, isNotNull);
  }, skip: enabled ? false : 'Runs the real dart language-server; set DART_LSP_TEST=1');

  /// Asks [request] until [done] holds or a minute passes (the server may still be analyzing).
  Future<T> eventually<T>(Future<T> Function() request, bool Function(T value) done) async {
    final deadline = DateTime.now().add(const Duration(minutes: 1));
    var value = await request();
    while (!done(value) && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      value = await request();
    }
    return value;
  }

  const widget =
      "import 'package:flutter/widgets.dart';\n\n"
      'class Probe extends StatelessWidget {\n'
      '  const Probe({super.key});\n\n'
      '  @override\n'
      '  Widget build(BuildContext context) => const SizedBox();\n'
      '}\n';
  // `StatelessWidget` on line 2, from column 20.
  const onStateless = LspPosition(line: 2, character: 22);

  test('hover on StatelessWidget gives its docs', () async {
    analysis.open(file, widget);
    await ready();

    final hover = await eventually(
      () => analysis.hover(file, widget, onStateless),
      (hover) => hover != null,
    );

    expect(hover?.markdown, contains('StatelessWidget'));
  }, skip: enabled ? false : 'Runs the real dart language-server; set DART_LSP_TEST=1');

  test('the definition of StatelessWidget is in the Flutter SDK', () async {
    analysis.open(file, widget);
    await ready();

    final locations = await eventually(
      () => analysis.definition(file, widget, onStateless),
      (locations) => locations?.isNotEmpty ?? false,
    );

    expect(locations?.single.path, endsWith('framework.dart'));
    expect(p.isWithin(root, locations!.single.path), isFalse);
  }, skip: enabled ? false : 'Runs the real dart language-server; set DART_LSP_TEST=1');

  test('references to a local function include its declaration and its call', () async {
    const text = 'void foo() {}\n\nvoid main() {\n  foo();\n}\n';
    analysis.open(file, text);
    await ready();

    final locations = await eventually(
      () => analysis.references(file, text, const LspPosition(line: 3, character: 3)),
      (locations) => (locations?.length ?? 0) >= 2,
    );

    expect(locations?.map((l) => (l.path, l.range.start.line)).toSet(), <(String, int)>{
      (file, 0),
      (file, 3),
    });
  }, skip: enabled ? false : 'Runs the real dart language-server; set DART_LSP_TEST=1');

  group('a click', () {
    const text =
        'class Dog {\n'
        '  const Dog(this.name);\n'
        '  const Dog.old(this.name);\n'
        '  factory Dog.parse(String text) => Dog(text);\n'
        "  static Dog sample() => const Dog.old('sample');\n"
        '  final String name;\n'
        '  void say() {}\n'
        '}\n'
        '\n'
        'class Cat {}\n'
        '\n'
        "String tell(Object pet) => switch (pet) { Dog(:final name) => name, _ => '' };\n"
        '\n'
        'void main() {\n'
        "  final dog = Dog('Rex');\n"
        '  dog.say();\n'
        "  Dog.parse('Max').say();\n"
        '  Dog.sample();\n'
        "  if (dog case Dog(name: 'Rex')) Cat();\n"
        '  for (final item in <int>[1]) {\n'
        '    item.abs();\n'
        '  }\n'
        '  Plain.one;\n'
        '  Named.three;\n'
        '}\n'
        '\n'
        'enum Plain { one, two }\n'
        '\n'
        'enum Named {\n'
        '  three.make(1);\n'
        '\n'
        '  const Named.make(this.size);\n'
        '  final int size;\n'
        '}\n'
        '\n'
        'class Owl {}\n'
        '\n'
        'extension on Owl { }\n';
    final lines = text.split('\n');

    /// Where [code] is in the text; it has to be there once.
    LspPosition of(String code) {
      expect(code.allMatches(text), hasLength(1), reason: code);
      final line = lines.indexWhere((line) => line.contains(code));
      return LspPosition(line: line, character: lines[line].indexOf(code));
    }

    /// What a click on the first name of [code] opens, once the server knows [atLeast] places.
    Future<CodeJump> click(String code, {bool toType = false, int atLeast = 1}) async {
      final document = await CodeDocument.open(
        file,
        files: MemoryCodeFilesRepository(files: <String, String>{file: text}),
      );
      addTearDown(document.dispose);
      analysis.open(file, text);
      await ready();
      final navigation = CodeNavigationController(document: document, analysis: analysis);
      addTearDown(navigation.dispose);
      final jump = await eventually(
        () => navigation.jumpFrom(of(code), toType: toType),
        (jump) => jump != null && jump.locations.length >= atLeast,
      );
      return jump!;
    }

    /// The code of each place, from its name to the end of the line.
    List<String> codeAt(CodeJump jump) => <String>[
      for (final location in jump.locations)
        if (location.path == file)
          lines[location.range.start.line].substring(location.range.start.character)
        else
          location.path,
    ];

    test('on a variable gives its declaration, with toType its class', () async {
      final declaration = await click('dog.say()');
      final type = await click('dog.say()', toType: true);

      expect(declaration.kind, CodeJumpKind.definitions);
      expect(codeAt(declaration), <String>["dog = Dog('Rex');"]);
      expect(type.kind, CodeJumpKind.typeDefinitions);
      expect(codeAt(type), <String>['Dog {']);
    });

    test('on a creation gives the constructor or the class', () async {
      final jump = await click("Dog('Rex')");

      expect(jump.kind, CodeJumpKind.definitions);
      expect(codeAt(jump).single, anyOf('Dog(this.name);', 'Dog {'));
    });

    test('on a class gives its uses without its own constructors, the creations marked', () async {
      final jump = await click('Dog {', atLeast: 8);

      expect(jump.kind, CodeJumpKind.references);
      expect(jump.constructors, <String>{'old', 'parse'});
      const created = <String>[
        'Dog(text);',
        "Dog.old('sample');",
        "Dog('Rex');",
        "Dog.parse('Max').say();",
      ];
      expect(
        codeAt(jump),
        unorderedEquals(<String>[
          ...created,
          "Dog sample() => const Dog.old('sample');",
          "Dog(:final name) => name, _ => '' };",
          'Dog.sample();',
          "Dog(name: 'Rex')) Cat();",
        ]),
      );
      expect(<String>[
        for (final (index, location) in jump.locations.indexed)
          if (isCreation(
            lines[location.range.start.line],
            start: location.range.start.character,
            end: location.range.end.character,
            constructors: jump.constructors!,
          ))
            codeAt(jump)[index],
      ], unorderedEquals(created));
    });

    test('on a class used once gives one place', () async {
      final jump = await click('Cat {}');

      expect(jump.kind, CodeJumpKind.references);
      expect(codeAt(jump), <String>['Cat();']);
    });

    for (final (name, code, use) in const <(String, String, String)>[
      ('a value of an enum', 'one, two }', 'one;'),
      ('a value of an enum that calls a constructor', 'three.make(1)', 'three;'),
      ('the variable of a for-in loop', 'item in', 'item.abs();'),
    ]) {
      test('on $name gives its uses', () async {
        final jump = await click(code);

        expect(jump.kind, CodeJumpKind.references);
        expect(codeAt(jump), <String>[use]);
        expect(jump.constructors, isNull);
      });
    }

    test('on a use of an enum value gives its declaration', () async {
      final jump = await click('one;');

      expect(jump.kind, CodeJumpKind.definitions);
      expect(codeAt(jump), <String>['one, two }']);
    });

    test('on the class of an extension without a name gives the class', () async {
      final jump = await click('Owl { }');

      expect(jump.kind, CodeJumpKind.definitions);
      expect(codeAt(jump), <String>['Owl {}']);
    });
  }, skip: enabled ? false : 'Runs the real dart language-server; set DART_LSP_TEST=1');

  group('the ⌘. menu', () {
    const body =
        "import 'package:flutter/widgets.dart';\n"
        '\n'
        'class Page extends StatelessWidget {\n'
        '  const Page({super.key});\n'
        '\n'
        '  @override\n'
        '  Widget build(BuildContext context) {\n'
        '    return Column(\n'
        '      children: <Widget>[\n'
        "        Text('one'),\n"
        '      ],\n'
        '    );\n'
        '  }\n'
        '}\n';
    late io.Directory folder;
    late String project;
    late String page;

    /// Why the tests cannot run; `null` when they can.
    String? unresolved;

    // A project of its own with Flutter, made from what is in the pub cache.
    setUpAll(() async {
      folder = io.Directory.systemTemp.createTempSync('dart_actions_test');
      project = folder.resolveSymbolicLinksSync();
      page = p.join(project, 'lib', 'page.dart');
      io.File(p.join(project, 'lib', 'kennel.dart'))
        ..createSync(recursive: true)
        ..writeAsStringSync('class Kennel {}\n');
      unresolved = await createProject(project);
    });
    tearDownAll(() => folder.deleteSync(recursive: true));

    setUp(() {
      analysis = DartAnalysisRepositoryImpl(root: project, environment: environment);
      addTearDown(analysis.dispose);
    });

    void menuTest(String name, Future<void> Function() run) => test(name, () async {
      if (unresolved case final reason?) return markTestSkipped(reason);
      await run();
    });

    /// [text] in the editor, with [code] (it has to be there once) selected or, by default, the
    /// caret in it.
    Future<(CodeDocument, CodeActionsController)> openAt(
      String text,
      String code, {
      bool select = false,
    }) async {
      expect(code.allMatches(text), hasLength(1), reason: code);
      final document = await CodeDocument.open(
        page,
        files: MemoryCodeFilesRepository(files: <String, String>{page: text}),
      );
      addTearDown(document.dispose);
      final lines = text.split('\n');
      final index = lines.indexWhere((line) => line.contains(code));
      final offset = lines[index].indexOf(code);
      document.editing.selection = CodeLineSelection(
        baseIndex: index,
        baseOffset: select ? offset : offset + 1,
        extentIndex: index,
        extentOffset: select ? offset + code.length : offset + 1,
      );
      analysis.open(page, text);
      await ready();
      final actions = CodeActionsController(document: document, analysis: analysis);
      addTearDown(actions.dispose);
      return (document, actions);
    }

    /// Opens the menu, chooses the row [title] and, when it asks for one, gives [name].
    Future<CodeActionsOutcome> choose(
      CodeActionsController actions,
      String title, [
      String? name,
    ]) async {
      final row = await eventually(() async {
        await actions.show();
        return actions.rows.indexWhere((action) => action.title == title);
      }, (row) => row >= 0);
      expect(row, isNonNegative, reason: '$title is not among ${actions.rows}');
      final outcome = await actions.choose(row);
      return name == null ? outcome : actions.submitName(name);
    }

    menuTest('"Wrap with Padding" and one undo', () async {
      final (document, actions) = await openAt(body, "Text('one')");
      final outcome = await choose(actions, 'Wrap with Padding');
      applyActionEdits(document.editing, outcome.edits);

      expect(
        document.editing.text,
        body.replaceFirst(
          "        Text('one'),\n",
          '        Padding(\n'
              '          padding: const EdgeInsets.all(8.0),\n'
              "          child: Text('one'),\n"
              '        ),\n',
        ),
      );
      document.editing.undo();
      expect(document.editing.text, body);
    });

    menuTest('"Wrap with widget..." and its two places', () async {
      final (document, actions) = await openAt(body, "Text('one')");
      final completion = DartCompletionController(document: document, analysis: analysis);
      addTearDown(completion.dispose);
      final outcome = await choose(actions, 'Wrap with widget...');
      completion.applyEdits(outcome.edits);

      expect(document.editing.text, body.replaceFirst("Text('one')", "widget(child: Text('one'))"));
      expect(document.editing.selectedText, 'widget');
      document.editing.replaceSelection('Center');
      expect(completion.nextStop(), isTrue);
      expect(document.editing.selectedText, 'child');
    });

    menuTest('an import for a class of the project', () async {
      final text = body.replaceFirst("'one'", r"'${Kennel()}'");
      final (document, actions) = await openAt(text, 'Kennel');
      final outcome = await choose(actions, "Add 'import' of 'package:probe/kennel.dart'");
      applyActionEdits(document.editing, outcome.edits);

      expect(
        document.editing.text,
        text.replaceFirst(
          "widgets.dart';\n",
          "widgets.dart';\nimport 'package:probe/kennel.dart';\n",
        ),
      );
    });

    menuTest('"Extract Widget" under a name', () async {
      final (document, actions) = await openAt(body, 'Column(');
      final outcome = await choose(actions, 'Extract Widget', 'PageBody');
      applyActionEdits(document.editing, outcome.edits);

      expect(actions.nameError, isNull);
      expect(
        document.editing.text,
        "import 'package:flutter/widgets.dart';\n"
        '\n'
        'class Page extends StatelessWidget {\n'
        '  const Page({super.key});\n'
        '\n'
        '  @override\n'
        '  Widget build(BuildContext context) {\n'
        '    return PageBody();\n'
        '  }\n'
        '}\n'
        '\n'
        'class PageBody extends StatelessWidget {\n'
        '  const PageBody({\n'
        '    super.key,\n'
        '  });\n'
        '\n'
        '  @override\n'
        '  Widget build(BuildContext context) {\n'
        '    return Column(\n'
        '      children: <Widget>[\n'
        "        Text('one'),\n"
        '      ],\n'
        '    );\n'
        '  }\n'
        '}\n',
      );
    });

    menuTest('"Extract Widget" under a name that cannot be used changes nothing', () async {
      final (document, actions) = await openAt(body, 'Column(');
      final refused = await choose(actions, 'Extract Widget', 'page body');

      expect(refused.edits, isEmpty);
      expect(actions.nameError, (message: "Class name must not contain ' '.", taken: null));

      final taken = await actions.submitName('Page');

      expect(taken.edits, isEmpty);
      expect(actions.nameError, (message: null, taken: 'Page'));
      expect(actions.open, isTrue);
      expect(document.editing.text, body);
    });

    const sum = 'int sum(int a, int b) {\n  return a + b * 2;\n}\n';

    menuTest('"Extract Local Variable" from the selected code', () async {
      final (document, actions) = await openAt(sum, 'b * 2', select: true);
      final outcome = await choose(actions, 'Extract Local Variable', 'twice');
      applyActionEdits(document.editing, outcome.edits);

      expect(
        document.editing.text,
        'int sum(int a, int b) {\n  var twice = b * 2;\n  return a + twice;\n}\n',
      );
    });

    // The server tells the reason in a notification of its own, among the errors of the new text.
    menuTest('the reason of a refused name comes right after a change of the text', () async {
      final (_, actions) = await openAt(sum, 'b * 2', select: true);
      await choose(actions, 'Extract Local Variable');
      final command = actions.rows
          .firstWhere((action) => action.title == 'Extract Local Variable')
          .command!
          .named('a b');
      final results = <DartActionResult?>[
        for (var i = 0; i < 40; i++)
          await analysis.perform(page, '$sum${'int a = x;\n' * (i + 1)}', command),
      ];

      expect(results, everyElement((edit: null, message: "Variable name must not contain ' '.")));
    });

    menuTest('"Organize Imports"', () async {
      const text =
          "import 'package:flutter/widgets.dart';\n"
          "import 'dart:io';\n"
          "import 'dart:async';\n"
          '\n'
          'Widget f(File file) => Text(file.path);\n';
      final (document, actions) = await openAt(text, 'f(File');
      final outcome = await choose(actions, 'Organize Imports');
      applyActionEdits(document.editing, outcome.edits);

      // `dart:async` is not used.
      expect(
        document.editing.text,
        "import 'dart:io';\n"
        '\n'
        "import 'package:flutter/widgets.dart';\n"
        '\n'
        'Widget f(File file) => Text(file.path);\n',
      );
    });

    menuTest('nothing that changes analysis_options.yaml', () async {
      const text = 'void main() {\n  final unused = 1;\n}\n';
      final (document, actions) = await openAt(text, 'unused');
      bool isOptions(String title) => title.contains('analysis_options.yaml');
      const at = LspPosition(line: 1, character: 9);
      final offered = await eventually(
        () => analysis.codeActions(page, text, const LspRange(start: at, end: at)),
        (offered) => offered?.any((action) => isOptions(action.title)) ?? false,
      );
      await actions.show();
      final titles = <String>[for (final action in actions.rows) action.title];

      expect(offered?.map((action) => action.title), contains(predicate(isOptions)));
      expect(titles, contains("Ignore 'unused_local_variable' for this line"));
      expect(titles.where(isOptions), isEmpty);
      expect(document.editing.text, text);
    });

    menuTest('the light bulb is gray on the name of a widget, and gone before it', () async {
      const text =
          "import 'package:flutter/widgets.dart';\n"
          "final a = Center(child: Text('b'));\n";
      final (document, actions) = await openAt(text, 'Center');
      expect(await eventually(() async => actions.bulb.value, (bulb) => bulb != null), (
        line: 1,
        isFix: false,
      ));
      await actions.show();
      expect(<String>[for (final row in actions.rows) row.title], contains('Wrap with Padding'));
      actions.dismiss();

      document.editing.selection = const CodeLineSelection.collapsed(index: 1, offset: 2);
      expect(await eventually(() async => actions.bulb.value, (bulb) => bulb == null), isNull);
    });

    menuTest('the light bulb comes after a sleep, with the caret where it was', () async {
      const text = 'void main() {\n  missing();\n}\n';
      final (document, actions) = await openAt(text, 'missing');
      analysis.diagnostics.listen((published) {
        if (published.path == page) document.setDiagnostics(published.diagnostics);
      });
      Future<int?> bulb() =>
          eventually(() async => actions.bulb.value?.line, (line) => line != null);
      expect(await bulb(), 1);

      final caret = document.editing.selection;
      final diagnostics = document.diagnostics.value;
      await analysis.sleep();
      const end = LspPosition(line: 3, character: 0);
      applyTextEdits(document.editing, const <LspTextEdit>[
        LspTextEdit(
          range: LspRange(start: end, end: end),
          newText: 'int a = 1;\n',
        ),
      ]);
      analysis.change(page, document.editing.text);
      await Future<void>.delayed(CodeActionsController.bulbAfter * 2);
      expect(actions.bulb.value, isNull);

      analysis.wake();
      expect(await bulb(), 1);
      expect(document.editing.selection, caret);
      expect(document.diagnostics.value, same(diagnostics));
    });
  }, skip: enabled ? false : 'Runs the real dart language-server; set DART_LSP_TEST=1');

  group('the Code view of a project', () {
    late io.Directory folder;
    late String project;

    /// A copy of the project for [errorsIn].
    late String checked;
    late CodeWorkspace workspace;

    /// Why the tests cannot run; `null` when they can.
    String? unresolved;

    setUpAll(() async {
      folder = io.Directory.systemTemp.createTempSync('dart_rename_test');
      final real = folder.resolveSymbolicLinksSync();
      project = p.join(real, 'project');
      checked = p.join(real, 'checked');
      for (final path in <String>[project, checked]) {
        io.Directory(path).createSync();
        unresolved ??= await createProject(path);
      }
    });
    tearDownAll(() => folder.deleteSync(recursive: true));

    void projectTest(String name, Future<void> Function() run) => test(name, () async {
      if (unresolved case final reason?) return markTestSkipped(reason);
      await run();
    });

    String pathOf(String name) => p.join(project, 'lib', name);

    /// Writes [files], by their names in `lib`, which has nothing else then.
    void writeLib(String project, Map<String, String> files) {
      final lib = io.Directory(p.join(project, 'lib'));
      if (lib.existsSync()) lib.deleteSync(recursive: true);
      for (final MapEntry(key: name, value: text) in files.entries) {
        io.File(p.join(lib.path, name))
          ..createSync(recursive: true)
          ..writeAsStringSync(text);
      }
    }

    /// The Code view of a project with [files], those named in [open] in tabs, the last one in front.
    /// Completes when the server has read the project.
    Future<void> start(Map<String, String> files, {required List<String> open}) async {
      writeLib(project, files);
      analysis = DartAnalysisRepositoryImpl(root: project, environment: environment);
      workspace = CodeWorkspace(
        projectId: 1,
        root: project,
        files: CodeFilesRepositoryImpl(environment: environment),
        state: MemoryCodeViewStateRepository(),
        analysis: analysis,
      );
      addTearDown(workspace.close);
      final analyzed = analysis.analyzed.first;
      workspace
        ..tabs.setMode(CodeViewMode.both)
        ..selected = true;
      for (final name in open) {
        await workspace.tabs.open(pathOf(name));
      }
      await analyzed.timeout(const Duration(minutes: 2));
    }

    CodeDocument tab(String name) =>
        workspace.tabs.tabs.singleWhere((tab) => tab.path == pathOf(name));

    /// The text of every file on disk, by its name in `lib`.
    Map<String, String> onDisk() => <String, String>{
      for (final file in io.Directory(p.join(project, 'lib')).listSync(recursive: true))
        if (file is io.File)
          p.relative(file.path, from: p.join(project, 'lib')): file.readAsStringSync(),
    };

    /// [onDisk], but the open files as their tabs have them.
    Future<Map<String, String>> texts() async => <String, String>{
      for (final name in onDisk().keys) name: await workspace.changes.textOf(pathOf(name)),
    };

    /// The errors of a project with [files], from an analysis of its own.
    Future<String?> errorsIn(Map<String, String> files) async {
      writeLib(checked, files);
      final dart = p.join(p.dirname(flutterExecutableFor(null, which: environment.which)!), 'dart');
      final result = await io.Process.run(
        dart,
        const <String>['analyze', '--no-fatal-warnings'],
        workingDirectory: checked,
        environment: environment.variables,
      );
      return result.exitCode == 0 ? null : '${result.stdout}${result.stderr}';
    }

    /// The project reads [expected], every character of it, and has no errors.
    ///
    /// That is proven by an analysis of its own. The server that saw the project change is asked
    /// after it, seconds after the change, and has to be done and without errors for a second on
    /// end. It does not say which texts it analyzed, so an error that it finds later than that
    /// would be missed here.
    Future<void> expectProject(Map<String, String> expected) async {
      expect(await texts(), expected);
      expect(await errorsIn(expected), isNull);
      final quiet = Stopwatch();
      final errors = await eventually(() async {
        final errors = workspace.filesWithErrors.value;
        if (errors.isEmpty && workspace.analysis!.status.value is DartAnalysis$ReadyState) {
          quiet.start();
        } else {
          quiet
            ..stop()
            ..reset();
        }
        return errors;
      }, (_) => quiet.elapsedMilliseconds >= 1000);
      expect(errors, isEmpty);
      expect(quiet.isRunning, isTrue, reason: 'the server is not done');
    }

    /// Puts the caret where the `|` is in [code], which is in the text of [document] once.
    void caretAt(CodeDocument document, String code) {
      final text = document.editing.codeLines.asString(TextLineBreak.lf);
      final written = code.replaceFirst('|', '');
      expect(written.allMatches(text), hasLength(1), reason: written);
      final above = text.substring(0, text.indexOf(written) + code.indexOf('|')).split('\n');
      document.editing.selection = CodeLineSelection.collapsed(
        index: above.length - 1,
        offset: above.last.length,
      );
    }

    /// Types [text] at the end of [document].
    void typeAtEnd(CodeDocument document, String text) {
      final lines = document.editing.codeLines;
      document.editing
        ..selection = CodeLineSelection.collapsed(
          index: lines.length - 1,
          offset: lines.last.length,
        )
        ..replaceSelection(text);
    }

    /// F2 with the caret at [code] (see [caretAt]) in the tab in front.
    Future<(CodeRenameController, ({CodeRenameNotice? notice, String? message}))> pressF2(
      String code,
    ) async {
      final document = workspace.tabs.active!;
      caretAt(document, code);
      final rename = workspace.analysis!.renameFor(document);
      addTearDown(rename.dispose);
      return (rename, await rename.show());
    }

    /// What F2 at [code] and Enter with [newName] would change.
    Future<RenamePlan> planFor(String code, String newName) async {
      final (rename, said) = await pressF2(code);
      expect(said, (notice: null, message: null));
      expect(rename.open, isTrue);
      final answer = await rename.submit(newName);
      expect((rename.error, answer?.notice), (null, null));
      final path = workspace.tabs.active!.path;
      final plan = await rename.prepare(
        answer!.found!,
        (found) => workspace.planRename(found, caretPath: path),
      );
      return plan!;
    }

    /// Makes the rename of [plan] and returns what is said about it.
    Future<RenameMessage?> make(RenamePlan plan, {bool renameFile = false}) async {
      await workspace.renames.make(
        plan,
        renameFile: renameFile,
        shown: workspace.tabs.active!.path,
      );
      return workspace.renames.message;
    }

    /// ⌘Z in the tab in front, right after a rename of several files.
    Future<void> undo({bool redo = false}) async {
      final document = workspace.tabs.active!;
      final change = redo
          ? workspace.changes.redoable(document)
          : workspace.changes.undoable(document);
      expect(change, isNotNull);
      expect(await workspace.renames.undo(change!, redo: redo, shown: document), isTrue);
    }

    List<(String, int)> placesOf(RenamePlan plan) => <(String, int)>[
      for (final (:path, :places) in plan.files)
        (p.relative(path, from: p.join(project, 'lib')), places),
    ];

    group('F2 renames', () {
      projectTest('a local variable, without a list', () async {
        Map<String, String> files(String name) => <String, String>{
          'sum.dart':
              'int sum(int a, int b) {\n'
              '  final $name = a + b; // total\n'
              "  return $name * '\$$name total'.length;\n"
              '}\n',
        };
        await start(files('total'), open: <String>['sum.dart']);
        final plan = await planFor('final |total =', 'result');

        expect(plan.needsList, isFalse);
        expect(placesOf(plan), <(String, int)>[('sum.dart', 3)]);
        expect(await make(plan), isNull);
        expect(onDisk(), files('result'));
        await expectProject(files('result'));

        // The editor's own step.
        expect(workspace.changes.undoable(tab('sum.dart')), isNull);
        tab('sum.dart').editing.undo();
        await expectProject(files('total'));
      });

      /// A class over four files, one of them a part, one with mixed line breaks.
      Map<String, String> classFiles(String name, String file) => <String, String>{
        '$file.dart':
            "import 'package:flutter/widgets.dart';\n"
            '\n'
            "part 'body.dart';\n"
            '\n'
            '/// The first [$name].\n'
            'class $name extends StatefulWidget {\n'
            '  const $name({super.key});\n'
            '\n'
            '  @override\n'
            '  State<$name> createState() => _${name}State();\n'
            '}\n'
            '\n'
            'class _${name}State extends State<$name> {\n'
            '  @override\n'
            '  Widget build(BuildContext context) => _body(widget);\n'
            '}\n',
        'body.dart':
            "part of '$file.dart';\n"
            '\n'
            "Widget _body($name shown) => Text('Page \${shown.key}');\n",
        'app/home.dart':
            "import '../$file.dart';\r\n"
            '\r\n'
            '$name home() => const $name();\n',
        'main.dart':
            "import 'package:probe/$file.dart';\n\nfinal pages = <$name>[const $name()];\n",
      };

      projectTest('a class, its State, its file and the imports of it', () async {
        await start(classFiles('Page', 'page'), open: <String>['main.dart', 'page.dart']);
        const typed = 'final another = Page();\n';
        typeAtEnd(tab('main.dart'), typed);
        final before = classFiles('Page', 'page')..update('main.dart', (text) => '$text$typed');
        final after = classFiles('Screen', 'screen')
          ..update('main.dart', (text) => '$text${typed.replaceFirst('Page', 'Screen')}');
        await expectProject(before);
        final plan = await planFor('class |Page extends', 'Screen');

        expect(plan.needsList, isTrue);
        expect(plan.fileRename, (from: pathOf('page.dart'), to: pathOf('screen.dart')));
        expect(plan.obstacle, isNull);
        expect(plan.overrides, isFalse);
        expect(placesOf(plan), <(String, int)>[
          ('page.dart', 7),
          ('app/home.dart', 2),
          ('body.dart', 1),
          ('main.dart', 3),
        ]);
        final said = await make(plan, renameFile: true);

        expect(said, isA<RenameDone>());
        final RenameDone(:places, files: count, :unsaved) = said! as RenameDone;
        expect((places, count, unsaved), (13, 4, 1));
        expect(workspace.tabs.active, tab('screen.dart'));
        expect(tab('main.dart').unsaved, isTrue);
        // The file with unsaved edits stays as it is on disk.
        expect(onDisk(), <String, String>{
          ...after,
          'main.dart': classFiles('Page', 'page')['main.dart']!,
        });
        await expectProject(after);

        await undo();
        expect(workspace.tabs.active, tab('page.dart'));
        expect(tab('main.dart').unsaved, isTrue);
        expect(onDisk(), classFiles('Page', 'page'));
        await expectProject(before);

        await undo(redo: true);
        await expectProject(after);
      });

      projectTest('a private field with the parameter made of it', () async {
        Map<String, String> files(String name) => <String, String>{
          'box.dart':
              'class Box {\n'
              '  const Box({required this._$name});\n'
              '\n'
              '  final int _$name;\n'
              '\n'
              '  int get doubled => _$name * 2;\n'
              '}\n',
          'use.dart': "import 'box.dart';\n\nfinal box = Box($name: 1);\n",
        };
        await start(files('size'), open: <String>['box.dart']);
        final plan = await planFor('final int _|size', '_width');

        expect(placesOf(plan), <(String, int)>[('box.dart', 3), ('use.dart', 1)]);
        expect(await make(plan), isA<RenameDone>());
        expect(onDisk(), files('width'));
        await expectProject(files('width'));

        await undo();
        expect(onDisk(), files('size'));
        await expectProject(files('size'));
      });

      projectTest('the class on a constructor without a name', () async {
        Map<String, String> files(String name) => <String, String>{
          'dogs.dart':
              'class $name {\n'
              '  $name(this.age);\n'
              '  $name.old() : this(12);\n'
              '\n'
              '  final int age;\n'
              '}\n',
          'use.dart': "import 'dogs.dart';\n\nfinal dogs = <$name>[$name(1), $name.old()];\n",
        };
        await start(files('Dog'), open: <String>['dogs.dart']);
        final plan = await planFor('  |Dog(this.age)', 'Hound');

        expect(plan.overrides, isFalse);
        expect(await make(plan), isA<RenameDone>());
        await expectProject(files('Hound'));

        await undo();
        await expectProject(files('Dog'));
      });

      projectTest('a field that a pattern names', () async {
        Map<String, String> files(String name, String pattern) => <String, String>{
          'pet.dart':
              'class Pet {\n'
              '  const Pet(this.$name);\n'
              '\n'
              '  final String $name;\n'
              '}\n',
          'tell.dart':
              "import 'pet.dart';\n"
              '\n'
              'String tell(Object pet) => switch (pet) {\n'
              '  Pet($pattern) => title,\n'
              "  _ => '',\n"
              '};\n',
        };
        await start(files('title', ':final title'), open: <String>['pet.dart']);
        final plan = await planFor('final String |title', 'heading');

        expect(await make(plan), isA<RenameDone>());
        // The server's edit as it is: a rename does not format.
        await expectProject(files('heading', 'heading:final title'));

        await undo();
        await expectProject(files('title', ':final title'));
      });

      projectTest('an import prefix', () async {
        Map<String, String> files(String name) => <String, String>{
          'most.dart':
              "import 'dart:math' as $name;\n"
              '\n'
              'int most(int a, int b) => $name.max(a, $name.min(b, 9));\n',
        };
        await start(files('math'), open: <String>['most.dart']);
        final plan = await planFor('=> |math.max', 'numbers');

        expect(plan.needsList, isFalse);
        await make(plan);
        await expectProject(files('numbers'));

        tab('most.dart').editing.undo();
        await expectProject(files('math'));
      });

      projectTest('a method that overrides one of Flutter, over one in the project', () async {
        Map<String, String> files(String name) => <String, String>{
          'base.dart':
              "import 'package:flutter/widgets.dart';\n"
              '\n'
              'abstract class Base extends StatelessWidget {\n'
              '  const Base({super.key});\n'
              '\n'
              '  @override\n'
              "  String $name() => 'Base';\n"
              '}\n',
          'line.dart':
              "import 'package:flutter/widgets.dart';\n"
              "import 'base.dart';\n"
              '\n'
              'class Line extends Base {\n'
              '  const Line({super.key});\n'
              '\n'
              '  @override\n'
              "  String $name() => '\${super.$name()} Line';\n"
              '\n'
              '  @override\n'
              '  Widget build(BuildContext context) => Text($name());\n'
              '}\n',
        };
        await start(files('toStringShort'), open: <String>['line.dart']);
        final plan = await planFor('String |toStringShort', 'describe');

        expect(plan.overrides, isTrue);
        expect(plan.needsList, isTrue);
        expect(plan.superUse, (before: 'toStringShort()', after: 'describe()'));
        expect(placesOf(plan), <(String, int)>[('line.dart', 3), ('base.dart', 1)]);
        expect(await make(plan), isA<RenameDone>());
        await expectProject(files('describe'));

        await undo();
        await expectProject(files('toStringShort'));
      });

      // The server renames the call of Flutter's own `dispose` too. The code has errors then: what
      // the warning is for.
      projectTest('dispose with a warning, and takes it back', () async {
        const files = <String, String>{
          'model.dart':
              "import 'package:flutter/widgets.dart';\n"
              '\n'
              'class Model extends ChangeNotifier {\n'
              '  @override\n'
              '  void dispose() {\n'
              '    super.dispose();\n'
              '  }\n'
              '}\n',
          'use.dart': "import 'model.dart';\n\nvoid end(Model model) => model.dispose();\n",
        };
        await start(files, open: <String>['model.dart']);
        final plan = await planFor('void |dispose()', 'close');

        expect(plan.overrides, isTrue);
        expect(plan.superUse, (before: 'dispose()', after: 'close()'));
        expect(await make(plan), isA<RenameDone>());
        final closed = <String, String>{
          for (final MapEntry(key: name, value: text) in files.entries)
            name: text.replaceAll('dispose', 'close'),
        };
        expect(onDisk(), closed);
        expect(await errorsIn(closed), contains('model.dart'));
        // The server that saw the change finds them too.
        final model = pathOf('model.dart');
        final errors = await eventually(
          () async => workspace.filesWithErrors.value,
          (errors) => errors.contains(model),
        );
        expect(errors, contains(model));

        await undo();
        await expectProject(files);
      });

      projectTest('what was typed right before it, in two files', () async {
        Map<String, String> files(String name) => <String, String>{
          'box.dart': 'class $name {}\n',
          'use.dart': "import 'box.dart';\n\nfinal a = $name();\n",
        };
        Map<String, String> typed(String name) => <String, String>{
          'box.dart': '${files(name)['box.dart']}$name make() => $name();\n',
          'use.dart': '${files(name)['use.dart']}final b = $name();\n',
        };
        await start(files('Box'), open: <String>['use.dart', 'box.dart']);
        typeAtEnd(tab('use.dart'), 'final b = Box();\n');
        typeAtEnd(tab('box.dart'), 'Box make() => Box();\n');
        final plan = await planFor('class |Box', 'Crate');

        expect(placesOf(plan), <(String, int)>[('box.dart', 3), ('use.dart', 2)]);
        expect(plan.obstacle, FileRenameObstacle.unsaved);
        final said = await make(plan, renameFile: true);
        expect((said! as RenameDone).unsaved, 2);
        expect(onDisk(), files('Box'));
        await expectProject(typed('Crate'));

        await undo();
        expect(onDisk(), files('Box'));
        await expectProject(typed('Box'));
      });

      projectTest('and takes it back after the tab of another file was closed', () async {
        await start(classFiles('Page', 'page'), open: <String>['main.dart', 'page.dart']);
        final plan = await planFor('class |Page extends', 'Screen');
        await make(plan, renameFile: true);
        await expectProject(classFiles('Screen', 'screen'));
        expect(workspace.tabs.close(pathOf('main.dart')), isTrue);

        await undo();
        expect(workspace.tabs.tabs, <CodeDocument>[tab('page.dart')]);
        expect(onDisk(), classFiles('Page', 'page'));
        await expectProject(classFiles('Page', 'page'));
      });
    });

    group('F2 refuses', () {
      const text =
          "import 'package:flutter/widgets.dart';\n"
          '\n'
          'class Box extends StatelessWidget {\n'
          '  const Box({required this.size, required this.color, super.key});\n'
          '\n'
          '  final double size;\n'
          '  final Color color;\n'
          '\n'
          '  @override\n'
          '  Widget build(BuildContext context) => SizedBox(width: size);\n'
          '}\n';

      projectTest('a name that cannot be used or is taken, with the reason', () async {
        await start(<String, String>{'box.dart': text}, open: <String>['box.dart']);
        final (rename, said) = await pressF2('final double |size');
        expect(said, (notice: null, message: null));

        expect(await rename.submit('my size'), isNull);
        expect(rename.error, "Field name must not contain ' '.");
        expect(await rename.submit('class'), isNull);
        expect(rename.error, contains('keyword'));
        expect(await rename.submit('color'), isNull);
        expect(rename.error, "Class 'Box' already declares field with name 'color'.");
        expect(rename.open, isTrue);
        expect(await texts(), <String, String>{'box.dart': text});

        // The next name can be used.
        expect((await rename.submit('width'))?.found, isNotNull);
        expect(rename.error, isNull);
      });

      projectTest('a name of Flutter, with the reason', () async {
        await start(<String, String>{'box.dart': text}, open: <String>['box.dart']);
        final (rename, (:notice, :message)) = await pressF2('extends |StatelessWidget');

        expect(rename.open, isFalse);
        expect(notice, isNull);
        expect(message, contains("'StatelessWidget' is defined outside of the project"));
      });
    });

    // The app does not tell the server that it asks before it renames a file (`fileOperations`).
    projectTest('the imports of a file nobody imports are known to be none', () async {
      await start(
        <String, String>{
          'alone.dart': 'class Alone {}\n',
          'box.dart': 'class Box {}\n',
          'use.dart': "import 'box.dart';\n\nfinal a = Box();\n",
        },
        open: <String>['alone.dart'],
      );
      final none = await analysis.importsFor(from: pathOf('alone.dart'), to: pathOf('one.dart'));
      final one = await analysis.importsFor(from: pathOf('box.dart'), to: pathOf('crate.dart'));

      expect(none, isNotNull);
      expect(none!.files, isEmpty);
      expect(one!.files.keys, <String>[pathOf('use.dart')]);
    });

    group('closing labels', () {
      String panel(String name) =>
          "import 'package:flutter/widgets.dart';\n"
          '\n'
          'class $name extends StatelessWidget {\n'
          '  const $name({required this.child, super.key});\n'
          '\n'
          '  final Widget child;\n'
          '\n'
          '  @override\n'
          '  Widget build(BuildContext context) => child;\n'
          '}\n'
          '\n'
          'Widget demo() => $name(\n'
          '  child: Column(\n'
          '    children: <Widget>[\n'
          "      Text('one'),\n"
          '    ],\n'
          '  ),\n'
          '); // end\n';

      /// The labels of [panel] with [above] lines more over it.
      Map<int, String> labels(String name, {int above = 0}) => <int, String>{
        above + 15: '// <Widget>[]',
        above + 16: '// Column',
        above + 17: '// $name',
      };

      /// The labels of the tab [name] once they are [wanted], or what they are after a minute.
      Future<Map<int, String>> shown(String name, Map<int, String> wanted) =>
          eventually(() async => tab(name).labels.value, (labels) => mapEquals(labels, wanted));

      /// The next labels the server publishes for the file [name], as the editor shows them.
      Future<Map<int, String>> published(String name) => analysis.labels
          .firstWhere((labels) => labels.path == pathOf(name))
          .timeout(const Duration(minutes: 1))
          .then((labels) => labelTexts(labels.labels));

      projectTest('come for an open file, after every edit and after a sleep', () async {
        await start(<String, String>{'panel.dart': panel('Panel')}, open: <String>['panel.dart']);
        expect(await shown('panel.dart', labels('Panel')), labels('Panel'));

        // Moved at once, and the same from the server.
        final document = tab('panel.dart');
        caretAt(document, '|import');
        final moved = published('panel.dart');
        document.editing.replaceSelection('// A panel.\n');
        expect(document.labels.value, labels('Panel', above: 1));
        expect(await moved, labels('Panel', above: 1));

        // An edit that leaves them the same: the app relies on being sent them again.
        for (final letter in const <String>['a', 'b', 'c']) {
          caretAt(document, '// |end');
          final again = published('panel.dart');
          document.editing.replaceSelection(letter);
          document.editing.replaceSelection(' ');
          expect(await again, labels('Panel', above: 1), reason: letter);
          document.editing
            ..undo()
            ..undo();
          expect(await published('panel.dart'), labels('Panel', above: 1), reason: 'undo $letter');
        }
        expect(document.labels.value, labels('Panel', above: 1));

        await analysis.sleep();
        caretAt(document, '|// A panel.');
        document.editing.replaceSelection('// The first file.\n');
        expect(document.labels.value, labels('Panel', above: 2));
        final awake = published('panel.dart');
        analysis.wake();
        expect(await awake, labels('Panel', above: 2));
        expect(document.labels.value, labels('Panel', above: 2));
      });

      projectTest('follow a rename that renames the file, and its undo', () async {
        await start(<String, String>{'panel.dart': panel('Panel')}, open: <String>['panel.dart']);
        expect(await shown('panel.dart', labels('Panel')), labels('Panel'));
        final plan = await planFor('class |Panel', 'Board');
        await make(plan, renameFile: true);

        expect(await texts(), <String, String>{'board.dart': panel('Board')});
        expect(await shown('board.dart', labels('Board')), labels('Board'));

        await undo();
        expect(await texts(), <String, String>{'panel.dart': panel('Panel')});
        expect(await shown('panel.dart', labels('Panel')), labels('Panel'));
      });
    });
  }, skip: enabled ? false : 'Runs the real dart language-server; set DART_LSP_TEST=1');

  test('formatting void  main( ){} gives void main() {}', () async {
    const text = 'void  main( ){}\n';
    analysis.open(file, text);
    await ready();

    final edits = await eventually(
      () => analysis.format(file, text),
      (edits) => edits != null && edits.isNotEmpty,
    );
    final editing = CodeLineEditingController(codeLines: CodeLines.fromText(text));
    applyTextEdits(editing, edits!);

    expect(editing.text, 'void main() {}\n');
  }, skip: enabled ? false : 'Runs the real dart language-server; set DART_LSP_TEST=1');

  group('pubspec.yaml', () {
    final pubspec = p.join(root, 'pubspec.yaml');
    const start = 'name: probe\ndependencies:\n  ';

    Future<List<DartCompletion>> complete(String line) async => (await analysis.complete(
      pubspec,
      '$start$line\n',
      LspPosition(line: 2, character: 2 + line.length),
    )).items;

    test('names for flu, the most popular first', () async {
      analysis.open(pubspec, '${start}flu\n');
      await ready();

      final items = await eventually(() => complete('flu'), (items) => items.isNotEmpty);

      expect(items.length, greaterThan(1000));
      final lints = items.firstWhere((item) => item.insertText == 'flutter_lints: ');
      expect(items.indexOf(lints), lessThan(50));
      expect(lints.kind, DartCompletionKind.module);
      expect(lints.edit?.range.start, const LspPosition(line: 2, character: 2));
    });

    // The server has nothing for a word without a colon there: the controller sends one along.
    test('flutter_map typed in full above the other dependencies comes first', () async {
      final document = await CodeDocument.open(
        pubspec,
        files: MemoryCodeFilesRepository(
          files: <String, String>{pubspec: '$start\n  path: ^1.9.0\n'},
        ),
      );
      addTearDown(document.dispose);
      analysis.open(pubspec, document.editing.text);
      await ready();
      final completion = DartCompletionController(document: document, analysis: analysis);
      addTearDown(completion.dispose);
      document.editing.selection = const CodeLineSelection.collapsed(index: 2, offset: 2);

      document.editing.replaceSelection('flutter_map');
      final open = await eventually(() async {
        // The server may not have read its list of packages yet.
        if (!completion.open && !completion.asking) completion.trigger();
        return completion.open;
      }, (open) => open);

      expect(open, isTrue);
      expect(completion.items.first.insertText, 'flutter_map: ');
    });

    // `path` is in this project; the versions of another package are known once it was looked up.
    // The controller asks for a version at most twice without more typing.
    for (final package in const <String>['path', 'get_it']) {
      test('the version of $package opens the list', () async {
        final document = await CodeDocument.open(
          pubspec,
          files: MemoryCodeFilesRepository(files: <String, String>{pubspec: '$start$package:'}),
        );
        addTearDown(document.dispose);
        analysis.open(pubspec, document.editing.text);
        await ready();
        final completion = DartCompletionController(document: document, analysis: analysis);
        addTearDown(completion.dispose);
        document.editing.selection = CodeLineSelection.collapsed(
          index: 2,
          offset: 2 + package.length + 1,
        );

        document.editing.replaceSelection(' ');
        final open = await eventually(() async => completion.open, (open) => open);

        expect(open, isTrue);
        expect(completion.items.single.insertText, matches(RegExp(r'^\^\d+\.\d+\.\d+')));
        expect(completion.items.single.kind, DartCompletionKind.variable);
      });
    }
  }, skip: enabled ? false : 'Runs the real dart language-server; set DART_LSP_TEST=1');

  test('the parameters of a call', () async {
    const text = 'void foo(int first, {String? second}) {}\n\nvoid main() {\n  foo(1, );\n}\n';
    analysis.open(file, text);
    await ready();

    final signature = await eventually(
      () => analysis.signature(file, text, const LspPosition(line: 3, character: 6)),
      (signature) => signature != null,
    );

    expect(signature?.label, 'foo(int first, {String? second})');
    expect(signature?.parameters, hasLength(2));
    expect(signature?.active, 0);
  }, skip: enabled ? false : 'Runs the real dart language-server; set DART_LSP_TEST=1');

  /// The language servers started by this test process.
  Future<List<String>> servers() async {
    final result = await io.Process.run('ps', const <String>['-Ao', 'ppid=,command=']);
    return <String>[
      for (final line in (result.stdout as String).split('\n'))
        if (line.trim().startsWith('${io.pid} ') && line.contains('language-server')) line,
    ];
  }

  test('sleep ends the process, wake reports the same error again', () async {
    final errors = StreamController<void>.broadcast();
    addTearDown(errors.close);
    analysis.diagnostics.listen((diagnostics) {
      if (diagnostics.path == file &&
          diagnostics.diagnostics.any((d) => d.severity == DartSeverity.error)) {
        errors.add(null);
      }
    });

    final first = errors.stream.first;
    analysis.open(file, 'void main() { x; }\n');
    await first.timeout(const Duration(minutes: 1));
    expect(await servers(), hasLength(1));

    await analysis.sleep();
    expect(await servers(), isEmpty);
    expect(analysis.status.value, isA<DartAnalysis$IdleState>());

    final again = errors.stream.first;
    analysis.wake();
    await again.timeout(const Duration(minutes: 1));
    expect(await servers(), hasLength(1));
  }, skip: enabled ? false : 'Runs the real dart language-server; set DART_LSP_TEST=1');
}

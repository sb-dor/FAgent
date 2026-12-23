@Tags(<String>['dart_analysis'])
library;

import 'dart:async';
import 'dart:io' as io;

import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_format.dart';
import 'package:flutter_code_agent/code_view/controller/dart_completion_controller.dart';
import 'package:flutter_code_agent/code_view/controller/pubspec_word.dart';
import 'package:flutter_code_agent/code_view/data/dart_analysis_repository.dart';
import 'package:flutter_code_agent/code_view/models/dart_analysis_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';

/// Opt-in: `DART_LSP_TEST=1 flutter test --tags dart_analysis test/integration/dart_analysis_test.dart`.
///
/// Starts the real `dart language-server` on this repository (a Flutter project) and talks to it
/// about a file that exists only in the editor.
void main() {
  final enabled = io.Platform.environment['DART_LSP_TEST'] == '1';
  final root = io.Directory.current.path;
  final file = p.join(root, 'lib', '_dart_analysis_probe.dart');
  late DartAnalysisRepositoryImpl analysis;

  setUp(() {
    analysis = DartAnalysisRepositoryImpl(
      root: root,
      environment: ShellEnvironment(Map<String, String>.of(io.Platform.environment)),
    );
    addTearDown(analysis.dispose);
  });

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
      (locations) => locations.isNotEmpty,
    );

    expect(locations.single.path, endsWith('framework.dart'));
    expect(p.isWithin(root, locations.single.path), isFalse);
  }, skip: enabled ? false : 'Runs the real dart language-server; set DART_LSP_TEST=1');

  test('references to a local function include its declaration and its call', () async {
    const text = 'void foo() {}\n\nvoid main() {\n  foo();\n}\n';
    analysis.open(file, text);
    await ready();

    final locations = await eventually(
      () => analysis.references(file, text, const LspPosition(line: 3, character: 3)),
      (locations) => locations.length >= 2,
    );

    expect(locations.map((l) => (l.path, l.range.start.line)).toSet(), <(String, int)>{
      (file, 0),
      (file, 3),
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

    test('flutter_map typed in full comes first', () async {
      analysis.open(pubspec, '${start}flutter_map\n');
      await ready();

      final items = await eventually(() => complete('flutter_map'), (items) => items.isNotEmpty);
      final word = PubspecWord(
        line: 2,
        before: '  flutter_map',
        above: const <String>['dependencies:', 'name: probe'],
      );

      expect(word.narrow(items, after: '').first.insertText, 'flutter_map: ');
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

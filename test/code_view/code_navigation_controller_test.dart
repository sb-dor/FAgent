import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_symbol.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_navigation_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_dart_analysis_repository.dart';

void main() {
  const path = '/p/lib/dog.dart';
  const other = '/p/lib/other.dart';
  const pubspec = '/p/pubspec.yaml';
  const source = '''
class Dog {
  const Dog(this.name);
  Dog.named() : name = '';
  factory Dog.parse(String raw) => Dog(raw);
  static Dog read() => Dog('');
  final String name;
}
final dog = Dog('Rex');
''';
  late MemoryDartAnalysisRepository analysis;
  late CodeDocument document;
  late CodeNavigationController navigation;

  /// What was asked, in order.
  late List<String> asked;

  LspRange range(int line, int start, int end) => LspRange(
    start: LspPosition(line: line, character: start),
    end: LspPosition(line: line, character: end),
  );

  LspLocation at(int line, int start, int end, {String path = path}) =>
      LspLocation(path: path, range: range(line, start, end));

  /// The symbols of [source], as the real server gives them.
  final symbols = <DartSymbol>[
    DartSymbol(
      name: 'Dog',
      kind: DartSymbolKind.classLike,
      range: const LspRange(
        start: LspPosition(line: 0, character: 0),
        end: LspPosition(line: 6, character: 1),
      ),
      selectionRange: range(0, 6, 9),
      children: <DartSymbol>[
        DartSymbol(
          name: 'Dog',
          kind: DartSymbolKind.constructor,
          range: range(1, 2, 23),
          selectionRange: range(1, 8, 11),
        ),
        DartSymbol(
          name: 'Dog.named',
          kind: DartSymbolKind.constructor,
          range: range(2, 2, 26),
          selectionRange: range(2, 6, 11),
        ),
        DartSymbol(
          name: 'Dog.parse',
          kind: DartSymbolKind.constructor,
          range: range(3, 2, 44),
          selectionRange: range(3, 14, 19),
        ),
        DartSymbol(
          name: 'read',
          kind: DartSymbolKind.other,
          range: range(4, 2, 31),
          selectionRange: range(4, 13, 17),
        ),
      ],
    ),
    DartSymbol(
      name: 'dog',
      kind: DartSymbolKind.other,
      range: range(7, 6, 22),
      selectionRange: range(7, 6, 9),
    ),
  ];

  Future<void> open(String file, String text) async {
    document = await CodeDocument.open(
      file,
      files: MemoryCodeFilesRepository(files: <String, String>{file: text}),
    );
    addTearDown(document.dispose);
    navigation = CodeNavigationController(document: document, analysis: analysis);
    addTearDown(navigation.dispose);
  }

  /// Every answer: [definition], [references] and [symbols], noted in [asked].
  void answer({
    List<LspLocation> definition = const <LspLocation>[],
    List<LspLocation> references = const <LspLocation>[],
    List<LspLocation> type = const <LspLocation>[],
  }) {
    analysis
      ..onDefinition = (path, text, position) {
        asked.add('definition $position');
        return definition;
      }
      ..onTypeDefinition = (path, text, position) {
        asked.add('type $position');
        return type;
      }
      ..onReferences = (path, text, position) {
        asked.add('references $position');
        return references;
      }
      ..onDocumentSymbols = (path, text) {
        asked.add('symbols');
        return symbols;
      };
  }

  setUp(() async {
    asked = <String>[];
    analysis = MemoryDartAnalysisRepository();
    await open(path, source);
  });

  /// `dog` in `final dog`, and `Dog` in `class Dog`.
  const variable = LspPosition(line: 7, character: 7);
  const dogClass = LspPosition(line: 0, character: 7);

  test('a use gives its declaration and never asks for references', () async {
    // Only the symbols tell a use from a declaration whose definition is elsewhere.
    answer(definition: <LspLocation>[at(0, 6, 9)]);

    final jump = await navigation.jumpFrom(const LspPosition(line: 7, character: 13));

    expect(jump?.kind, CodeJumpKind.definitions);
    expect(jump?.name, 'Dog');
    expect(jump?.locations, <LspLocation>[at(0, 6, 9)]);
    expect(jump?.constructors, isNull);
    expect(jump?.alwaysList, isFalse);
    expect(asked, <String>['definition 7:13', 'symbols']);
  });

  test('the declaration of a variable gives its uses, without itself', () async {
    answer(
      definition: <LspLocation>[at(7, 6, 9)],
      references: <LspLocation>[
        at(7, 6, 9),
        at(7, 6, 9, path: other),
        at(2, 4, 7, path: other),
      ],
    );

    final jump = await navigation.jumpFrom(variable);

    expect(jump?.kind, CodeJumpKind.references);
    expect(jump?.name, 'dog');
    expect(jump?.locations, <LspLocation>[at(7, 6, 9, path: other), at(2, 4, 7, path: other)]);
    expect(jump?.constructors, isNull);
    expect(jump?.alwaysList, isFalse);
  });

  test('the declaration of a class leaves out the names of its constructors', () async {
    answer(
      definition: <LspLocation>[at(0, 6, 9)],
      references: <LspLocation>[
        at(3, 35, 38),
        at(1, 8, 11),
        at(4, 9, 12),
        at(2, 2, 5),
        at(7, 12, 15),
        at(3, 10, 13),
        at(4, 23, 26),
        at(0, 6, 9),
        // The same place as a constructor, in another file.
        at(1, 8, 11, path: other),
      ],
    );

    final jump = await navigation.jumpFrom(dogClass);

    expect(jump?.kind, CodeJumpKind.references);
    expect(jump?.name, 'Dog');
    expect(jump?.locations, <LspLocation>[
      at(3, 35, 38),
      at(4, 9, 12),
      at(7, 12, 15),
      at(4, 23, 26),
      at(1, 8, 11, path: other),
    ]);
    expect(jump?.constructors, <String>{'named', 'parse'});
  });

  test('a value of an enum is not a class', () async {
    await open(path, 'enum E { a }\n');
    answer(definition: <LspLocation>[at(0, 9, 10)]);
    analysis.onDocumentSymbols = (path, text) => <DartSymbol>[
      DartSymbol(
        name: 'E',
        kind: DartSymbolKind.classLike,
        range: range(0, 0, 12),
        selectionRange: range(0, 5, 6),
        // The server gives a value the kind of its enum.
        children: <DartSymbol>[
          DartSymbol(
            name: 'a',
            kind: DartSymbolKind.classLike,
            range: range(0, 9, 10),
            selectionRange: range(0, 9, 10),
          ),
        ],
      ),
    ];

    final jump = await navigation.jumpFrom(const LspPosition(line: 0, character: 9));

    expect(jump?.kind, CodeJumpKind.references);
    expect(jump?.constructors, isNull);
  });

  group('a declaration whose definition is elsewhere:', () {
    const enums = '''
enum Plain { one, two }
enum Named { three.make(1); const Named.make(int n); }
class Dog { Dog(int age); void run() {} }
extension on Dog {}
''';

    DartSymbol symbol(
      String name,
      DartSymbolKind kind,
      LspRange selection, [
      List<DartSymbol> children = const <DartSymbol>[],
    ]) => DartSymbol(
      name: name,
      kind: kind,
      range: selection,
      selectionRange: selection,
      children: children,
    );

    /// As the real server gives them: a value of an enum has the enum's kind, and the name of an
    /// extension without one is the class it is on.
    final enumSymbols = <DartSymbol>[
      symbol('Plain', DartSymbolKind.classLike, range(0, 5, 10), <DartSymbol>[
        symbol('one', DartSymbolKind.classLike, range(0, 13, 16)),
        symbol('two', DartSymbolKind.classLike, range(0, 18, 21)),
      ]),
      symbol('Named', DartSymbolKind.classLike, range(1, 5, 10), <DartSymbol>[
        symbol('three', DartSymbolKind.classLike, range(1, 13, 18)),
        symbol('Named.make', DartSymbolKind.constructor, range(1, 40, 44)),
      ]),
      symbol('Dog', DartSymbolKind.classLike, range(2, 6, 9), <DartSymbol>[
        symbol('Dog', DartSymbolKind.constructor, range(2, 12, 15)),
        symbol('run', DartSymbolKind.other, range(2, 31, 34)),
      ]),
      symbol('extension on Dog', DartSymbolKind.classLike, range(3, 13, 16)),
    ];

    setUp(() => open(path, enums));

    void answerEnum(List<LspLocation> definition, {List<LspLocation> references = const []}) {
      answer(definition: definition, references: references);
      analysis.onDocumentSymbols = (path, text) {
        asked.add('symbols');
        return enumSymbols;
      };
    }

    for (final (name, position, definition, declared)
        in <(String, LspPosition, LspLocation, LspRange)>[
          (
            'a value, whose definition is the enum',
            const LspPosition(line: 0, character: 14),
            at(0, 5, 10),
            range(0, 13, 16),
          ),
          (
            'a value with arguments, whose definition is the constructor',
            const LspPosition(line: 1, character: 13),
            at(1, 40, 44),
            range(1, 13, 18),
          ),
        ]) {
      test('$name, gives its uses without itself', () async {
        final use = at(4, 2, 5, path: other);
        answerEnum(
          <LspLocation>[definition],
          references: <LspLocation>[
            use,
            LspLocation(path: path, range: declared),
          ],
        );

        final jump = await navigation.jumpFrom(position);

        expect(jump?.kind, CodeJumpKind.references);
        expect(jump?.locations, <LspLocation>[use]);
        expect(jump?.constructors, isNull);
        expect(asked, <String>['definition $position', 'symbols', 'references $position']);
      });
    }

    for (final (name, position) in const <(String, LspPosition)>[
      ('the name of a constructor', LspPosition(line: 2, character: 12)),
      ('the class of an extension without a name', LspPosition(line: 3, character: 14)),
    ]) {
      test('$name goes to the class', () async {
        answerEnum(<LspLocation>[at(2, 6, 9)]);

        final jump = await navigation.jumpFrom(position);

        expect(jump?.kind, CodeJumpKind.definitions);
        expect(jump?.locations, <LspLocation>[at(2, 6, 9)]);
        expect(asked, <String>['definition $position', 'symbols']);
      });
    }

    test('a definition in another file asks for no symbols', () async {
      answerEnum(<LspLocation>[at(0, 5, 10, path: other)]);

      final jump = await navigation.jumpFrom(const LspPosition(line: 0, character: 14));

      expect(jump?.kind, CodeJumpKind.definitions);
      expect(asked, <String>['definition 0:14']);
    });
  });

  group('without a definition', () {
    const loop = 'void f() { for (final item in items) { item; } }\n';
    const item = LspPosition(line: 0, character: 23);

    test('a name that is one of its references is the declaration', () async {
      await open(path, loop);
      answer(references: <LspLocation>[at(0, 39, 43), at(0, 22, 26)]);

      final jump = await navigation.jumpFrom(item);

      expect(jump?.kind, CodeJumpKind.references);
      expect(jump?.name, 'item');
      expect(jump?.locations, <LspLocation>[at(0, 39, 43)]);
      expect(asked.where((asked) => asked.startsWith('references')), hasLength(1));
    });

    test('a name that is none of them has no definition', () async {
      await open(path, loop);
      answer(
        references: <LspLocation>[
          at(0, 39, 43),
          at(0, 22, 26, path: other),
        ],
      );

      final jump = await navigation.jumpFrom(item);

      expect(jump?.kind, CodeJumpKind.definitions);
      expect(jump?.locations, isEmpty);
    });

    test('a keyword asks for no references: the server searches for its declaration', () async {
      await open(path, loop);
      answer(references: <LspLocation>[at(0, 5, 6)]);

      final jump = await navigation.jumpFrom(const LspPosition(line: 0, character: 1));

      expect(jump?.locations, isEmpty);
      expect(asked, <String>['definition 0:1']);
    });

    test('pubspec.yaml asks for no references', () async {
      await open(pubspec, 'name: p\n');
      answer(references: <LspLocation>[at(0, 0, 4, path: pubspec)]);

      final jump = await navigation.jumpFrom(const LspPosition(line: 0, character: 1));

      expect(jump?.kind, CodeJumpKind.definitions);
      expect(jump?.locations, isEmpty);
      expect(asked, <String>['definition 0:1']);
    });
  });

  test('a definition at the same range of another file is a use', () async {
    answer(definition: <LspLocation>[at(7, 6, 9, path: other)]);

    final jump = await navigation.jumpFrom(variable);

    expect(jump?.kind, CodeJumpKind.definitions);
    expect(jump?.locations, <LspLocation>[at(7, 6, 9, path: other)]);
    expect(asked, <String>['definition 7:7']);
  });

  test('the caret right after a name is on the name', () async {
    answer(definition: <LspLocation>[at(0, 6, 9)], references: <LspLocation>[at(7, 12, 15)]);
    document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 9);

    final jump = await navigation.jumpFromCaret();

    expect(jump?.kind, CodeJumpKind.references);
    expect(jump?.name, 'Dog');
    expect(asked.first, 'definition 0:9');
  });

  test('toType asks only for the type definition', () async {
    answer(type: <LspLocation>[at(0, 6, 9)]);

    final jump = await navigation.jumpFrom(variable, toType: true);

    expect(jump?.kind, CodeJumpKind.typeDefinitions);
    expect(jump?.name, 'dog');
    expect(jump?.locations, <LspLocation>[at(0, 6, 9)]);
    expect(asked, <String>['type 7:7']);
  });

  test('pubspec.yaml asks only for the definition, even on a declaration', () async {
    await open(pubspec, 'name: p\n');
    answer(definition: <LspLocation>[at(0, 0, 4, path: pubspec)]);
    const name = LspPosition(line: 0, character: 1);

    for (final toType in const <bool>[false, true]) {
      final jump = await navigation.jumpFrom(name, toType: toType);
      expect(jump?.kind, CodeJumpKind.definitions);
      expect(jump?.locations, <LspLocation>[at(0, 0, 4, path: pubspec)]);
    }
    expect(asked, <String>['definition 0:1', 'definition 0:1']);
  });

  test('⇧F12 gives every reference, the declaration included, always as a list', () async {
    answer(references: <LspLocation>[at(0, 6, 9)]);
    document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 7);

    final jump = await navigation.referencesAtCaret();

    expect(jump?.kind, CodeJumpKind.references);
    expect(jump?.name, 'Dog');
    expect(jump?.locations, <LspLocation>[at(0, 6, 9)]);
    expect(jump?.constructors, isNull);
    expect(jump?.alwaysList, isTrue);
    expect(asked, <String>['references 0:7']);
  });

  test('a name below a folded block is read from its own line', () async {
    document.editing.collapseChunk(0, 6);
    answer(definition: <LspLocation>[at(0, 6, 9)]);

    expect((await navigation.jumpFrom(variable))?.name, 'dog');
  });

  test('a position the text no longer has gives null', () async {
    answer();

    expect(await navigation.jumpFrom(const LspPosition(line: 40, character: 3)), isNull);
    expect(asked, isEmpty);
  });

  group('the link', () {
    test('is the name at the position, told once for two moves within it', () {
      var told = 0;
      navigation.link.addListener(() => told++);

      navigation
        ..linkAt(const LspPosition(line: 7, character: 6))
        ..linkAt(const LspPosition(line: 7, character: 8));

      expect(navigation.link.value, range(7, 6, 9));
      expect(told, 1);
    });

    test('is gone over a space, a keyword and no text', () {
      for (final position in const <LspPosition?>[
        LspPosition(line: 7, character: 5),
        LspPosition(line: 7, character: 1),
        null,
      ]) {
        navigation.linkAt(variable);
        expect(navigation.link.value, isNotNull);

        navigation.linkAt(position);

        expect(navigation.link.value, isNull);
      }
    });

    test('an edit clears it, and the next one is of the new text', () {
      navigation.linkAt(variable);
      document.editing.selection = const CodeLineSelection.collapsed(index: 7, offset: 0);

      document.editing.replaceSelection('  ');

      expect(navigation.link.value, isNull);
      navigation.linkAt(const LspPosition(line: 7, character: 8));
      expect(navigation.link.value, range(7, 8, 11));
    });

    test('a caret move leaves it', () {
      navigation.linkAt(variable);

      document.editing.selection = const CodeLineSelection.collapsed(index: 3, offset: 1);

      expect(navigation.link.value, range(7, 6, 9));
    });

    test('is of the document line below a folded block', () {
      document.editing.collapseChunk(0, 6);

      navigation.linkAt(variable);

      expect(navigation.link.value, range(7, 6, 9));
    });

    test('never asks the server', () async {
      answer();

      navigation.linkAt(variable);
      await pumpEventQueue();

      expect(asked, isEmpty);
    });

    test('pubspec.yaml has none', () async {
      await open(pubspec, 'name: p\n');

      navigation.linkAt(const LspPosition(line: 0, character: 1));

      expect(navigation.link.value, isNull);
    });
  });

  test('a search that throws does not stay behind', () {
    fakeAsync((async) {
      final answer = Completer<List<LspLocation>>();
      analysis.onDefinition = (path, text, position) => answer.future;
      Object? thrown;
      navigation
          .jumpFrom(variable)
          .then<void>((_) {}, onError: (Object error) => thrown = error)
          .ignore();
      async.elapse(CodeNavigationController.searchDelay);
      expect(navigation.searching.value, isTrue);

      answer.completeError(StateError('bug'));
      async.flushMicrotasks();

      expect(thrown, isStateError);
      expect(navigation.searching.value, isFalse);
    });
  });

  group('a stale answer gives null:', () {
    final changes = <String, void Function()>{
      'an edit': () => document.editing.replaceSelection('x'),
      'a caret move': () =>
          document.editing.selection = const CodeLineSelection.collapsed(index: 3, offset: 1),
      'a newer click': () =>
          navigation.jumpFrom(const LspPosition(line: 7, character: 13)).ignore(),
    };
    for (final MapEntry(key: change, value: make) in changes.entries) {
      test('$change before the definition; nothing more is asked', () async {
        answer();
        final definition = Completer<List<LspLocation>>();
        analysis.onDefinition = (path, text, position) => definition.future;
        final jump = navigation.jumpFrom(dogClass);
        await pumpEventQueue();

        analysis.onDefinition = null;
        make();
        definition.complete(<LspLocation>[at(0, 6, 9)]);

        expect(await jump, isNull);
        // The newer click has questions of its own.
        expect(asked.where((asked) => asked != 'references 7:13'), isEmpty);
      });

      test('$change before the references', () async {
        answer(definition: <LspLocation>[at(0, 6, 9)]);
        final references = Completer<List<LspLocation>>();
        analysis.onReferences = (path, text, position) => references.future;
        final jump = navigation.jumpFrom(dogClass);
        await pumpEventQueue();

        analysis.onDefinition = null;
        asked.clear();
        make();
        references.complete(<LspLocation>[at(7, 12, 15)]);

        expect(await jump, isNull);
        expect(asked, isEmpty);
      });

      test('$change before the symbols', () async {
        answer(definition: <LspLocation>[at(0, 6, 9)]);
        final answered = Completer<List<DartSymbol>>();
        analysis.onDocumentSymbols = (path, text) => answered.future;
        final jump = navigation.jumpFrom(dogClass);
        await pumpEventQueue();

        analysis.onDefinition = null;
        make();
        answered.complete(symbols);

        expect(await jump, isNull);
      });

      test('$change before the type definition', () async {
        final type = Completer<List<LspLocation>>();
        analysis.onTypeDefinition = (path, text, position) => type.future;
        final jump = navigation.jumpFrom(variable, toType: true);
        await pumpEventQueue();

        make();
        type.complete(<LspLocation>[at(0, 6, 9)]);

        expect(await jump, isNull);
      });
    }
  });
}

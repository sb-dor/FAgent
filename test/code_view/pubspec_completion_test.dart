import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_format.dart';
import 'package:flutter_code_agent/code_view/controller/dart_completion_controller.dart';
import 'package:flutter_code_agent/code_view/models/dart_analysis_status.dart';
import 'package:flutter_code_agent/snippets/models/snippet_library.dart';
import 'package:flutter_code_agent/snippets/models/snippet_template.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_dart_analysis_repository.dart';
import '../support/memory_snippets_repository.dart';

void main() {
  const path = '/p/pubspec.yaml';
  const start = 'name: x\ndependencies:\n  ';

  /// The entry of a package or another key, as the server sends it (Dart 3.14.2): with a colon, a
  /// [rank] by popularity, and for a package something to resolve. The controller finds the range.
  DartCompletion name(String name, {int rank = 0}) => DartCompletion(
    label: '$name: ',
    kind: DartCompletionKind.module,
    filterText: '$name:',
    insertText: '$name: ',
    sortText: '${-rank}',
    data: <String, Object?>{'packageName': name},
  );

  /// The entry of a version or another value.
  DartCompletion value(String value) => DartCompletion(
    label: value,
    kind: DartCompletionKind.variable,
    insertText: value,
    sortText: '8999',
  );

  final names = <DartCompletion>[
    name('flutter_bloc', rank: 9982),
    name('sqflite', rank: 9700),
    name('flutter_lints', rank: 713),
    name('fluent_ui', rank: 1000),
  ];

  late MemoryDartAnalysisRepository analysis;
  late CodeDocument document;
  late DartCompletionController completion;

  /// The requests not answered yet, the oldest first.
  late List<Completer<List<DartCompletion>>> waiting;

  /// The requests about the word before the caret, in order.
  late List<LspPosition> positions;

  /// The packages pub.dev has, and those the server was told to look up, in order. The server
  /// knows no version of another one, except of those the project has already.
  late List<String> packages;
  late List<String> lookups;

  /// How often the entries at the end of a key were asked for.
  late int nameRequests;

  /// Ends the running look-up.
  late Completer<void> lookup;

  setUp(() {
    waiting = <Completer<List<DartCompletion>>>[];
    positions = <LspPosition>[];
    packages = <String>[];
    lookups = <String>[];
    nameRequests = 0;
    analysis = MemoryDartAnalysisRepository(
      onComplete: (path, text, position) {
        if (position.character != document.editing.selection.extentOffset) {
          nameRequests++;
          return <DartCompletion>[for (final package in packages) name(package)];
        }
        positions.add(position);
        final answer = Completer<List<DartCompletion>>();
        waiting.add(answer);
        return answer.future;
      },
      onResolve: (item) async {
        lookups.add(item.label);
        await lookup.future;
        return item;
      },
    );
  });

  /// Runs [body] on a fake clock with the caret at the `‸` of [text], or at its end.
  void testPubspec(
    String description,
    void Function(FakeAsync async) body, {
    String text = start,
  }) => test(description, () {
    fakeAsync((async) {
      lookup = Completer<void>();
      final before = text.split('‸').first.split('\n');
      CodeDocument.open(
        path,
        files: MemoryCodeFilesRepository(files: <String, String>{path: text.replaceAll('‸', '')}),
      ).then((opened) => document = opened).ignore();
      async.flushMicrotasks();
      completion = DartCompletionController(
        document: document,
        analysis: analysis,
        snippets: MemorySnippetsRepository(
          SnippetLibrary(
            builtin: const <SnippetTemplate>[
              SnippetTemplate(prefixes: <String>['flex'], description: 'Flex', body: 'Flex()'),
            ],
          ),
        ),
      );
      document.editing.selection = CodeLineSelection.collapsed(
        index: before.length - 1,
        offset: before.last.length,
      );
      body(async);
      completion.dispose();
      document.dispose();
      expect(async.pendingTimers, isEmpty);
    });
  });

  /// The number of requests about the word before the caret.
  int asked() => positions.length;

  List<String> labels() => <String>[for (final item in completion.items) item.label];

  String line() => document.editing.codeLines[document.editing.selection.extentIndex].text;

  void type(String text) => document.editing.replaceSelection(text);

  void wait(FakeAsync async, int milliseconds) =>
      async.elapse(Duration(milliseconds: milliseconds));

  /// Types [text] a letter at a time, with a pause after each.
  void typeSlowly(FakeAsync async, String text) {
    for (final letter in text.split('')) {
      type(letter);
      wait(async, 100);
    }
  }

  void answer(FakeAsync async, List<DartCompletion> items) {
    waiting.removeAt(0).complete(items);
    async.flushMicrotasks();
  }

  void accept(FakeAsync async) {
    completion.accept().ignore();
    async.flushMicrotasks();
  }

  void moveCaret(int by) {
    final CodeLineSelection(:extentIndex, :extentOffset) = document.editing.selection;
    document.editing.selection = CodeLineSelection.collapsed(
      index: extentIndex,
      offset: extentOffset + by,
    );
  }

  group('a package name', () {
    testPubspec('is asked for once, at its second letter, and narrowed here', (async) {
      typeSlowly(async, 'f');
      expect(asked(), 0);

      typeSlowly(async, 'l');
      expect(asked(), 1);
      answer(async, names);
      expect(labels(), <String>['flutter_bloc: ', 'flutter_lints: ', 'fluent_ui: ', 'sqflite: ']);

      typeSlowly(async, 'u');
      expect(labels(), <String>['flutter_bloc: ', 'flutter_lints: ', 'fluent_ui: ']);
      typeSlowly(async, 'tter_l');
      expect(labels(), <String>['flutter_lints: ']);
      expect(asked(), 1);
    });

    testPubspec('typed in full is first, before more popular ones that begin with it', (async) {
      typeSlowly(async, 'flutter_map');
      answer(async, <DartCompletion>[
        name('flutter_map_marker_popup', rank: 9000),
        name('flutter_map_animations', rank: 8000),
        name('flutter_map', rank: 7000),
      ]);
      expect(labels(), <String>[
        'flutter_map: ',
        'flutter_map_marker_popup: ',
        'flutter_map_animations: ',
      ]);

      accept(async);
      expect(line(), '  flutter_map: ');
    });

    testPubspec('is no file of a list: that is found by its beginning only', (async) {
      typeSlowly(async, 'lo');
      answer(async, <DartCompletion>[value('old_logo.png'), value('logo.png')]);
      expect(labels(), <String>['logo.png']);
    }, text: 'flutter:\n  assets:\n    - ');

    testPubspec('that has its colon already and is finished has no list', (async) {
      typeSlowly(async, 'ift');
      answer(async, <DartCompletion>[name('drift_dev'), name('drift')]);
      expect(completion.open, isFalse);

      document.editing.deleteBackward();
      expect(labels(), <String>['drift_dev: ', 'drift: ']);
    }, text: '${start}dr‸: ^1.0.0\n');

    testPubspec('keeps an answer that comes after more was typed', (async) {
      typeSlowly(async, 'flu');
      expect(asked(), 1);

      answer(async, names);
      expect(labels(), <String>['flutter_bloc: ', 'flutter_lints: ', 'fluent_ui: ']);
      wait(async, 5000);
      expect(asked(), 1);
    });

    testPubspec('typed fast is asked for as it is at the pause', (async) {
      for (final letter in const <String>['f', 'l', 'u']) {
        type(letter);
        wait(async, 30);
      }
      wait(async, 50);
      expect(positions, const <LspPosition>[LspPosition(line: 2, character: 5)]);
      answer(async, names);

      // The answer has nothing that only begins with `fl`.
      document.editing.deleteBackward();
      expect(completion.open, isFalse);
      wait(async, 50);
      expect(asked(), 2);
    });

    testPubspec('back at one letter the list closes, and a second letter asks again', (async) {
      typeSlowly(async, 'fl');
      answer(async, names);

      document.editing.deleteBackward();
      expect(completion.open, isFalse);
      wait(async, 5000);
      expect(asked(), 1);

      typeSlowly(async, 'o');
      expect(asked(), 2);
      answer(async, <DartCompletion>[name('formz')]);
      expect(labels(), <String>['formz: ']);
    });

    testPubspec('an answer to `fl` is not shown for `fo`', (async) {
      typeSlowly(async, 'fl');
      document.editing.deleteBackward();
      type('o');
      answer(async, <DartCompletion>[name('flutter_form')]);
      expect(completion.open, isFalse);
    });

    testPubspec('narrowed to nothing and back needs no request', (async) {
      typeSlowly(async, 'fl');
      answer(async, names);
      typeSlowly(async, 'xx');
      expect(completion.open, isFalse);

      document.editing.deleteBackward();
      document.editing.deleteBackward();
      expect(labels(), hasLength(4));
      wait(async, 5000);
      expect(asked(), 1);
    });

    testPubspec('nothing found is final: a longer word is not asked for', (async) {
      typeSlowly(async, 'zq');
      answer(async, const <DartCompletion>[]);
      typeSlowly(async, 'xx');
      wait(async, 5000);
      expect(asked(), 1);
    });

    testPubspec('an incomplete answer is asked for again at every pause', (async) {
      analysis.incomplete = true;
      typeSlowly(async, 'fl');
      answer(async, names);
      typeSlowly(async, 'u');
      expect(asked(), 2);
      expect(completion.open, isTrue, reason: 'the entries at hand stay meanwhile');
      answer(async, names);
      typeSlowly(async, 't');
      expect(asked(), 3);
      wait(async, 5000);
      expect(asked(), 3);
    });

    testPubspec('an incomplete answer to a shorter word is asked for again at once', (async) {
      analysis.incomplete = true;
      typeSlowly(async, 'flu');
      expect(asked(), 1);
      answer(async, names);
      expect(asked(), 2);
      answer(async, names);
      wait(async, 5000);
      expect(asked(), 2);
    });

    testPubspec('⌃Space asks at once, also without a letter, and typing on narrows', (async) {
      completion.trigger();
      expect(asked(), 1);
      answer(async, names);
      expect(labels(), hasLength(4));

      typeSlowly(async, 's');
      expect(labels(), <String>['sqflite: ', 'flutter_lints: ']);
      expect(asked(), 1);
    });

    testPubspec('has no snippets', (async) {
      typeSlowly(async, 'fle');
      wait(async, 5000);
      expect(completion.open, isFalse);
      answer(async, const <DartCompletion>[]);
      expect(completion.open, isFalse);
    });

    testPubspec('Esc drops the request on its way, the next letter asks again', (async) {
      typeSlowly(async, 'fl');
      expect(completion.asking, isTrue);
      completion.dismiss();
      answer(async, names);
      expect(completion.open, isFalse);

      typeSlowly(async, 'u');
      expect(asked(), 2);
    });

    testPubspec('in the place of another one keeps its colon and its version', (async) {
      typeSlowly(async, 'fl');
      answer(async, names);
      accept(async);

      expect(line(), '  flutter_bloc: ^1.0.0');
      wait(async, 5000);
      expect(asked(), 1);
    }, text: '$start‸utter: ^1.0.0\n');
  });

  // The server reads no file in which a word without a colon is the first of its keys.
  group('a key without its colon', () {
    /// What was sent of the file, in order.
    List<(String, String?)> sent() => <(String, String?)>[
      for (final (call, _, text) in analysis.calls) (call, text),
    ];

    testPubspec('is asked about with one, and the server gets the text back', (async) {
      typeSlowly(async, 'fl');

      expect(positions.single, const LspPosition(line: 2, character: 4));
      expect(sent(), const <(String, String?)>[
        ('complete', 'name: x\ndependencies:\n  fl:\n  flutter:\n    sdk: flutter\n'),
        ('change', 'name: x\ndependencies:\n  fl\n  flutter:\n    sdk: flutter\n'),
      ]);
      expect(document.editing.text, sent().last.$2);

      answer(async, names);
      accept(async);
      expect(line(), '  flutter_bloc: ');
    }, text: '$start‸\n  flutter:\n    sdk: flutter\n');

    testPubspec('gets it after the whole word, not at the caret', (async) {
      typeSlowly(async, 'fl');

      expect(sent().first, const ('complete', 'name: x\ndependencies:\n  flutter:  \n'));
    }, text: '$start‸utter  \n');

    for (final (description, text, word, asked) in const <(String, String, String, String)>[
      ('that is not begun', '$start‸\n', '', start),
      ('that has one', '$start‸: ^1.0.0\n', 'fl', '${start}fl: ^1.0.0'),
      ('that has one after a space', '$start‸ : ^1.0.0\n', 'fl', '${start}fl : ^1.0.0'),
      (
        'is no entry of a list',
        'flutter:\n  assets:\n    - ‸\n',
        'li',
        'flutter:\n  assets:\n    - li',
      ),
      ('is no version', '${start}drift: ‸\n', '^2', '${start}drift: ^2'),
    ]) {
      testPubspec('$description: the text is sent as it is', (async) {
        type(word);
        completion.trigger();

        expect(sent(), <(String, String?)>[('complete', '$asked\n')]);
      }, text: text);
    }
  });

  group('where nothing can be completed nothing is asked', () {
    for (final place in const <String>[
      // The server offers every package there, to be put after what was typed.
      '  # ',
      '  path: ^1.0.0  # ',
      'dependencies: ',
      '  drift:',
      // Prose.
      'description: ',
      'description: A new ',
      'description: >-\n  ',
      'description: >-\n  A new\n\n    # list\n  ',
      'description: |2- # why\n    A new\n  ',
      'flutter:\n  fonts:\n    - family: >\n        ',
      // The server offers the version of `drift` for all of them.
      'dependencies:\n  drift:\n    ',
      'dependencies:\n  drift:\n    path: ',
      'dependencies:\n  drift:\n# why\n    git:\n      url: ',
      'dev_dependencies:\n  flutter_test:\n    sdk: ',
      'environment:\n  sdk: ',
    ]) {
      testPubspec('after "${place.replaceAll('\n', r'\n')}"', text: 'name: x\n$place', (async) {
        completion.trigger();
        typeSlowly(async, 'flu');
        wait(async, 5000);
        expect(asked(), 0);
        expect(completion.asking, isFalse);
      });
    }

    testPubspec('but it is below a text that ended', text: 'description: >-\n  A new\n', (async) {
      typeSlowly(async, 'de');
      expect(asked(), 1);
    });

    testPubspec('but it is for the version of a package with a host', (async) {
      completion.trigger();
      expect(asked(), 1);
    }, text: 'dependencies:\n  drift:\n    hosted: https://example.com\n    version: ');

    testPubspec('at a key typed with its colon', text: 'name: x\n', (async) {
      type('dependencies:');
      type(' ');
      wait(async, 5000);
      expect(asked(), 0);
    });
  });

  group('a version', () {
    testPubspec('is asked for at once when its package is chosen', (async) {
      typeSlowly(async, 'dr');
      answer(async, <DartCompletion>[name('drift')]);
      accept(async);
      expect(line(), '  drift: ');
      expect(asked(), 2);
      expect(positions.last, const LspPosition(line: 2, character: 9));

      answer(async, <DartCompletion>[value('^2.36.0')]);
      expect(labels(), <String>['^2.36.0']);
      accept(async);
      expect(line(), '  drift: ^2.36.0');
      wait(async, 5000);
      expect(asked(), 2);
      expect(completion.open, isFalse);
    });

    for (final byHand in const <bool>[false, true]) {
      testPubspec('of a package new to the project is looked up, its package '
          '${byHand ? 'typed by hand' : 'chosen'}', (async) {
        packages = <String>['drift_dev', 'drift'];
        typeSlowly(async, 'drift');
        answer(async, <DartCompletion>[name('drift')]);
        if (byHand) {
          typeSlowly(async, ': ');
        } else {
          accept(async);
        }
        expect(line(), '  drift: ');
        expect(lookups, isEmpty);
        answer(async, const <DartCompletion>[]);
        expect(lookups, <String>['drift: ']);

        wait(async, 10000);
        expect(asked(), 2);
        expect(completion.asking, isTrue, reason: 'Esc can still stop it');
        lookup.complete();
        async.flushMicrotasks();
        expect(asked(), 3);
        answer(async, <DartCompletion>[value('^2.36.0')]);
        expect(labels(), <String>['^2.36.0']);
      });
    }

    testPubspec('is looked up once while typing goes on, and comes for what is typed', (async) {
      packages = <String>['drift'];
      typeSlowly(async, ' ');
      answer(async, const <DartCompletion>[]);
      typeSlowly(async, '^2');
      expect(asked(), 1);
      lookup.complete();
      async.flushMicrotasks();

      expect(lookups, hasLength(1));
      expect(positions.last, const LspPosition(line: 2, character: 11));
      answer(async, <DartCompletion>[value('^2.36.0')]);
      expect(labels(), <String>['^2.36.0']);
    }, text: '$start${'drift:'}');

    testPubspec('is not looked up twice in one place', (async) {
      packages = <String>['drift'];
      lookup.complete();
      typeSlowly(async, ' ');
      answer(async, const <DartCompletion>[]);
      expect(asked(), 2);
      answer(async, const <DartCompletion>[]);
      wait(async, 60000);
      expect(asked(), 2);
      expect(lookups, hasLength(1));
      expect(completion.asking, isFalse);
    }, text: '$start${'drift:'}');

    testPubspec('of a package pub.dev does not have is not looked up', (async) {
      packages = <String>['acme_core'];
      typeSlowly(async, ' ');
      answer(async, const <DartCompletion>[]);
      wait(async, 60000);
      expect(lookups, isEmpty);
    }, text: '$start${'acme:'}');

    testPubspec('that was looked up too late is not asked for', (async) {
      packages = <String>['drift'];
      typeSlowly(async, ' ');
      answer(async, const <DartCompletion>[]);
      completion.dismiss();
      lookup.complete();
      wait(async, 60000);
      expect(asked(), 1);
      expect(completion.asking, isFalse);
    }, text: '$start${'drift:'}');

    testPubspec('is asked for when its package was typed by hand', (async) {
      typeSlowly(async, 'drift');
      answer(async, <DartCompletion>[name('drift')]);
      typeSlowly(async, ':');
      expect(completion.open, isFalse);
      expect(asked(), 1);

      typeSlowly(async, ' ');
      expect(asked(), 2);
      answer(async, <DartCompletion>[value('^2.36.0')]);
      expect(labels(), <String>['^2.36.0']);
    });

    testPubspec('stays in the list while it is typed, and Enter replaces all of it', (async) {
      typeSlowly(async, ' ');
      answer(async, <DartCompletion>[value('^2.36.0')]);
      typeSlowly(async, '^2.');
      expect(labels(), <String>['^2.36.0']);
      expect(asked(), 1);

      accept(async);
      expect(line(), '  drift: ^2.36.0');
    }, text: '$start${'drift:'}');

    testPubspec('without its `^` is the exact one the user wants: Enter leaves it', (async) {
      typeSlowly(async, ' ');
      answer(async, <DartCompletion>[value('^2.36.0')]);
      typeSlowly(async, '2.36.0');
      expect(completion.open, isFalse);
    }, text: '$start${'drift:'}');

    testPubspec('begun before the answer came is completed', (async) {
      typeSlowly(async, ' ^2');
      expect(asked(), 1);
      answer(async, <DartCompletion>[value('^2.36.0')]);
      expect(labels(), <String>['^2.36.0']);
    }, text: '$start${'drift:'}');

    group('not known yet', () {
      const text = '${start}drift:';

      testPubspec('is asked for once more after 3 s, and never a third time', text: text, (async) {
        typeSlowly(async, ' ');
        answer(async, const <DartCompletion>[]);
        wait(async, 2999);
        expect(asked(), 1);
        expect(completion.asking, isTrue, reason: 'Esc can still stop it');
        wait(async, 1);
        expect(asked(), 2);

        answer(async, const <DartCompletion>[]);
        wait(async, 60000);
        expect(asked(), 2);
        expect(completion.asking, isFalse);
      });

      testPubspec('comes with the second answer', text: text, (async) {
        typeSlowly(async, ' ');
        answer(async, const <DartCompletion>[]);
        wait(async, 3000);
        answer(async, <DartCompletion>[value('^2.36.0')]);
        expect(labels(), <String>['^2.36.0']);
      });

      for (final (description, change) in <(String, void Function())>[
        ('the caret moved', () => moveCaret(-1)),
        ('Esc was pressed', () => completion.dismiss()),
        ('a new line was begun', () => type('\n')),
        (
          'the file was formatted',
          () {
            applyTextEdits(document.editing, const <LspTextEdit>[
              LspTextEdit(
                range: LspRange(
                  start: LspPosition(line: 0, character: 0),
                  end: LspPosition(line: 0, character: 0),
                ),
                newText: '# new\n',
              ),
            ]);
          },
        ),
        ('the tab was closed', () => completion.dispose()),
      ]) {
        test('is not asked for again when $description', () {
          fakeAsync((async) {
            CodeDocument.open(
              path,
              files: MemoryCodeFilesRepository(files: <String, String>{path: text}),
            ).then((opened) => document = opened).ignore();
            async.flushMicrotasks();
            completion = DartCompletionController(document: document, analysis: analysis);
            document.editing.selection = const CodeLineSelection.collapsed(index: 2, offset: 8);
            typeSlowly(async, ' ');
            answer(async, const <DartCompletion>[]);
            wait(async, 1000);
            change();
            wait(async, 60000);
            expect(asked(), 1);
            expect(async.pendingTimers, isEmpty);
          });
        });
      }

      testPubspec('is asked for once more also while it is typed', text: text, (async) {
        typeSlowly(async, ' ');
        answer(async, const <DartCompletion>[]);
        typeSlowly(async, '^2');
        expect(asked(), 1);

        wait(async, 3000);
        expect(asked(), 2);
        answer(async, <DartCompletion>[value('^2.36.0')]);
        expect(labels(), <String>['^2.36.0']);
      });

      testPubspec('needs no more requests while the rest is typed', text: text, (async) {
        typeSlowly(async, ' ');
        answer(async, const <DartCompletion>[]);
        typeSlowly(async, '^1.2.3');
        wait(async, 3000);
        answer(async, const <DartCompletion>[]);
        typeSlowly(async, '-dev');
        wait(async, 60000);
        expect(asked(), 2);
        expect(nameRequests, 1);

        // A shorter one is another question, but the package is still not known.
        document.editing.deleteBackward();
        document.editing.deleteBackward();
        document.editing.deleteBackward();
        document.editing.deleteBackward();
        document.editing.deleteBackward();
        wait(async, 100);
        expect(asked(), 3);
        answer(async, const <DartCompletion>[]);
        wait(async, 60000);
        expect(asked(), 3);
        expect(nameRequests, 1);
      });
    });
  });

  group('a server that starts', () {
    /// Every request is answered with [items] at once.
    void answerAll(List<DartCompletion> items) => analysis.onComplete = (path, text, position) {
      positions.add(position);
      return items;
    };

    void sleep() {
      analysis.status.value = const DartAnalysisStatus.starting();
      answerAll(const <DartCompletion>[]);
    }

    testPubspec('is asked about the word once it is up', (async) {
      sleep();
      typeSlowly(async, 'flut');
      wait(async, 5000);
      expect(asked(), 1);
      expect(completion.asking, isTrue);

      answerAll(names);
      analysis.status.value = const DartAnalysisStatus.ready();
      async.flushMicrotasks();
      expect(asked(), 2);
      expect(labels(), <String>['flutter_bloc: ', 'flutter_lints: ']);
    });

    testPubspec('is not asked after Esc', (async) {
      sleep();
      typeSlowly(async, 'flut');
      completion.dismiss();
      analysis.status.value = const DartAnalysisStatus.ready();
      wait(async, 5000);
      expect(asked(), 1);
    });
  });
}

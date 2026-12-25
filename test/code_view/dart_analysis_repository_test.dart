import 'dart:async';
import 'dart:io' as io;
import 'dart:math' as math;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_code_agent/_core/dart_analysis/lsp_process.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_closing_label.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_code_action.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_rename.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/code_view/data/dart_analysis_repository.dart';
import 'package:flutter_code_agent/code_view/models/dart_analysis_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:l/l.dart';
import 'package:path/path.dart' as p;

import '../support/scripted_lsp_process.dart';

void main() {
  late io.Directory sdk;
  late String root;
  late String file;
  late List<ScriptedLspProcess> processes;

  /// Whether the scripted server leaves `textDocument/formatting` unanswered.
  var silentFormat = false;

  /// What the scripted server does with a question about a place instead of answering it.
  void Function(ScriptedLspProcess process, Map<String, Object?> message)? onPlace;

  /// While set, the scripted server answers `initialize` or `shutdown` only once it completes.
  Completer<void>? initializeGate;
  Completer<void>? shutdownGate;

  /// The most servers that ran at the same time.
  var mostRunning = 0;

  setUp(() {
    silentFormat = false;
    onPlace = null;
    initializeGate = null;
    shutdownGate = null;
    mostRunning = 0;
    // A fake Flutter SDK whose bin holds `flutter` (found on PATH) and `dart` next to it.
    sdk = io.Directory.systemTemp.createTempSync('fake_sdk');
    io.File(p.join(sdk.path, 'bin', 'flutter')).createSync(recursive: true);
    root = io.Directory.systemTemp.createTempSync('analysis_project').path;
    file = p.join(root, 'lib', 'main.dart');
    processes = <ScriptedLspProcess>[];
    addTearDown(() {
      sdk.deleteSync(recursive: true);
      io.Directory(root).deleteSync(recursive: true);
    });
  });

  ScriptedLspProcess server() => ScriptedLspProcess(
    onMessage: (process, message) async {
      if (!message.containsKey('id')) return;
      switch (message['method']) {
        case 'initialize':
          if (initializeGate case final gate?) await gate.future;
          process.reply(message, <String, Object?>{'capabilities': {}});
        case 'shutdown':
          if (shutdownGate case final gate?) await gate.future;
          process.reply(message, null);
        case 'textDocument/completion':
          process.reply(message, <Object?>[
            <String, Object?>{'label': 'int', 'kind': 7},
          ]);
        case 'textDocument/signatureHelp':
          process.reply(message, <String, Object?>{
            'signatures': <Object?>[
              <String, Object?>{'label': 'f(int a)'},
            ],
          });
        case 'textDocument/hover':
          process.reply(message, <String, Object?>{'contents': 'int'});
        case 'textDocument/documentSymbol':
          process.reply(message, <Object?>[
            <String, Object?>{
              'name': 'Dog',
              'kind': 5,
              'range': <String, Object?>{
                'start': <String, Object?>{'line': 0, 'character': 0},
                'end': <String, Object?>{'line': 0, 'character': 9},
              },
              'selectionRange': <String, Object?>{
                'start': <String, Object?>{'line': 0, 'character': 6},
                'end': <String, Object?>{'line': 0, 'character': 9},
              },
            },
          ]);
        case 'textDocument/definition' ||
            'textDocument/typeDefinition' ||
            'textDocument/references':
          if (onPlace case final instead?) {
            instead(process, message);
            return;
          }
          process.reply(message, <Object?>[
            <String, Object?>{
              'uri': Uri.file(file).toString(),
              'range': <String, Object?>{
                'start': <String, Object?>{'line': 0, 'character': 0},
                'end': <String, Object?>{'line': 0, 'character': 3},
              },
            },
          ]);
        case 'textDocument/prepareRename' ||
            'textDocument/rename' ||
            'workspace/willRenameFiles' ||
            'dart/textDocument/super':
          if (onPlace case final instead?) {
            instead(process, message);
            return;
          }
          process.reply(message, null);
        case 'textDocument/formatting':
          if (!silentFormat) process.reply(message, <Object?>[]);
        case 'textDocument/codeAction' || 'workspace/executeCommand':
          if (onPlace case final instead?) {
            instead(process, message);
            return;
          }
          process.reply(
            message,
            message['method'] == 'textDocument/codeAction'
                ? <Object?>[
                    <String, Object?>{
                      'title': 'Fix',
                      'kind': 'quickfix.x',
                      'edit': <String, Object?>{'documentChanges': <Object?>[]},
                    },
                  ]
                : null,
          );
      }
    },
  );

  LspProcessStarter starter() => (executable, arguments, {workingDirectory, environment}) async {
    expect(executable, p.join(sdk.path, 'bin', 'dart'));
    final process = server();
    processes.add(process);
    mostRunning = math.max(mostRunning, processes.where((process) => process.running).length);
    return process;
  };

  DartAnalysisRepositoryImpl create({String? path}) {
    final repository = DartAnalysisRepositoryImpl(
      root: root,
      environment: ShellEnvironment(<String, String>{'PATH': path ?? p.join(sdk.path, 'bin')}),
      starter: starter(),
    );
    addTearDown(repository.dispose);
    return repository;
  }

  Future<void> settle([int ms = 10]) => Future<void>.delayed(Duration(milliseconds: ms));

  List<String> methods(ScriptedLspProcess process) => <String>[
    for (final message in process.received)
      if (message['method'] case final String method) method,
  ];

  for (final path in <List<String>>[
    <String>['pubspec.yaml'],
    <String>['packages', 'ui', 'pubspec.yaml'],
  ]) {
    test('an open ${path.join('/')} starts the server', () async {
      final pubspec = p.joinAll(<String>[root, ...path]);
      create().open(pubspec, 'name: app');
      await settle();

      final opened = processes.single.received.singleWhere(
        (m) => m['method'] == 'textDocument/didOpen',
      );
      final document = (opened['params']! as Map)['textDocument'] as Map;
      expect(document['uri'], Uri.file(pubspec).toString());
      expect(document['languageId'], 'yaml');
    });
  }

  test('another YAML file starts nothing', () async {
    final repository = create()..open(p.join(root, 'analysis_options.yaml'), 'linter:');
    await settle();

    expect(processes, isEmpty);
    expect(repository.status.value, const DartAnalysisStatus.idle());
  });

  test('the first Dart open starts the server: starting, then ready', () async {
    final repository = create();
    final statuses = <DartAnalysisStatus>[];
    repository.status.addListener(() => statuses.add(repository.status.value));

    repository.open(file, 'void main() {}');
    await settle();

    expect(statuses, <DartAnalysisStatus>[
      const DartAnalysisStatus.starting(),
      const DartAnalysisStatus.ready(),
    ]);
    expect(
      methods(processes.single),
      containsAllInOrder(<String>['initialize', 'initialized', 'textDocument/didOpen']),
    );
  });

  test('a request made the moment it is ready comes after the open files', () async {
    final repository = create();
    void ask() {
      if (repository.status.value is DartAnalysis$ReadyState) {
        repository
            .complete(file, 'void main() {}', const LspPosition(line: 0, character: 0))
            .ignore();
      }
    }

    repository.status.addListener(ask);
    repository.open(file, 'void main() {}');
    await settle(50);

    expect(
      methods(processes.single).where((method) => method.startsWith('textDocument/')),
      <String>['textDocument/didOpen', 'textDocument/completion'],
    );
  });

  test('changes within 300 ms send one didChange with the latest text and version', () async {
    final repository = create()..open(file, 'a');
    await settle();

    repository
      ..change(file, 'ab')
      ..change(file, 'abc');
    await settle(350);

    final changes = processes.single.received.where((m) => m['method'] == 'textDocument/didChange');
    expect(changes, hasLength(1));
    final params = changes.single['params']! as Map<String, Object?>;
    expect((params['textDocument']! as Map)['version'], 2);
    expect((params['contentChanges']! as List).single, <String, Object?>{'text': 'abc'});
  });

  test('complete flushes the pending change before asking', () async {
    final repository = create()..open(file, 'i');
    await settle();
    repository.change(file, 'in');

    final answer = await repository.complete(file, 'in', const LspPosition(line: 0, character: 2));

    expect(answer.items.single.label, 'int');
    expect(answer.incomplete, isFalse);
    final order = methods(processes.single);
    expect(
      order.lastIndexOf('textDocument/didChange'),
      lessThan(order.lastIndexOf('textDocument/completion')),
    );
    await settle(350);
    expect(order.where((m) => m == 'textDocument/didChange'), hasLength(1));
  });

  test('complete sends text that differs from what the server has', () async {
    final repository = create()..open(file, 'i');
    await settle();

    await repository.complete(file, 'int x', const LspPosition(line: 0, character: 5));

    final change = processes.single.received.lastWhere(
      (m) => m['method'] == 'textDocument/didChange',
    );
    expect(((change['params']! as Map)['contentChanges'] as List).single, <String, Object?>{
      'text': 'int x',
    });
  });

  test('signature sends the unsent text first', () async {
    final repository = create()..open(file, 'f');
    await settle();
    repository.change(file, 'f(');

    final signature = await repository.signature(
      file,
      'f(',
      const LspPosition(line: 0, character: 2),
    );

    expect(signature?.label, 'f(int a)');
    final order = methods(processes.single);
    expect(
      order.lastIndexOf('textDocument/didChange'),
      allOf(isNonNegative, lessThan(order.lastIndexOf('textDocument/signatureHelp'))),
    );
  });

  test('diagnostics pass through', () async {
    final repository = create()..open(file, 'x');
    await settle();
    final received = <DartFileDiagnostics>[];
    repository.diagnostics.listen(received.add);

    processes.single.send(<String, Object?>{
      'jsonrpc': '2.0',
      'method': 'textDocument/publishDiagnostics',
      'params': <String, Object?>{'uri': Uri.file(file).toString(), 'diagnostics': <Object?>[]},
    });
    await settle();

    expect(received.single.path, file);
  });

  test('analyzing true and false map to analyzing and ready', () async {
    final repository = create()..open(file, 'x');
    await settle();

    processes.single.send(<String, Object?>{
      'jsonrpc': '2.0',
      'method': r'$/analyzerStatus',
      'params': <String, Object?>{'isAnalyzing': true},
    });
    await settle();
    expect(repository.status.value, const DartAnalysisStatus.analyzing());

    processes.single.send(<String, Object?>{
      'jsonrpc': '2.0',
      'method': r'$/analyzerStatus',
      'params': <String, Object?>{'isAnalyzing': false},
    });
    await settle();
    expect(repository.status.value, const DartAnalysisStatus.ready());
  });

  test('no flutter on PATH is unavailable("dart not found")', () async {
    final repository = create(path: '/nowhere')..open(file, 'x');
    await settle();

    expect(repository.status.value, const DartAnalysisStatus.unavailable(reason: 'dart not found'));
    expect(processes, isEmpty);
    const position = LspPosition(line: 0, character: 1);
    expect((await repository.complete(file, 'x', position)).items, isEmpty);
    expect(await repository.signature(file, 'x', position), isNull);
  });

  test(
    'the server exiting is unavailable; restart starts it again and re-opens the open files',
    () async {
      final repository = create()..open(file, 'void main() {}');
      await settle();

      await processes.single.exit(1);
      await settle();
      expect(repository.status.value, isA<DartAnalysis$UnavailableState>());

      await repository.restart();
      await settle();

      expect(processes, hasLength(2));
      expect(repository.status.value, const DartAnalysisStatus.ready());
      final reopened = processes.last.received.singleWhere(
        (m) => m['method'] == 'textDocument/didOpen',
      );
      expect(((reopened['params']! as Map)['textDocument'] as Map)['text'], 'void main() {}');
    },
  );

  test('close sends didClose and stops tracking the file', () async {
    final repository = create()..open(file, 'x');
    await settle();

    repository
      ..change(file, 'xy')
      ..close(file);
    await settle(350);

    expect(methods(processes.single), contains('textDocument/didClose'));
    expect(methods(processes.single), isNot(contains('textDocument/didChange')));
  });

  test('I1: dispose during a start that hangs stops it at once', () async {
    final hung = ScriptedLspProcess();
    final repository = DartAnalysisRepositoryImpl(
      root: root,
      environment: ShellEnvironment(<String, String>{'PATH': p.join(sdk.path, 'bin')}),
      starter: (executable, arguments, {workingDirectory, environment}) async => hung,
    )..open(file, 'x');
    await settle();
    expect(repository.status.value, const DartAnalysisStatus.starting());

    await repository.dispose().timeout(const Duration(seconds: 2));

    expect(hung.stopped, isTrue);
  });

  test('dispose stops the server', () async {
    final repository = create()..open(file, 'x');
    await settle();

    await repository.dispose();

    expect(processes.single.stopped, isTrue);
    expect(methods(processes.single), containsAllInOrder(<String>['shutdown', 'exit']));
  });

  group('navigation', () {
    const position = LspPosition(line: 0, character: 1);

    test('navigation requests send the unsent text first', () async {
      final repository = create()..open(file, 'i');
      await settle();
      final requests = <String, Future<Object?> Function(String text)>{
        'textDocument/hover': (text) => repository.hover(file, text, position),
        'textDocument/definition': (text) => repository.definition(file, text, position),
        'textDocument/references': (text) => repository.references(file, text, position),
        'textDocument/typeDefinition': (text) => repository.typeDefinition(file, text, position),
        'textDocument/documentSymbol': (text) => repository.documentSymbols(file, text),
        'textDocument/formatting': (text) => repository.format(file, text),
      };
      var count = 0;
      for (final MapEntry(key: method, value: request) in requests.entries) {
        final text = 'int x${count++}';
        repository.change(file, text);

        final answer = await request(text);

        expect(answer, isNotNull, reason: method);
        if (answer is List && method != 'textDocument/formatting') {
          expect(answer, isNotEmpty, reason: method);
        }
        final received = processes.single.received;
        final asked = received.lastIndexWhere((m) => m['method'] == method);
        final changed = received.lastIndexWhere(
          (m) =>
              m['method'] == 'textDocument/didChange' &&
              ((m['params']! as Map)['contentChanges'] as List).single['text'] == text,
        );
        expect(changed, allOf(isNonNegative, lessThan(asked)), reason: method);
      }
    });

    test('navigation requests are empty without a server', () async {
      final repository = create();

      expect(await repository.hover(file, 'x', position), isNull);
      expect(await repository.definition(file, 'x', position), isEmpty);
      expect(await repository.references(file, 'x', position), isEmpty);
      expect(await repository.typeDefinition(file, 'x', position), isEmpty);
      expect(await repository.documentSymbols(file, 'x'), isEmpty);
      expect(await repository.format(file, 'x'), isNull);
    });

    test('type definitions and document symbols are empty while asleep', () async {
      final repository = create()..open(file, 'x');
      await settle();
      await repository.sleep();

      expect(await repository.typeDefinition(file, 'x', position), isEmpty);
      expect(await repository.documentSymbols(file, 'x'), isEmpty);
    });

    group('a search for places', () {
      Map<String, Future<List<LspLocation>?>> searches(DartAnalysisRepositoryImpl repository) =>
          <String, Future<List<LspLocation>?>>{
            'definition': repository.definition(file, 'x', position),
            'typeDefinition': repository.typeDefinition(file, 'x', position),
            'references': repository.references(file, 'x', position),
          };

      test('that finds nothing is empty', () async {
        onPlace = (process, message) => process.reply(message, null);
        final repository = create()..open(file, 'x');
        await settle();

        for (final MapEntry(key: name, value: found) in searches(repository).entries) {
          expect(await found, isEmpty, reason: name);
        }
      });

      test('that fails is null', () async {
        onPlace = (process, message) => process.send(<String, Object?>{
          'jsonrpc': '2.0',
          'id': message['id'],
          'error': <String, Object?>{'code': -32603, 'message': 'Internal error'},
        });
        final repository = create()..open(file, 'x');
        await settle();

        for (final MapEntry(key: name, value: found) in searches(repository).entries) {
          expect(await found, isNull, reason: name);
        }
      });

      test('whose server exits is null', () async {
        onPlace = (process, message) {};
        final repository = create()..open(file, 'x');
        await settle();
        final found = searches(repository);
        await settle();

        await processes.single.exit(1);

        for (final MapEntry(key: name, value: found) in found.entries) {
          expect(await found, isNull, reason: name);
        }
      });

      test('without an answer is null: references after 60 s, the others after 10', () {
        onPlace = (process, message) {};
        fakeAsync((async) {
          final repository = create()..open(file, 'x');
          async.elapse(const Duration(milliseconds: 10));
          final ended = <String, Object?>{};
          for (final MapEntry(key: name, value: found) in searches(repository).entries) {
            found.then((locations) => ended[name] = locations).ignore();
          }

          async.elapse(const Duration(milliseconds: 9900));
          expect(ended, isEmpty);
          async.elapse(const Duration(milliseconds: 200));
          expect(ended, <String, Object?>{'definition': null, 'typeDefinition': null});
          async.elapse(const Duration(milliseconds: 49800));
          expect(ended, hasLength(2));
          async.elapse(const Duration(milliseconds: 200));
          expect(ended, <String, Object?>{
            'definition': null,
            'typeDefinition': null,
            'references': null,
          });
        });
      });
    });

    test('format gives null when the server does not answer in 2 s', () async {
      silentFormat = true;
      final repository = create()..open(file, 'x');
      await settle();
      final watch = Stopwatch()..start();

      expect(await repository.format(file, 'x'), isNull);
      expect(watch.elapsed, greaterThanOrEqualTo(const Duration(seconds: 2)));
    });
  });

  /// The texts the server was told with `didOpen`, by path.
  Map<String, String> opened(ScriptedLspProcess process) => <String, String>{
    for (final message in process.received)
      if (message case {
        'method': 'textDocument/didOpen',
        'params': {'textDocument': {'uri': final String uri, 'text': final String text}},
      })
        Uri.parse(uri).toFilePath(): text,
  };

  group('code actions', () {
    const range = LspRange(
      start: LspPosition(line: 0, character: 0),
      end: LspPosition(line: 0, character: 1),
    );
    const command = DartActionCommand('dart.edit.fixAll', <Object?>[]);

    test('the unsent text is sent first', () async {
      final asks = <String, Future<Object?> Function(DartAnalysisRepositoryImpl, String)>{
        'textDocument/codeAction': (repository, text) => repository.codeActions(file, text, range),
        'workspace/executeCommand': (repository, text) => repository.perform(file, text, command),
      };
      final repository = create()..open(file, 'a');
      await settle();

      for (final MapEntry(key: method, value: ask) in asks.entries) {
        repository.change(file, method);
        final answer = await ask(repository, method);

        expect(answer, isNotNull, reason: method);
        expect(methods(processes.single).reversed.take(2), <String>[
          method,
          'textDocument/didChange',
        ], reason: method);
      }
      expect((await repository.codeActions(file, 'x', range))!.single.title, 'Fix');
    });

    test('both are empty without a server or for a file that is not open', () async {
      final repository = create();

      expect(await repository.codeActions(file, 'x', range), isEmpty);
      expect(await repository.perform(file, 'x', command), (edit: null, message: null));
      expect(processes, isEmpty);

      repository.open(file, 'x');
      await settle();
      final other = p.join(root, 'lib', 'other.dart');
      expect(await repository.codeActions(other, 'x', range), isEmpty);
      expect(await repository.perform(other, 'x', command), (edit: null, message: null));
      expect(methods(processes.single), isNot(contains('textDocument/codeAction')));
    });

    test('both are null on an error', () async {
      onPlace = (process, message) => process.send(<String, Object?>{
        'jsonrpc': '2.0',
        'id': message['id'],
        'error': <String, Object?>{'code': -32603, 'message': 'boom'},
      });
      final repository = create()..open(file, 'x');
      await settle();

      expect(await repository.codeActions(file, 'x', range), isNull);
      expect(await repository.perform(file, 'x', command), isNull);
    });
  });

  group('rename', () {
    const position = LspPosition(line: 0, character: 0);

    /// The file and new text of every `didChange`, and the other requests, in order.
    List<String> told(ScriptedLspProcess process) => <String>[
      for (final message in process.received)
        if (message case {
          'method': 'textDocument/didChange',
          'params': {
            'textDocument': {'uri': final String uri},
            'contentChanges': [{'text': final String text}],
          },
        })
          '${p.basename(uri)}=$text'
        else if (message['method'] case final String method
            when method != 'initialize' &&
                method != 'initialized' &&
                method != 'textDocument/didOpen')
          method,
    ];

    /// The first analysis of [process] begins and, unless it is only [begun], ends.
    void analyze(ScriptedLspProcess process, {bool begun = false}) {
      for (final on in <bool>[true, if (!begun) false]) {
        process.send(<String, Object?>{
          'jsonrpc': '2.0',
          'method': r'$/analyzerStatus',
          'params': <String, Object?>{'isAnalyzing': on},
        });
      }
    }

    /// Two open files with edits that were not sent yet.
    Future<DartAnalysisRepositoryImpl> typed() async {
      final repository = create()
        ..open(file, 'a')
        ..open(p.join(root, 'lib', 'other.dart'), 'b');
      await settle();
      return repository
        ..change(p.join(root, 'lib', 'other.dart'), 'b2')
        ..change(file, 'a2');
    }

    test('rename sends the unsent text of every open file first', () async {
      final repository = await typed();

      await repository.rename(file, 'a3', position, 'x');

      expect(told(processes.single), <String>[
        'other.dart=b2',
        'main.dart=a3',
        'textDocument/rename',
      ]);
      // Nothing is left to send.
      await settle(400);
      expect(told(processes.single), hasLength(3));
    });

    test('so does the search for imports', () async {
      final repository = await typed();
      analyze(processes.single);

      await repository.importsFor(from: file, to: p.join(root, 'lib', 'start.dart'));

      expect(told(processes.single), <String>[
        'other.dart=b2',
        'main.dart=a2',
        'workspace/willRenameFiles',
      ]);
    });

    test('prepareRename sends the text of the file first', () async {
      final repository = create()..open(file, 'a');
      await settle();

      await repository.prepareRename(file, 'a2', position);

      expect(told(processes.single), <String>['main.dart=a2', 'textDocument/prepareRename']);
    });

    test('overridden asks about a file that is not open, after all unsent text', () async {
      final repository = await typed();

      await repository.overridden(p.join(root, 'lib', 'closed.dart'), position);

      expect(told(processes.single), <String>[
        'other.dart=b2',
        'main.dart=a2',
        'dart/textDocument/super',
      ]);
    });

    test('overridden tells no member above from an answer that cannot be read', () async {
      Object? result;
      onPlace = (process, message) => process.reply(message, result);
      final repository = create()..open(file, 'x');
      await settle();

      expect(await repository.overridden(file, position), (place: null));
      result = <String, Object?>{'uri': 'untitled:a'};
      expect(await repository.overridden(file, position), isNull);
      result = <String, Object?>{
        'uri': Uri.file(file).toString(),
        'range': <String, Object?>{
          'start': <String, Object?>{'line': 0, 'character': 0},
          'end': <String, Object?>{'line': 0, 'character': 1},
        },
      };
      expect((await repository.overridden(file, position))!.place!.path, file);
    });

    test('an answer that cannot be read is no answer', () async {
      onPlace = (process, message) => process.reply(message, <String, Object?>{
        'documentChanges': <Object?>[
          <String, Object?>{'kind': 'create', 'uri': Uri.file(file).toString()},
        ],
      });
      final repository = create()..open(file, 'x');
      await settle();

      expect(await repository.prepareRename(file, 'x', position), isNull);
      expect(await repository.rename(file, 'x', position, 'y'), isNull);
    });

    test('without a server there is nothing', () async {
      final repository = create();

      expect(await repository.prepareRename(file, 'x', position), (target: null, message: null));
      expect(await repository.rename(file, 'x', position, 'y'), (edit: null, message: null));
      // Not the same as no imports to correct.
      expect(await repository.importsFor(from: file, to: '${file}2'), isNull);
      // Not the same as no member above.
      expect(await repository.overridden(file, position), isNull);
      expect(processes, isEmpty);
    });

    test('after an error there is no answer', () async {
      onPlace = (process, message) => process.send(<String, Object?>{
        'jsonrpc': '2.0',
        'id': message['id'],
        'error': <String, Object?>{'code': -32603, 'message': 'boom'},
      });
      final repository = create()..open(file, 'x');
      await settle();
      analyze(processes.single);

      expect(await repository.prepareRename(file, 'x', position), isNull);
      expect(await repository.rename(file, 'x', position, 'y'), isNull);
      expect(await repository.importsFor(from: file, to: '${file}2'), isNull);
      expect(await repository.overridden(file, position), isNull);
    });

    // Until then the server knows only some files, and leaves out the imports of the others.
    group('the search for imports waits for the first analysis', () {
      const asked = 'workspace/willRenameFiles';

      Future<DartProjectEdit?> search(DartAnalysisRepositoryImpl repository) =>
          repository.importsFor(from: file, to: '${file}2');

      setUp(() {
        onPlace = (process, message) =>
            process.reply(message, <String, Object?>{'documentChanges': <Object?>[]});
      });

      test('and sends what was typed during it', () async {
        final repository = create()..open(file, 'a');
        await settle();
        final found = search(repository);
        await settle();
        analyze(processes.single, begun: true);
        repository.change(file, 'a2');
        await settle();
        expect(told(processes.single), isEmpty);

        analyze(processes.single);
        expect(await found, isNotNull);
        expect(told(processes.single), <String>['main.dart=a2', asked]);

        // A later analysis is not waited for.
        analyze(processes.single, begun: true);
        await settle();
        expect(await search(repository), isNotNull);
      });

      test('of every server', () async {
        final repository = create()..open(file, 'a');
        await settle();
        analyze(processes.single);
        expect(await search(repository), isNotNull);

        await repository.restart();
        await settle();
        final found = search(repository);
        await settle();
        expect(told(processes.last), isEmpty);
        analyze(processes.last);
        expect(await found, isNotNull);
      });

      test('for 60 s, then the imports are not known', () {
        fakeAsync((async) {
          final repository = create()..open(file, 'x');
          async.elapse(const Duration(milliseconds: 10));
          var ended = false;
          DartProjectEdit? answer;
          search(repository).then((found) {
            ended = true;
            answer = found;
          }).ignore();

          async.elapse(const Duration(milliseconds: 59900));
          expect(ended, isFalse);
          async.elapse(const Duration(milliseconds: 200));
          expect(ended, isTrue);
          expect(answer, isNull);
          expect(told(processes.single), isEmpty);
        });
      });

      test('no longer than the server runs', () async {
        final repository = create()..open(file, 'x');
        await settle();
        final found = search(repository);
        await settle();

        await repository.sleep();
        expect(await found.timeout(const Duration(seconds: 1)), isNull);
        expect(told(processes.single), isNot(contains(asked)));
      });
    });

    group('of a project that changed meanwhile', () {
      /// How many answers are the error -32801.
      late int refused;
      late int code;

      setUp(() {
        code = -32801;
        onPlace = (process, message) => refused-- > 0
            ? process.send(<String, Object?>{
                'jsonrpc': '2.0',
                'id': message['id'],
                'error': <String, Object?>{'code': code, 'message': 'Document was modified'},
              })
            : process.reply(message, <String, Object?>{'documentChanges': <Object?>[]});
      });

      test('is asked for again, with the text by then', () async {
        refused = 2;
        final repository = await typed();
        final answer = repository.rename(file, 'a3', position, 'x');
        await settle(50);
        repository.change(p.join(root, 'lib', 'other.dart'), 'b3');

        expect((await answer)!.edit, isNotNull);
        expect(told(processes.single), <String>[
          'other.dart=b2',
          'main.dart=a3',
          'textDocument/rename',
          'other.dart=b3',
          'textDocument/rename',
          'textDocument/rename',
        ]);
      });

      test('the name, its declaration and what it overrides are asked for again too', () async {
        for (final ask in <Future<Object?> Function(DartAnalysisRepositoryImpl)>[
          (repository) => repository.prepareRename(file, 'a3', position),
          (repository) => repository.definition(file, 'a3', position),
          (repository) => repository.overridden(file, position),
        ]) {
          onPlace = (process, message) => refused-- > 0
              ? process.send(<String, Object?>{
                  'jsonrpc': '2.0',
                  'id': message['id'],
                  'error': <String, Object?>{'code': code, 'message': 'Document was modified'},
                })
              : process.reply(message, null);
          final repository = await typed();
          refused = 2;
          expect(await ask(repository), isNotNull);
          refused = 3;
          expect(await ask(repository), isNull);
          expect(refused, 0);
        }
      });

      test('fails after three times', () async {
        refused = 9;
        final repository = await typed();

        expect(await repository.rename(file, 'a3', position, 'x'), isNull);
        expect(refused, 6);
      });

      test('is not asked for again after another error', () async {
        code = -32603;
        refused = 9;
        final repository = await typed();

        expect(await repository.rename(file, 'a3', position, 'x'), isNull);
        expect(refused, 8);
      });
    });

    test('labels are passed on, except while an edit of their file was not sent', () async {
      final repository = create()..open(file, 'x');
      final received = <DartFileLabels>[];
      var ended = false;
      repository.labels.listen(received.add, onDone: () => ended = true);
      await settle();
      Future<void> publish(String path) async {
        processes.single.send(<String, Object?>{
          'jsonrpc': '2.0',
          'method': 'dart/textDocument/publishClosingLabels',
          'params': <String, Object?>{'uri': Uri.file(path).toString(), 'labels': <Object?>[]},
        });
        await settle();
      }

      await publish(file);
      expect(received, hasLength(1));

      repository.change(file, 'y');
      await publish(file);
      expect(received, hasLength(1), reason: 'their lines are those of the older text');
      final other = p.join(root, 'lib', 'other.dart');
      await publish(other);
      expect(received.last.path, other);

      await settle(400);
      await publish(file);
      expect(received, hasLength(3));

      await repository.dispose();
      expect(ended, isTrue);
    });

    test('dropped labels are passed on when the edit is taken back before it is sent', () async {
      final repository = create()..open(file, 'x');
      final received = <String>[];
      repository.labels.listen((labels) => received.add(labels.labels.single.label));
      await settle();
      Future<void> publish(String label) async {
        processes.single.send(<String, Object?>{
          'jsonrpc': '2.0',
          'method': 'dart/textDocument/publishClosingLabels',
          'params': <String, Object?>{
            'uri': Uri.file(file).toString(),
            'labels': <Object?>[
              <String, Object?>{
                'label': label,
                'range': <String, Object?>{
                  'start': <String, Object?>{'line': 0, 'character': 0},
                  'end': <String, Object?>{'line': 1, 'character': 0},
                },
              },
            ],
          },
        });
        await settle();
      }

      repository.change(file, 'y');
      await publish('Row');
      await publish('Column');
      repository.change(file, 'x');
      expect(received, isEmpty);
      await settle(400);
      expect(received, <String>['Column'], reason: 'the last ones, as nothing is sent');

      // Not again, and not the ones of a text that was replaced or a file that was closed.
      repository.change(file, 'y');
      await publish('Stack');
      await settle(400);
      repository
        ..change(file, 'z')
        ..change(file, 'y');
      await settle(400);
      repository.change(file, 'z');
      await publish('Center');
      repository
        ..close(file)
        ..open(file, 'y')
        ..change(file, 'z')
        ..change(file, 'y');
      await settle(400);
      expect(received, <String>['Column']);
    });
  });

  group('sleep and wake', () {
    test('open while asleep starts nothing; wake starts with the current text', () async {
      final repository = create();
      await repository.sleep();
      repository
        ..open(file, 'a')
        ..change(file, 'ab');
      await settle();
      expect(processes, isEmpty);
      expect(repository.status.value, const DartAnalysisStatus.idle());

      repository.wake();
      await settle(350);

      expect(opened(processes.single), <String, String>{file: 'ab'});
      expect(methods(processes.single), isNot(contains('textDocument/didChange')));
      expect(repository.status.value, const DartAnalysisStatus.ready());
    });

    test('a file changed while asleep reaches the next server, a closed one does not', () async {
      final other = p.join(root, 'lib', 'other.dart');
      final repository = create()
        ..open(file, 'a')
        ..open(other, 'b');
      await settle();
      await repository.sleep();

      repository
        ..change(file, 'by the agent')
        ..close(other);
      await settle(350);
      repository.wake();
      await settle();

      expect(processes, hasLength(2));
      expect(opened(processes.last), <String, String>{file: 'by the agent'});
    });

    test('sleep stops the server', () async {
      final repository = create()..open(file, 'x');
      var ended = false;
      repository.diagnostics.listen((_) {}, onDone: () => ended = true);
      await settle();

      await repository.sleep();
      await settle();

      expect(methods(processes.single), containsAllInOrder(<String>['shutdown', 'exit']));
      expect(processes.single.running, isFalse);
      expect(repository.status.value, const DartAnalysisStatus.idle());
      expect(ended, isFalse);
    });

    test('waking an awake analysis changes nothing', () async {
      final repository = create()..open(file, 'x');
      await settle();

      repository.wake();
      await settle();

      expect(processes.single.running, isTrue);
      expect(opened(processes.single), hasLength(1));
    });

    test('sleep during the start leaves no process', () async {
      initializeGate = Completer<void>();
      final repository = create()..open(file, 'x');
      await settle();
      expect(repository.status.value, const DartAnalysisStatus.starting());

      await repository.sleep().timeout(const Duration(seconds: 2));

      expect(processes.single.running, isFalse);
      expect(repository.status.value, const DartAnalysisStatus.idle());
    });

    test('wake during the stop starts one after the old one exited', () async {
      final gate = shutdownGate = Completer<void>();
      final repository = create()..open(file, 'x');
      await settle();

      final asleep = repository.sleep();
      repository.wake();
      await settle();
      expect(processes, hasLength(1));

      gate.complete();
      await asleep;
      await settle();
      expect(processes, hasLength(2));
      expect(processes.last.running, isTrue);
      expect(mostRunning, 1);
      expect(opened(processes.last), <String, String>{file: 'x'});
    });

    for (final (name, wait) in <(String, bool)>[('up', true), ('starting', false)]) {
      test('sleep, wake, sleep, wake at once while the server is $name ends with one running '
          'process and the file open', () async {
        final repository = create()..open(file, 'x');
        if (wait) await settle();

        repository
          ..sleep().ignore()
          ..wake()
          ..sleep().ignore()
          ..wake();
        await settle(50);

        expect(processes.where((process) => process.running), hasLength(1));
        expect(mostRunning, 1);
        expect(opened(processes.last), <String, String>{file: 'x'});
        expect(repository.status.value, const DartAnalysisStatus.ready());
      });
    }

    test('sleep, wake, sleep at once ends asleep', () async {
      final repository = create()..open(file, 'x');
      await settle();

      repository
        ..sleep().ignore()
        ..wake();
      await repository.sleep();

      expect(processes.where((process) => process.running), isEmpty);
      expect(repository.status.value, const DartAnalysisStatus.idle());
    });

    test('dispose while asleep completes', () async {
      final repository = create()..open(file, 'x');
      await settle();
      await repository.sleep();

      await repository.dispose().timeout(const Duration(seconds: 2));

      expect(processes.single.running, isFalse);
    });

    test('dispose while falling asleep waits for the server to exit', () async {
      final gate = shutdownGate = Completer<void>();
      final repository = create()..open(file, 'x');
      await settle();
      repository
        ..sleep().ignore()
        ..wake();
      var disposed = false;
      final done = repository.dispose().then((_) => disposed = true);
      await settle();
      expect(disposed, isFalse);

      gate.complete();
      await done.timeout(const Duration(seconds: 2));

      expect(processes.single.running, isFalse);
    });

    test('an unavailable analysis stays unavailable after sleep and wake', () async {
      final repository = create()..open(file, 'x');
      await settle();
      await processes.single.exit(1);
      await settle();
      final unavailable = repository.status.value;
      expect(unavailable, isA<DartAnalysis$UnavailableState>());

      await repository.sleep();
      expect(repository.status.value, unavailable);
      repository.wake();
      await settle();

      expect(repository.status.value, unavailable);
      expect(processes, hasLength(1));
    });

    test('a server that crashes while falling asleep is not a failure', () async {
      shutdownGate = Completer<void>();
      final repository = create()..open(file, 'x');
      await settle();

      final asleep = repository.sleep();
      await processes.single.exit(1);
      await asleep;
      expect(repository.status.value, const DartAnalysisStatus.idle());

      repository.wake();
      await settle();
      expect(processes, hasLength(2));
      expect(repository.status.value, const DartAnalysisStatus.ready());
    });

    test('a start that fails while falling asleep is not a failure', () async {
      final spawn = Completer<LspProcess>();
      final repository = DartAnalysisRepositoryImpl(
        root: root,
        environment: ShellEnvironment(<String, String>{'PATH': p.join(sdk.path, 'bin')}),
        starter: (executable, arguments, {workingDirectory, environment}) => spawn.future,
      )..open(file, 'x');
      addTearDown(repository.dispose);

      final asleep = repository.sleep();
      spawn.completeError(const io.ProcessException('dart', <String>[]));
      await asleep;

      expect(repository.status.value, const DartAnalysisStatus.idle());
    });

    test('an unexpected failure of a start is logged, and the next wake starts again', () async {
      final logs = <String>[];
      final subscription = l.listen((message) => logs.add('${message.message}'));
      addTearDown(subscription.cancel);
      final repository = DartAnalysisRepositoryImpl(
        root: root,
        environment: ShellEnvironment(<String, String>{'PATH': p.join(sdk.path, 'bin')}),
        starter: (executable, arguments, {workingDirectory, environment}) async {
          final first = processes.isEmpty;
          final process = server();
          final answer = process.onMessage!;
          process.onMessage = (process, message) {
            if (first && message['method'] == 'textDocument/didOpen') throw StateError('no pipe');
            return answer(process, message);
          };
          processes.add(process);
          return process;
        },
      )..open(file, 'x');
      addTearDown(repository.dispose);
      await settle();

      expect(logs, contains(contains('no pipe')));
      expect(repository.status.value, const DartAnalysisStatus.idle());
      expect(processes.single.running, isFalse);

      repository.wake();
      await settle();
      expect(processes, hasLength(2));
      expect(processes.last.running, isTrue);
      expect(repository.status.value, const DartAnalysisStatus.ready());
      expect(methods(processes.last), contains('textDocument/didOpen'));
    });

    test('restart while the server starts ends with one ready server', () async {
      final repository = create()..open(file, 'x');

      await repository.restart();
      await settle();

      expect(processes.where((process) => process.running), hasLength(1));
      expect(mostRunning, 1);
      expect(repository.status.value, const DartAnalysisStatus.ready());
    });

    test('restart while asleep starts nothing until the next wake', () async {
      final repository = create()..open(file, 'x');
      await settle();
      await processes.single.exit(1);
      await settle();
      await repository.sleep();

      await repository.restart();
      expect(repository.status.value, const DartAnalysisStatus.idle());
      expect(processes, hasLength(1));

      repository.wake();
      await settle();
      expect(processes, hasLength(2));
      expect(repository.status.value, const DartAnalysisStatus.ready());
    });
  });

  test('analyzed tells the files the first analysis reported on, once', () async {
    final other = p.join(root, 'lib', 'other.dart');
    final repository = create()..open(file, 'x');
    final analyzed = <Set<String>>[];
    var ended = false;
    repository.analyzed.listen(analyzed.add, onDone: () => ended = true);
    await settle();

    List<int> publish(String path) => ScriptedLspProcess.frame(<String, Object?>{
      'jsonrpc': '2.0',
      'method': 'textDocument/publishDiagnostics',
      'params': <String, Object?>{'uri': Uri.file(path).toString(), 'diagnostics': <Object?>[]},
    });
    List<int> analyzing({required bool on}) => ScriptedLspProcess.frame(<String, Object?>{
      'jsonrpc': '2.0',
      'method': r'$/analyzerStatus',
      'params': <String, Object?>{'isAnalyzing': on},
    });

    // One chunk, as a fast server writes it.
    processes.single.sendRaw(<int>[
      ...analyzing(on: true),
      ...publish(file),
      ...publish(other),
      ...analyzing(on: false),
    ]);
    await settle();
    expect(analyzed, <Set<String>>[
      <String>{file, other},
    ]);

    processes.single.sendRaw(<int>[
      ...analyzing(on: true),
      ...publish(file),
      ...analyzing(on: false),
    ]);
    await settle();
    expect(analyzed, hasLength(1));

    await repository.restart();
    await settle();
    processes.last.sendRaw(<int>[
      ...analyzing(on: true),
      ...publish(other),
      ...analyzing(on: false),
    ]);
    await settle();
    expect(analyzed, hasLength(2));
    expect(analyzed.last, <String>{other});

    await repository.dispose();
    expect(ended, isTrue);
  });
}

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_code_agent/_core/dart_analysis/dart_analysis_server.dart';
import 'package:flutter_code_agent/_core/dart_analysis/lsp_connection.dart';
import 'package:flutter_code_agent/_core/dart_analysis/lsp_process.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_closing_label.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_code_action.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_symbol.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:l/l.dart';

import '../../support/scripted_lsp_process.dart';

void main() {
  const root = '/work/app';
  const file = '/work/app/lib/main.dart';
  const uri = 'file:///work/app/lib/main.dart';
  late ScriptedLspProcess process;
  late List<(String, List<String>, String?)> starts;

  /// The server answers `initialize`, `shutdown` and whatever [answers] has for a method.
  ScriptedLspProcess server({
    bool answersInitialize = true,
    bool answersShutdown = true,
    Map<String, Object? Function(Map<String, Object?> params)> answers =
        const <String, Object? Function(Map<String, Object?>)>{},
  }) => ScriptedLspProcess(
    onMessage: (process, message) {
      final method = message['method'];
      if (!message.containsKey('id')) return;
      if (method == 'initialize') {
        if (answersInitialize) process.reply(message, <String, Object?>{'capabilities': {}});
      } else if (method == 'shutdown') {
        if (answersShutdown) process.reply(message, null);
      } else if (answers[method] case final answer?) {
        process.reply(
          message,
          answer((message['params'] ?? <String, Object?>{}) as Map<String, Object?>),
        );
      }
    },
  );

  LspProcessStarter starter() => (executable, arguments, {workingDirectory, environment}) async {
    starts.add((executable, arguments, workingDirectory));
    return process;
  };

  Future<DartAnalysisServer> start({Duration initializeTimeout = const Duration(seconds: 30)}) =>
      DartAnalysisServer.start(
        executable: '/sdk/bin/dart',
        root: root,
        environment: const <String, String>{'PATH': '/usr/bin'},
        starter: starter(),
        initializeTimeout: initializeTimeout,
      );

  Map<String, Object?> sent(String method) =>
      process.received.lastWhere((message) => message['method'] == method);

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  setUp(() => starts = <(String, List<String>, String?)>[]);

  test('start sends initialize with snippet and resolve support, then initialized', () async {
    process = server();

    final analysis = await start();
    addTearDown(analysis.dispose);

    final (executable, arguments, workingDirectory) = starts.single;
    expect(executable, '/sdk/bin/dart');
    expect(arguments, <String>[
      'language-server',
      '--protocol=lsp',
      '--client-id=flutter_code_agent',
    ]);
    expect(workingDirectory, root);
    final params = sent('initialize')['params']! as Map<String, Object?>;
    expect(params['rootUri'], 'file:///work/app');
    expect(params['workspaceFolders'], <Object?>[
      <String, Object?>{'uri': 'file:///work/app', 'name': 'app'},
    ]);
    final item =
        ((params['capabilities']! as Map)['textDocument'] as Map)['completion']['completionItem']
            as Map;
    expect(item['snippetSupport'], isTrue);
    expect((item['resolveSupport'] as Map)['properties'], contains('additionalTextEdits'));
    expect(process.received.map((message) => message['method']), contains('initialized'));
  });

  test('start fails and stops the process when initialize does not answer in time', () async {
    process = server(answersInitialize: false);

    await expectLater(
      start(initializeTimeout: const Duration(milliseconds: 20)),
      throwsA(isA<TimeoutException>()),
    );
    expect(process.stopped, isTrue);
  });

  test('open, change and close send the text with versions', () async {
    process = server();
    final analysis = await start();
    addTearDown(analysis.dispose);

    analysis
      ..open(file, 'void main() {}', 1)
      ..change(file, 'void main() { }', 2)
      ..close(file);
    await settle();

    expect(sent('textDocument/didOpen')['params'], <String, Object?>{
      'textDocument': <String, Object?>{
        'uri': uri,
        'languageId': 'dart',
        'version': 1,
        'text': 'void main() {}',
      },
    });
    expect(sent('textDocument/didChange')['params'], <String, Object?>{
      'textDocument': <String, Object?>{'uri': uri, 'version': 2},
      'contentChanges': <Object?>[
        <String, Object?>{'text': 'void main() { }'},
      ],
    });
    expect(sent('textDocument/didClose')['params'], <String, Object?>{
      'textDocument': <String, Object?>{'uri': uri},
    });
  });

  test('open sends the language of the file', () async {
    process = server();
    final analysis = await start();
    addTearDown(analysis.dispose);

    analysis
      ..open('/p/pubspec.yaml', 'name: p', 1)
      ..open('/p/lib/a.dart', '', 1);
    await settle();

    expect(
      <Object?>[
        for (final message in process.received)
          if (message['method'] == 'textDocument/didOpen')
            ((message['params']! as Map)['textDocument'] as Map)['languageId'],
      ],
      <String>['yaml', 'dart'],
    );
  });

  test('signatureHelp is declared, asked at the position and parsed', () async {
    process = server(
      answers: <String, Object? Function(Map<String, Object?>)>{
        'textDocument/signatureHelp': (params) => <String, Object?>{
          'activeParameter': 0,
          'signatures': <Object?>[
            <String, Object?>{'label': 'f(int a)'},
          ],
        },
      },
    );
    final analysis = await start();
    addTearDown(analysis.dispose);

    final signature = await analysis.signature(file, const LspPosition(line: 1, character: 2));

    final capabilities = (sent('initialize')['params']! as Map)['capabilities'] as Map;
    expect((capabilities['textDocument'] as Map).keys, contains('signatureHelp'));
    expect(sent('textDocument/signatureHelp')['params'], <String, Object?>{
      'textDocument': <String, Object?>{'uri': uri},
      'position': <String, Object?>{'line': 1, 'character': 2},
    });
    expect(signature?.label, 'f(int a)');
  });

  group('complete', () {
    const range = <String, Object?>{
      'start': <String, Object?>{'line': 0, 'character': 0},
      'end': <String, Object?>{'line': 0, 'character': 3},
    };

    test(
      'parses a CompletionList: label, kind, detail, snippet, textEdit, additional edits',
      () async {
        process = server(
          answers: <String, Object? Function(Map<String, Object?>)>{
            'textDocument/completion': (params) => <String, Object?>{
              'isIncomplete': false,
              'items': <Object?>[
                <String, Object?>{
                  'label': 'stful',
                  'kind': 15,
                  'detail': 'Insert a StatefulWidget',
                  'insertTextFormat': 2,
                  'textEdit': <String, Object?>{
                    'range': range,
                    'newText': r'class ${1:MyWidget} {}',
                  },
                },
                <String, Object?>{
                  'label': 'Uuid',
                  'kind': 7,
                  'filterText': 'Uuid',
                  'sortText': '001',
                  'additionalTextEdits': <Object?>[
                    <String, Object?>{
                      'range': <String, Object?>{
                        'start': <String, Object?>{'line': 0, 'character': 0},
                        'end': <String, Object?>{'line': 0, 'character': 0},
                      },
                      'newText': "import 'package:uuid/uuid.dart';\n",
                    },
                  ],
                  'data': <String, Object?>{'id': 4},
                },
              ],
            },
          },
        );
        final analysis = await start();
        addTearDown(analysis.dispose);

        final answer = await analysis.complete(file, const LspPosition(line: 0, character: 3));
        final items = answer.items;
        expect(answer.incomplete, isFalse);

        final params = sent('textDocument/completion')['params']! as Map<String, Object?>;
        expect(params['position'], <String, Object?>{'line': 0, 'character': 3});
        expect((params['textDocument']! as Map)['uri'], uri);
        final stful = items.first;
        expect(stful.label, 'stful');
        expect(stful.kind, DartCompletionKind.snippet);
        expect(stful.detail, 'Insert a StatefulWidget');
        expect(stful.isSnippet, isTrue);
        expect(stful.insertText, r'class ${1:MyWidget} {}');
        expect(
          stful.edit,
          const LspTextEdit(
            range: LspRange(
              start: LspPosition(line: 0, character: 0),
              end: LspPosition(line: 0, character: 3),
            ),
            newText: r'class ${1:MyWidget} {}',
          ),
        );
        final uuid = items.last;
        expect(uuid.kind, DartCompletionKind.classType);
        expect(uuid.isSnippet, isFalse);
        expect(uuid.insertText, 'Uuid');
        expect(uuid.sortText, '001');
        expect(uuid.additionalEdits.single.newText, "import 'package:uuid/uuid.dart';\n");
        expect(uuid.data, <String, Object?>{'id': 4});
      },
    );

    test('accepts a plain array', () async {
      process = server(
        answers: <String, Object? Function(Map<String, Object?>)>{
          'textDocument/completion': (params) => <Object?>[
            <String, Object?>{'label': 'int', 'kind': 7},
          ],
        },
      );
      final analysis = await start();
      addTearDown(analysis.dispose);

      final (:items, :incomplete) = await analysis.complete(
        file,
        const LspPosition(line: 0, character: 1),
      );

      expect(items.single.label, 'int');
      expect(items.single.filterText, 'int');
      expect(incomplete, isFalse);
    });

    test('an incomplete CompletionList is marked so', () async {
      process = server(
        answers: <String, Object? Function(Map<String, Object?>)>{
          'textDocument/completion': (params) => <String, Object?>{
            'isIncomplete': true,
            'items': <Object?>[],
          },
        },
      );
      final analysis = await start();
      addTearDown(analysis.dispose);

      final answer = await analysis.complete(file, const LspPosition(line: 0, character: 1));

      expect(answer.incomplete, isTrue);
    });

    test('resolve fills additionalEdits', () async {
      process = server(
        answers: <String, Object? Function(Map<String, Object?>)>{
          'completionItem/resolve': (params) => <String, Object?>{
            ...params,
            'additionalTextEdits': <Object?>[
              <String, Object?>{'range': range, 'newText': 'import x;\n'},
            ],
          },
        },
      );
      final analysis = await start();
      addTearDown(analysis.dispose);

      final resolved = await analysis.resolve(
        const DartCompletion(
          label: 'X',
          kind: DartCompletionKind.classType,
          insertText: 'X',
          data: <String, Object?>{'id': 1},
        ),
      );

      expect((sent('completionItem/resolve')['params']! as Map)['data'], <String, Object?>{
        'id': 1,
      });
      expect(resolved.additionalEdits.single.newText, 'import x;\n');
      expect(resolved.label, 'X');
    });
  });

  test('publishDiagnostics becomes DartFileDiagnostics with severities', () async {
    process = server();
    final analysis = await start();
    addTearDown(analysis.dispose);
    final received = <DartFileDiagnostics>[];
    analysis.diagnostics.listen(received.add);

    process.send(<String, Object?>{
      'jsonrpc': '2.0',
      'method': 'textDocument/publishDiagnostics',
      'params': <String, Object?>{
        'uri': uri,
        'diagnostics': <Object?>[
          for (final (severity, code) in <(int, Object)>[
            (1, 'undefined_identifier'),
            (2, 7),
            (4, 'x'),
          ])
            <String, Object?>{
              'range': <String, Object?>{
                'start': <String, Object?>{'line': 1, 'character': 2},
                'end': <String, Object?>{'line': 1, 'character': 3},
              },
              'severity': severity,
              'message': 'm$severity',
              'code': code,
            },
        ],
      },
    });
    await settle();

    expect(received.single.path, file);
    expect(received.single.diagnostics.map((d) => d.severity), <DartSeverity>[
      DartSeverity.error,
      DartSeverity.warning,
      DartSeverity.hint,
    ]);
    expect(received.single.diagnostics.first.code, 'undefined_identifier');
    expect(received.single.diagnostics[1].code, '7');
    expect(received.single.diagnostics.first.message, 'm1');
    expect(received.single.diagnostics.first.range.start, const LspPosition(line: 1, character: 2));
  });

  test('publishDiagnostics for a uri that names no local file is left out', () async {
    process = server();
    final analysis = await start();
    addTearDown(analysis.dispose);
    final received = <DartFileDiagnostics>[];
    analysis.diagnostics.listen(received.add);

    process.send(<String, Object?>{
      'jsonrpc': '2.0',
      'method': 'textDocument/publishDiagnostics',
      'params': <String, Object?>{'uri': 'file://host/w/a.dart', 'diagnostics': <Object?>[]},
    });
    await settle();

    expect(received, isEmpty);
  });

  test(r'$/analyzerStatus true and false is analyzing', () async {
    process = server();
    final analysis = await start();
    addTearDown(analysis.dispose);
    final analyzing = <bool>[];
    analysis.analyzing.listen(analyzing.add);

    for (final value in <bool>[true, false]) {
      process.send(<String, Object?>{
        'jsonrpc': '2.0',
        'method': r'$/analyzerStatus',
        'params': <String, Object?>{'isAnalyzing': value},
      });
    }
    await settle();

    expect(analyzing, <bool>[true, false]);
  });

  test('workspace/configuration asks for renamed files, an item per request item', () async {
    process = server();
    final analysis = await start();
    addTearDown(analysis.dispose);

    process.send(<String, Object?>{
      'jsonrpc': '2.0',
      'id': 99,
      'method': 'workspace/configuration',
      'params': <String, Object?>{
        'items': <Object?>[
          <String, Object?>{'section': 'dart'},
          <String, Object?>{'section': 'dart'},
        ],
      },
    });
    await settle();
    await settle();

    expect(process.received.lastWhere((message) => message['id'] == 99)['result'], <Object?>[
      <String, Object?>{'renameFilesWithClasses': 'always'},
      <String, Object?>{'renameFilesWithClasses': 'always'},
    ]);
  });

  test('dispose sends shutdown and exit and stops the process', () async {
    process = server();
    final analysis = await start();

    await analysis.dispose();

    expect(
      process.received.map((message) => message['method']),
      containsAllInOrder(<String>['shutdown', 'exit']),
    );
    expect(process.stopped, isTrue);
  });

  test('dispose stops a server that ignores shutdown within 2 s', () async {
    process = server(answersShutdown: false);
    final analysis = await start();

    await analysis.dispose().timeout(const Duration(seconds: 4));

    expect(process.stopped, isTrue);
  });

  test('exited completes when the process ends', () async {
    process = server();
    final analysis = await start();
    addTearDown(analysis.dispose);

    await process.exit(1);

    await analysis.exited.timeout(const Duration(seconds: 1));
  });

  group('navigation', () {
    const position = LspPosition(line: 2, character: 4);
    const rangeJson = <String, Object?>{
      'start': <String, Object?>{'line': 3, 'character': 6},
      'end': <String, Object?>{'line': 3, 'character': 9},
    };
    const range = LspRange(
      start: LspPosition(line: 3, character: 6),
      end: LspPosition(line: 3, character: 9),
    );
    const target = LspLocation(path: '/p/lib/a.dart', range: range);

    test('initialize declares hover, definition, references and formatting', () async {
      process = server();
      final analysis = await start();
      addTearDown(analysis.dispose);

      final params = sent('initialize')['params']! as Map<String, Object?>;
      final document = (params['capabilities']! as Map)['textDocument'] as Map;
      expect((document['hover'] as Map)['contentFormat'], <String>['markdown', 'plaintext']);
      expect(document.keys, containsAll(<String>['definition', 'references', 'formatting']));
    });

    test('hover reads markdown contents and range', () async {
      Object? answer = <String, Object?>{
        'contents': <String, Object?>{'kind': 'markdown', 'value': '```dart\nint x\n```\nDoc.'},
        'range': rangeJson,
      };
      process = server(
        answers: <String, Object? Function(Map<String, Object?>)>{
          'textDocument/hover': (_) => answer,
        },
      );
      final analysis = await start();
      addTearDown(analysis.dispose);

      final hover = await analysis.hover(file, position);

      expect(hover?.markdown, '```dart\nint x\n```\nDoc.');
      expect(hover?.range, range);
      expect(sent('textDocument/hover')['params'], <String, Object?>{
        'textDocument': <String, Object?>{'uri': uri},
        'position': position.toJson(),
      });
      answer = null;
      expect(await analysis.hover(file, position), isNull);
    });

    test('definition reads Location and LocationLink', () async {
      Object? answer;
      process = server(
        answers: <String, Object? Function(Map<String, Object?>)>{
          'textDocument/definition': (_) => answer,
        },
      );
      final analysis = await start();
      addTearDown(analysis.dispose);

      answer = <Object?>[
        <String, Object?>{'uri': 'file:///p/lib/a.dart', 'range': rangeJson},
      ];
      expect(await analysis.definition(file, position), <LspLocation>[target]);
      answer = <Object?>[
        <String, Object?>{
          'targetUri': 'file:///p/lib/a.dart',
          'targetRange': <String, Object?>{
            'start': <String, Object?>{'line': 1, 'character': 0},
            'end': <String, Object?>{'line': 5, 'character': 1},
          },
          'targetSelectionRange': rangeJson,
        },
      ];
      expect(await analysis.definition(file, position), <LspLocation>[target]);
      answer = <String, Object?>{'uri': 'file:///p/lib/a.dart', 'range': rangeJson};
      expect(await analysis.definition(file, position), <LspLocation>[target]);
      answer = null;
      expect(await analysis.definition(file, position), isEmpty);
    });

    test('initialize declares typeDefinition and hierarchical documentSymbol', () async {
      process = server();
      final analysis = await start();
      addTearDown(analysis.dispose);

      final params = sent('initialize')['params']! as Map<String, Object?>;
      final document = (params['capabilities']! as Map)['textDocument'] as Map;
      expect(document['typeDefinition'], <String, Object?>{'linkSupport': true});
      expect(document['documentSymbol'], <String, Object?>{
        'hierarchicalDocumentSymbolSupport': true,
      });
    });

    test('typeDefinition reads Location and LocationLink', () async {
      Object? answer = <Object?>[
        <String, Object?>{'uri': 'file:///p/lib/a.dart', 'range': rangeJson},
      ];
      process = server(
        answers: <String, Object? Function(Map<String, Object?>)>{
          'textDocument/typeDefinition': (_) => answer,
        },
      );
      final analysis = await start();
      addTearDown(analysis.dispose);

      expect(await analysis.typeDefinition(file, position), <LspLocation>[target]);
      expect(sent('textDocument/typeDefinition')['params'], <String, Object?>{
        'textDocument': <String, Object?>{'uri': uri},
        'position': position.toJson(),
      });
      answer = <Object?>[
        <String, Object?>{'targetUri': 'file:///p/lib/a.dart', 'targetSelectionRange': rangeJson},
      ];
      expect(await analysis.typeDefinition(file, position), <LspLocation>[target]);
      answer = <Object?>[];
      expect(await analysis.typeDefinition(file, position), isEmpty);
    });

    test('documentSymbols sends the uri of the file', () async {
      process = server(
        answers: <String, Object? Function(Map<String, Object?>)>{
          'textDocument/documentSymbol': (_) => <Object?>[
            <String, Object?>{
              'name': 'Dog',
              'kind': 5,
              'range': rangeJson,
              'selectionRange': rangeJson,
            },
          ],
        },
      );
      final analysis = await start();
      addTearDown(analysis.dispose);

      final symbols = await analysis.documentSymbols(file);

      expect(symbols.single.name, 'Dog');
      expect(symbols.single.kind, DartSymbolKind.classLike);
      expect(sent('textDocument/documentSymbol')['params'], <String, Object?>{
        'textDocument': <String, Object?>{'uri': uri},
      });
    });

    test('references sends includeDeclaration', () async {
      process = server(
        answers: <String, Object? Function(Map<String, Object?>)>{
          'textDocument/references': (_) => <Object?>[
            <String, Object?>{'uri': 'file:///p/lib/a.dart', 'range': rangeJson},
          ],
        },
      );
      final analysis = await start();
      addTearDown(analysis.dispose);

      expect(await analysis.references(file, position), <LspLocation>[target]);
      expect(sent('textDocument/references')['params'], <String, Object?>{
        'textDocument': <String, Object?>{'uri': uri},
        'position': position.toJson(),
        'context': <String, Object?>{'includeDeclaration': true},
      });
    });

    test('format returns edits, null on a null result', () async {
      Object? answer = <Object?>[
        <String, Object?>{'range': rangeJson, 'newText': ' '},
      ];
      process = server(
        answers: <String, Object? Function(Map<String, Object?>)>{
          'textDocument/formatting': (_) => answer,
        },
      );
      final analysis = await start();
      addTearDown(analysis.dispose);

      expect(await analysis.format(file), <LspTextEdit>[
        const LspTextEdit(range: range, newText: ' '),
      ]);
      expect(sent('textDocument/formatting')['params'], <String, Object?>{
        'textDocument': <String, Object?>{'uri': uri},
        'options': <String, Object?>{'tabSize': 2, 'insertSpaces': true},
      });
      answer = null;
      expect(await analysis.format(file), isNull);
    });
  });

  group('rename', () {
    const position = LspPosition(line: 2, character: 4);
    const rangeJson = <String, Object?>{
      'start': <String, Object?>{'line': 2, 'character': 2},
      'end': <String, Object?>{'line': 2, 'character': 5},
    };
    const range = LspRange(
      start: LspPosition(line: 2, character: 2),
      end: LspPosition(line: 2, character: 5),
    );
    const at = <String, Object?>{
      'textDocument': <String, Object?>{'uri': uri},
      'position': <String, Object?>{'line': 2, 'character': 4},
    };
    var answer = <String, Object?>{};

    /// A server that answers every request after `initialize` with [answer] (`result` or
    /// `error`); `shutdown` with nothing.
    ScriptedLspProcess answering() => ScriptedLspProcess(
      onMessage: (process, message) {
        if (!message.containsKey('id')) return;
        process.send(<String, Object?>{
          'jsonrpc': '2.0',
          'id': message['id'],
          if (message['method'] == 'initialize' || message['method'] == 'shutdown')
            'result': null
          else
            ...answer,
        });
      },
    );

    void refuse(int code, String message) => answer = <String, Object?>{
      'error': <String, Object?>{'code': code, 'message': message},
    };

    Future<DartAnalysisServer> started() async {
      process = answering();
      final analysis = await start();
      addTearDown(analysis.dispose);
      return analysis;
    }

    test('initialize declares labels, rename and the renaming of files', () async {
      await started();

      final params = sent('initialize')['params']! as Map<String, Object?>;
      expect(params['initializationOptions'], <String, Object?>{'closingLabels': true});
      final capabilities = params['capabilities']! as Map;
      expect((capabilities['textDocument'] as Map)['rename'], <String, Object?>{
        'prepareSupport': true,
      });
      expect(
        ((capabilities['workspace'] as Map)['workspaceEdit'] as Map)['resourceOperations'],
        <String>['rename'],
      );
    });

    test('prepareRename reads the range and the name, which may be empty', () async {
      final analysis = await started();

      for (final name in <String>['Box', '']) {
        answer = <String, Object?>{
          'result': <String, Object?>{'range': rangeJson, 'placeholder': name},
        };
        expect(await analysis.prepareRename(file, position), (
          target: (range: range, name: name),
          message: null,
        ));
      }
      expect(sent('textDocument/prepareRename')['params'], at);
      answer = <String, Object?>{'result': null};
      expect(await analysis.prepareRename(file, position), (target: null, message: null));
    });

    test('rename sends the new name and reads the edit', () async {
      final analysis = await started();
      answer = <String, Object?>{
        'result': <String, Object?>{
          'documentChanges': <Object?>[
            <String, Object?>{
              'textDocument': <String, Object?>{'uri': uri, 'version': 1},
              'edits': <Object?>[
                <String, Object?>{'range': rangeJson, 'newText': 'Crate'},
              ],
            },
          ],
        },
      };

      final renamed = await analysis.rename(file, position, 'Crate');

      expect(renamed.message, isNull);
      expect(renamed.edit!.files, <String, List<LspTextEdit>>{
        file: <LspTextEdit>[const LspTextEdit(range: range, newText: 'Crate')],
      });
      expect(sent('textDocument/rename')['params'], <String, Object?>{...at, 'newName': 'Crate'});
      answer = <String, Object?>{'result': null};
      expect(await analysis.rename(file, position, 'Crate'), (edit: null, message: null));
    });

    test('a refusal (-32010) is its message, any other error is thrown', () async {
      final analysis = await started();

      refuse(-32010, 'Already declared.');
      expect(await analysis.prepareRename(file, position), (
        target: null,
        message: 'Already declared.',
      ));
      expect(await analysis.rename(file, position, 'x'), (
        edit: null,
        message: 'Already declared.',
      ));

      refuse(-32603, 'boom');
      await expectLater(
        analysis.prepareRename(file, position),
        throwsA(isA<LspRequestException>()),
      );
      await expectLater(analysis.rename(file, position, 'x'), throwsA(isA<LspRequestException>()));
    });

    test('an answer to rename or prepareRename that cannot be read is thrown', () async {
      final analysis = await started();
      final unreadable = throwsA(
        isA<FormatException>().having((e) => e.message, 'message', contains('textDocument/')),
      );
      answer = <String, Object?>{
        'result': <String, Object?>{
          'documentChanges': <Object?>[
            <String, Object?>{'kind': 'create', 'uri': 'file:///work/app/lib/new.dart'},
          ],
        },
      };

      await expectLater(analysis.rename(file, position, 'x'), unreadable);
      await expectLater(analysis.prepareRename(file, position), unreadable);
    });

    test('rename and the search for imports wait 60 s', () {
      fakeAsync((async) {
        process = server();
        late DartAnalysisServer analysis;
        start().then((value) => analysis = value).ignore();
        async.flushMicrotasks();
        final failed = <String>[];
        analysis
            .rename(file, position, 'x')
            .then<void>((_) {}, onError: (Object _) => failed.add('rename'));
        analysis
            .renameFile(from: file, to: '/work/app/lib/a.dart')
            .then<void>((_) {}, onError: (Object _) => failed.add('imports'));

        async.elapse(const Duration(seconds: 59));
        expect(failed, isEmpty);
        async.elapse(const Duration(seconds: 2));
        expect(failed, <String>['rename', 'imports']);
      });
    });

    test('renameFile asks for the imports to correct', () async {
      final analysis = await started();
      answer = <String, Object?>{
        'result': <String, Object?>{'documentChanges': <Object?>[]},
      };

      final edit = await analysis.renameFile(from: file, to: '/work/app/lib/start.dart');

      expect(edit!.files, isEmpty);
      expect(sent('workspace/willRenameFiles')['params'], <String, Object?>{
        'files': <Object?>[
          <String, Object?>{'oldUri': uri, 'newUri': 'file:///work/app/lib/start.dart'},
        ],
      });
    });

    test('overridden asks for the member above and reads its place', () async {
      final analysis = await started();
      answer = <String, Object?>{
        'result': <String, Object?>{'uri': 'file:///p/lib/a.dart', 'range': rangeJson},
      };

      expect(
        await analysis.overridden(file, position),
        const LspLocation(path: '/p/lib/a.dart', range: range),
      );
      expect(sent('dart/textDocument/super')['params'], at);
      answer = <String, Object?>{'result': null};
      expect(await analysis.overridden(file, position), isNull);
      answer = <String, Object?>{
        'result': <String, Object?>{'uri': 'file:///p/lib/a.dart'},
      };
      await expectLater(analysis.overridden(file, position), throwsFormatException);
    });

    test('closing labels arrive on the stream', () async {
      final analysis = await started();
      final received = <DartFileLabels>[];
      analysis.labels.listen(received.add);

      for (final params in <Object?>[
        <String, Object?>{'uri': 'untitled:a', 'labels': <Object?>[]},
        <String, Object?>{
          'uri': uri,
          'labels': <Object?>[
            <String, Object?>{'label': 'Column', 'range': rangeJson},
            <String, Object?>{'label': 'Row'},
          ],
        },
      ]) {
        process.send(<String, Object?>{
          'jsonrpc': '2.0',
          'method': 'dart/textDocument/publishClosingLabels',
          'params': params,
        });
      }
      await settle();

      expect(received.single.path, file);
      expect(received.single.labels, <DartClosingLabel>[(label: 'Column', line: 2)]);
    });
  });

  group('code actions', () {
    const range = LspRange(
      start: LspPosition(line: 1, character: 2),
      end: LspPosition(line: 3, character: 4),
    );
    const organize = DartActionCommand('dart.edit.organizeImports', <Object?>[file]);
    const fixAll = DartActionCommand('dart.edit.fixAll', <Object?>[file]);

    Map<String, Object?> workspaceEdit(String newText) => <String, Object?>{
      'documentChanges': <Object?>[
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': uri, 'version': null},
          'edits': <Object?>[
            <String, Object?>{'range': range.toJson(), 'newText': newText},
          ],
        },
      ],
    };

    Future<void> applyEdit(int id, String newText) async {
      process.send(<String, Object?>{
        'jsonrpc': '2.0',
        'id': id,
        'method': 'workspace/applyEdit',
        'params': <String, Object?>{'edit': workspaceEdit(newText)},
      });
      await settle();
    }

    Object? answerTo(int id) => process.received.singleWhere(
      (message) => message['id'] == id && !message.containsKey('method'),
    )['result'];

    List<Map<String, Object?>> commands() => <Map<String, Object?>>[
      for (final message in process.received)
        if (message['method'] == 'workspace/executeCommand') message,
    ];

    String? textOf(DartActionResult result) => result.edit?.editsOf(file)?.single.edit.newText;

    Future<DartAnalysisServer> started({
      Map<String, Object? Function(Map<String, Object?>)> answers =
          const <String, Object? Function(Map<String, Object?>)>{},
    }) async {
      process = server(answers: answers);
      final analysis = await start();
      addTearDown(analysis.dispose);
      return analysis;
    }

    test('initialize declares code actions, edits and snippets in them', () async {
      await started();

      final capabilities = (sent('initialize')['params']! as Map)['capabilities'] as Map;
      final workspace = capabilities['workspace'] as Map;
      expect(workspace['applyEdit'], isTrue);
      expect((workspace['workspaceEdit'] as Map)['documentChanges'], isTrue);
      final codeAction = (capabilities['textDocument'] as Map)['codeAction'] as Map;
      expect(
        ((codeAction['codeActionLiteralSupport'] as Map)['codeActionKind'] as Map)['valueSet'],
        <String>['quickfix', 'refactor', 'source'],
      );
      expect((capabilities['experimental'] as Map)['snippetTextEdit'], isTrue);
    });

    test('codeActions sends the range and drops what is never listed', () async {
      final analysis = await started(
        answers: <String, Object? Function(Map<String, Object?>)>{
          'textDocument/codeAction': (_) => <Object?>[
            <String, Object?>{
              'title': 'Add const',
              'kind': 'quickfix.add.const',
              'edit': workspaceEdit('const '),
            },
            <String, Object?>{
              'title': 'Sort Members',
              'kind': 'source.sortMembers',
              'command': <String, Object?>{'title': 't', 'command': 'dart.edit.sortMembers'},
            },
          ],
        },
      );

      final actions = await analysis.codeActions(file, range);

      expect(actions.map((action) => action.title), <String>['Add const']);
      expect(sent('textDocument/codeAction')['params'], <String, Object?>{
        'textDocument': <String, Object?>{'uri': uri},
        'range': range.toJson(),
        'context': <String, Object?>{'diagnostics': <Object?>[]},
      });
    });

    test(
      'forBulb asks for fixes and changes of widgets only; a null result is no actions',
      () async {
        final analysis = await started(
          answers: <String, Object? Function(Map<String, Object?>)>{
            'textDocument/codeAction': (_) => null,
          },
        );

        expect(await analysis.codeActions(file, range, forBulb: true), isEmpty);
        expect(
          ((sent('textDocument/codeAction')['params']! as Map)['context'] as Map)['only'],
          <String>['quickfix', 'refactor.flutter'],
        );
      },
    );

    test('perform returns the edit of workspace/applyEdit and accepts it', () async {
      final analysis = await started();

      final result = analysis.perform(organize);
      await settle();
      expect(commands().single['params'], <String, Object?>{
        'command': 'dart.edit.organizeImports',
        'arguments': <Object?>[file],
      });
      await applyEdit(70, 'first');
      await applyEdit(71, 'second');
      process.reply(commands().single, null);

      expect(textOf(await result), 'first');
      expect((await result).message, isNull);
      expect(answerTo(70), <String, Object?>{'applied': true});
      expect(answerTo(71), <String, Object?>{'applied': false});
    });

    test('without an edit perform returns the reason of window/showMessage', () async {
      final analysis = await started();

      final result = analysis.perform(organize);
      await settle();
      // One chunk, as a fast server writes it.
      process.sendRaw(<int>[
        ...ScriptedLspProcess.frame(<String, Object?>{
          'jsonrpc': '2.0',
          'method': 'window/showMessage',
          'params': <String, Object?>{'type': 1, 'message': 'The name is taken.'},
        }),
        ...ScriptedLspProcess.frame(<String, Object?>{
          'jsonrpc': '2.0',
          'id': commands().single['id'],
          'result': null,
        }),
      ]);

      expect(await result, (edit: null, message: 'The name is taken.'));
    });

    /// What a busy server writes at once: other notifications, the reason, then the answer.
    List<int> reasonAndAnswer(String reason) => <int>[
      for (final message in <Map<String, Object?>>[
        <String, Object?>{
          'jsonrpc': '2.0',
          'method': r'$/analyzerStatus',
          'params': <String, Object?>{'isAnalyzing': true},
        },
        <String, Object?>{
          'jsonrpc': '2.0',
          'method': 'textDocument/publishDiagnostics',
          'params': <String, Object?>{'uri': uri, 'diagnostics': <Object?>[]},
        },
        <String, Object?>{
          'jsonrpc': '2.0',
          'method': 'window/showMessage',
          'params': <String, Object?>{'type': 1, 'message': reason},
        },
        <String, Object?>{'jsonrpc': '2.0', 'id': commands().single['id'], 'result': null},
      ])
        ...ScriptedLspProcess.frame(message),
    ];

    test('a reason behind other notifications stays with its command', () async {
      final analysis = await started();

      final first = analysis.perform(organize);
      final second = analysis.perform(fixAll);
      await settle();
      process.sendRaw(reasonAndAnswer('OLD'));
      expect(await first, (edit: null, message: 'OLD'));
      await settle();
      process.reply(commands().last, null);

      expect(await second, (edit: null, message: null));
    });

    test('an edit while no command runs is refused', () async {
      final analysis = await started();

      await applyEdit(80, 'early');
      final result = analysis.perform(organize);
      await settle();
      process.reply(commands().single, null);
      expect(await result, (edit: null, message: null));
      await applyEdit(81, 'late');

      expect(answerTo(80), <String, Object?>{'applied': false});
      expect(answerTo(81), <String, Object?>{'applied': false});
    });

    test('two commands run one after the other, each with its own edit', () async {
      final analysis = await started();

      final first = analysis.perform(organize);
      final second = analysis.perform(fixAll);
      await settle();
      expect(commands(), hasLength(1));
      await applyEdit(90, 'organized');
      process.reply(commands().single, null);
      expect(textOf(await first), 'organized');
      await settle();
      expect(commands(), hasLength(2));
      await applyEdit(91, 'fixed');
      process.reply(commands().last, null);

      expect(textOf(await second), 'fixed');
    });

    test('after an error answer the next command works', () async {
      final analysis = await started();

      final first = analysis.perform(organize);
      final failed = expectLater(first, throwsA(isA<LspRequestException>()));
      final second = analysis.perform(fixAll);
      await settle();
      process.send(<String, Object?>{
        'jsonrpc': '2.0',
        'id': commands().single['id'],
        'error': <String, Object?>{'code': -32603, 'message': 'boom'},
      });
      await failed;
      await settle();
      await applyEdit(92, 'fixed');
      process.reply(commands().last, null);

      expect(textOf(await second), 'fixed');
    });

    test('a malformed workspace/applyEdit is refused and logged', () async {
      final logs = <String>[];
      final subscription = l.listen((message) => logs.add('${message.message}'));
      addTearDown(subscription.cancel);
      final analysis = await started();

      final result = analysis.perform(organize);
      await settle();
      process.send(<String, Object?>{
        'jsonrpc': '2.0',
        'id': 93,
        'method': 'workspace/applyEdit',
        'params': <String, Object?>{'edit': 'x'},
      });
      await settle();
      process.reply(commands().single, null);

      expect(await result, (edit: null, message: null));
      expect(answerTo(93), <String, Object?>{'applied': false});
      expect(logs, contains(contains('workspace/applyEdit')));
    });

    test('dispose while a command runs fails it and the one that waits', () async {
      final analysis = await started();

      final first = expectLater(analysis.perform(organize), throwsA(isA<LspClosedException>()));
      final second = expectLater(analysis.perform(fixAll), throwsA(isA<LspClosedException>()));
      await settle();

      await analysis.dispose().timeout(const Duration(seconds: 4));
      await first;
      await second;
      expect(commands(), hasLength(1));
    });

    group('a command that is not answered in time', () {
      /// Runs [body] on a started server in fake time.
      void inFakeTime(void Function(FakeAsync async, DartAnalysisServer analysis) body) =>
          fakeAsync((async) {
            process = server();
            late DartAnalysisServer analysis;
            start().then((started) => analysis = started).ignore();
            async.flushMicrotasks();
            body(async, analysis);
          });

      /// What [future] has ended with so far: its result or its error.
      List<Object?> outcomeOf(Future<DartActionResult> future) {
        final outcome = <Object?>[];
        future.then(outcome.add, onError: outcome.add).ignore();
        return outcome;
      }

      void send(FakeAsync async, void Function() message) {
        message();
        async.flushMicrotasks();
      }

      void edit(FakeAsync async, int id, String newText) {
        applyEdit(id, newText).ignore();
        async
          ..flushMicrotasks()
          ..elapse(Duration.zero);
      }

      test('its late edit is refused and the next command gets its own', () {
        inFakeTime((async, analysis) {
          analysis.open(file, 'a', 1);
          final first = outcomeOf(analysis.perform(organize));
          async.elapse(const Duration(seconds: 10));
          expect(first.single, isA<TimeoutException>());

          analysis.change(file, 'b', 2);
          final second = outcomeOf(analysis.perform(fixAll));
          async.flushMicrotasks();
          // The first one keeps its slot: the server has not answered it.
          expect(commands(), hasLength(1));

          edit(async, 1, 'old');
          expect(answerTo(1), <String, Object?>{'applied': false});
          send(async, () => process.reply(commands().single, null));
          expect(commands(), hasLength(2));
          edit(async, 2, 'new');
          expect(answerTo(2), <String, Object?>{'applied': true});
          send(async, () => process.reply(commands().last, null));

          expect(textOf(second.single! as DartActionResult), 'new');
        });
      });

      test('its late reason does not go to the next command', () {
        inFakeTime((async, analysis) {
          outcomeOf(analysis.perform(organize));
          async.elapse(const Duration(seconds: 10));
          final second = outcomeOf(analysis.perform(fixAll));
          async.flushMicrotasks();
          send(async, () => process.sendRaw(reasonAndAnswer('OLD')));
          expect(commands(), hasLength(2));
          send(async, () => process.reply(commands().last, null));

          expect(second.single, (edit: null, message: null));
        });
      });

      test('a late error answer frees the slot too', () {
        inFakeTime((async, analysis) {
          outcomeOf(analysis.perform(organize));
          async.elapse(const Duration(seconds: 10));
          final second = outcomeOf(analysis.perform(fixAll));
          async.flushMicrotasks();
          expect(commands(), hasLength(1));
          send(
            async,
            () => process.send(<String, Object?>{
              'jsonrpc': '2.0',
              'id': commands().single['id'],
              'error': <String, Object?>{'code': -32603, 'message': 'boom'},
            }),
          );
          edit(async, 3, 'fixed');
          send(async, () => process.reply(commands().last, null));

          expect(textOf(second.single! as DartActionResult), 'fixed');
        });
      });

      test('a caller that waits too long fails after its own 10 s and is never sent', () {
        inFakeTime((async, analysis) {
          outcomeOf(analysis.perform(organize));
          async.elapse(const Duration(seconds: 5));
          final second = outcomeOf(analysis.perform(fixAll));
          async.elapse(const Duration(seconds: 9));
          expect(second, isEmpty);
          async.elapse(const Duration(seconds: 1));
          expect(second.single, isA<TimeoutException>());

          send(async, () => process.reply(commands().single, null));
          async.elapse(const Duration(minutes: 1));

          expect(commands(), hasLength(1));
        });
      });

      test('the end of the connection fails what waits for its slot at once', () {
        inFakeTime((async, analysis) {
          outcomeOf(analysis.perform(organize));
          async.elapse(const Duration(seconds: 10));
          final second = outcomeOf(analysis.perform(fixAll));
          async.flushMicrotasks();
          expect(second, isEmpty);

          process.exit(1).ignore();
          async.flushMicrotasks();

          expect(second.single, isA<LspClosedException>());
          expect(commands(), hasLength(1));
        });
      });
    });
  });
}

import 'package:flutter_code_agent/_core/dart_analysis/models/dart_closing_label.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_code_action.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_rename.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_signature.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_symbol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DartCompletion.fromJson', () {
    test('an item whose label is not a string is skipped', () {
      expect(DartCompletion.fromJson(<String, Object?>{'label': 1}), isNull);
      expect(DartCompletion.fromJson('x'), isNull);
    });

    test('a field of the wrong type is ignored, the item is kept', () {
      final completion = DartCompletion.fromJson(<String, Object?>{
        'label': 'ok',
        'kind': 3,
        'detail': 5,
        'sortText': <Object?>[],
        'additionalTextEdits': <Object?>[
          <String, Object?>{'range': 'x', 'newText': 1},
          <String, Object?>{
            'range': <String, Object?>{
              'start': <String, Object?>{'line': 1, 'character': 2},
              'end': <String, Object?>{'line': 1, 'character': 3},
            },
            'newText': 'import "a";',
          },
        ],
      });

      expect(completion?.label, 'ok');
      expect(completion?.kind, DartCompletionKind.function);
      expect(completion?.detail, isNull);
      expect(completion?.sortText, isNull);
      expect(completion?.additionalEdits.map((e) => e.newText), <String>['import "a";']);
    });
  });

  group('DartSignature.fromJson', () {
    Map<String, Object?> help({
      Object? activeParameter = 1,
      Object? documentation = 'Docs of g.\n\nMore.',
      String label = 'g(int first, [int second = 2])',
      List<Object?> parameters = const <Object?>['int first', 'int second = 2'],
    }) => <String, Object?>{
      'activeParameter': ?activeParameter,
      'signatures': <Object?>[
        <String, Object?>{
          'label': label,
          'documentation': ?documentation,
          'parameters': <Object?>[
            for (final parameter in parameters) <String, Object?>{'label': parameter},
          ],
        },
      ],
    };

    List<String> texts(DartSignature signature) => <String>[
      for (final (start, end) in signature.parameters) signature.label.substring(start, end),
    ];

    test('gives the label, the ranges, the active one and the first paragraph', () {
      final signature = DartSignature.fromJson(help())!;

      expect(signature.label, 'g(int first, [int second = 2])');
      expect(texts(signature), <String>['int first', 'int second = 2']);
      expect(signature.active, 1);
      expect(signature.documentation, 'Docs of g.');
    });

    test('reads markdown documentation and has none without text', () {
      expect(
        DartSignature.fromJson(
          help(documentation: <String, Object?>{'kind': 'markdown', 'value': 'A.\nB.\n\nC.'}),
        )?.documentation,
        'A.\nB.',
      );
      expect(DartSignature.fromJson(help(documentation: null))?.documentation, isNull);
    });

    test('has no active parameter when the index points at none', () {
      for (final index in <int?>[2, -1, null]) {
        expect(DartSignature.fromJson(help(activeParameter: index))?.active, isNull);
      }
    });

    test('takes a parameter label given as offsets as the range', () {
      final signature = DartSignature.fromJson(
        help(
          parameters: <Object?>[
            <int>[2, 11],
          ],
        ),
      )!;

      expect(signature.parameters, <(int, int)>[(2, 11)]);
    });

    test('finds each parameter after the name and after the one before', () {
      final signature = DartSignature.fromJson(
        help(label: 'max(x, x)', parameters: <Object?>['x', 'x']),
      )!;

      expect(signature.parameters, <(int, int)>[(4, 5), (7, 8)]);
    });

    test('is null without a signature', () {
      expect(DartSignature.fromJson(null), isNull);
      expect(DartSignature.fromJson(<String, Object?>{'signatures': <Object?>[]}), isNull);
    });
  });

  group('DartDiagnostic.fromJson', () {
    Map<String, Object?> range(Object? line) => <String, Object?>{
      'start': <String, Object?>{'line': line, 'character': 0},
      'end': <String, Object?>{'line': line, 'character': 4},
    };

    test('an item with a non-numeric line is skipped', () {
      expect(
        DartDiagnostic.fromJson(<String, Object?>{'range': range('x'), 'message': 'm'}),
        isNull,
      );
    });

    test('a well-formed item parses and a bad severity falls back to error', () {
      final diagnostic = DartDiagnostic.fromJson(<String, Object?>{
        'range': range(3),
        'severity': 'warning',
        'message': 'm',
        'code': 'c',
      });

      expect(diagnostic?.range.start.line, 3);
      expect(diagnostic?.severity, DartSeverity.error);
      expect(diagnostic?.message, 'm');
    });
  });

  group('DartSymbol.listFromJson', () {
    Map<String, Object?> range(int line, int start, int end) => <String, Object?>{
      'start': <String, Object?>{'line': line, 'character': start},
      'end': <String, Object?>{'line': line, 'character': end},
    };

    Map<String, Object?> symbol(
      String name,
      int kind, {
      Object? full,
      Object? selection,
      List<Object?>? children,
    }) => <String, Object?>{
      'name': name,
      'kind': kind,
      'range': full ?? range(1, 0, 20),
      'selectionRange': selection ?? range(1, 6, 9),
      'children': ?children,
    };

    LspRange parsed(int line, int start, int end) => LspRange(
      start: LspPosition(line: line, character: start),
      end: LspPosition(line: line, character: end),
    );

    test('a class holds its constructor, both with their ranges', () {
      final symbols = DartSymbol.listFromJson(<Object?>[
        symbol(
          'Dog',
          5,
          full: range(1, 0, 40),
          selection: range(1, 6, 9),
          children: <Object?>[
            symbol('Dog.named', 9, full: range(2, 2, 30), selection: range(2, 6, 11)),
          ],
        ),
      ]);

      final dog = symbols.single;
      expect(dog.name, 'Dog');
      expect(dog.kind, DartSymbolKind.classLike);
      expect(dog.range, parsed(1, 0, 40));
      expect(dog.selectionRange, parsed(1, 6, 9));
      final named = dog.children.single;
      expect(named.name, 'Dog.named');
      expect(named.kind, DartSymbolKind.constructor);
      expect(named.range, parsed(2, 2, 30));
      expect(named.selectionRange, parsed(2, 6, 11));
      expect(named.children, isEmpty);
    });

    test('enums and extension types are class-like, a function is other', () {
      final symbols = DartSymbol.listFromJson(<Object?>[
        symbol('Color', 10),
        symbol('Id', 3),
        symbol('main', 12),
      ]);

      expect(symbols.map((s) => s.kind), <DartSymbolKind>[
        DartSymbolKind.classLike,
        DartSymbolKind.classLike,
        DartSymbolKind.other,
      ]);
    });

    test('an entry without a valid range is skipped', () {
      final symbols = DartSymbol.listFromJson(<Object?>[
        symbol('a', 5, full: 'x'),
        symbol('b', 5, selection: <String, Object?>{}),
        'c',
        symbol('d', 5),
      ]);

      expect(symbols.map((s) => s.name), <String>['d']);
    });

    test('null gives an empty list', () {
      expect(DartSymbol.listFromJson(null), isEmpty);
    });
  });

  test('a range without a numeric character is not a range', () {
    expect(
      LspRange.fromJson(<String, Object?>{
        'start': <String, Object?>{'line': 1, 'character': 'x'},
        'end': <String, Object?>{'line': 1, 'character': 2},
      }),
      isNull,
    );
  });

  group('code actions', () {
    const path = '/work/app/lib/main.dart';
    const range = <String, Object?>{
      'start': <String, Object?>{'line': 1, 'character': 2},
      'end': <String, Object?>{'line': 1, 'character': 3},
    };
    const parsed = LspRange(
      start: LspPosition(line: 1, character: 2),
      end: LspPosition(line: 1, character: 3),
    );
    const logAction = <String, Object?>{'title': 'Log', 'command': 'dart.logAction'};

    Map<String, Object?> textEdit(String newText, {int? format}) => <String, Object?>{
      'range': range,
      'newText': newText,
      'insertTextFormat': ?format,
    };

    Map<String, Object?> document(String file, [List<Object?>? edits]) => <String, Object?>{
      'textDocument': <String, Object?>{'uri': 'file://$file', 'version': null},
      'edits': edits ?? <Object?>[textEdit('x')],
    };

    Map<String, Object?> changes(List<Object?> entries) => <String, Object?>{
      'documentChanges': entries,
    };

    Map<String, Object?> command(String name, [List<Object?>? arguments]) => <String, Object?>{
      'title': 't',
      'command': name,
      'arguments': ?arguments,
    };

    DartCodeAction? action({
      String title = 'T',
      String kind = 'quickfix.x',
      Object? edit,
      Object? run,
    }) => DartCodeAction.fromJson(<String, Object?>{
      'title': title,
      'kind': kind,
      'edit': ?edit,
      'command': ?run,
    });

    DartCodeAction? refactor(String kind) => action(
      kind: 'refactor.extract',
      run: command('refactor.perform', <Object?>[kind, path, 3, 10, 4, null]),
    );

    test('what is never listed is null', () {
      expect(
        action(
          title: 'Sort Members',
          kind: 'source.sortMembers',
          run: command('dart.edit.sortMembers', <Object?>[path]),
        ),
        isNull,
      );
      expect(refactor('MOVE_TOP_LEVEL_TO_FILE'), isNull);
      expect(action(run: command('dart.refactor.add_constructor_name')), isNull);
      expect(
        action(
          edit: changes(<Object?>[document(path)]),
          run: command('dart.refactor.add_constructor_name'),
        ),
        isNull,
      );
      expect(action(), isNull);
      // A command in place of an action: sent only to a client without literal support.
      expect(DartCodeAction.fromJson(command('dart.edit.fixAll')), isNull);
      expect(DartCodeAction.fromJson('x'), isNull);
      expect(DartCodeAction.fromJson(<String, Object?>{'edit': changes(<Object?>[])}), isNull);
    });

    test('an action whose edit is malformed is null', () {
      for (final edit in <Object?>[
        'x',
        <String, Object?>{},
        changes(<Object?>['x']),
        changes(<Object?>[
          <String, Object?>{'edits': <Object?>[]},
        ]),
        changes(<Object?>[
          document(path, <Object?>[
            textEdit('a'),
            <String, Object?>{'newText': 'b'},
          ]),
        ]),
      ]) {
        expect(
          action(edit: edit, run: logAction),
          isNull,
          reason: '$edit',
        );
      }
    });

    test('an action with an edit drops its dart.logAction', () {
      final wrap = action(
        title: 'Wrap with Center',
        kind: 'refactor.flutter.wrap.center',
        edit: changes(<Object?>[document(path)]),
        run: logAction,
      )!;

      expect(wrap.title, 'Wrap with Center');
      expect(wrap.command, isNull);
      expect(wrap.extraction, isNull);
      expect(wrap.edit!.editsOf(path), <DartActionEdit>[
        (edit: const LspTextEdit(range: parsed, newText: 'x'), isSnippet: false),
      ]);
    });

    test('the listed commands are kept, the extractions ask for a name', () {
      expect(refactor('EXTRACT_METHOD')!.extraction, DartExtraction.method);
      expect(refactor('EXTRACT_LOCAL_VARIABLE')!.extraction, DartExtraction.localVariable);
      expect(refactor('EXTRACT_WIDGET')!.extraction, DartExtraction.widget);
      final inline = refactor('INLINE_LOCAL_VARIABLE')!;
      expect(inline.extraction, isNull);
      expect(inline.command!.name, 'refactor.perform');
      for (final name in <String>['dart.edit.organizeImports', 'dart.edit.fixAll']) {
        final listed = action(kind: 'source.x', run: command(name, <Object?>[path]))!;
        expect(listed.command!.name, name);
        expect(listed.command!.arguments, <Object?>[path]);
        expect(listed.edit, isNull);
        expect(listed.extraction, isNull);
      }
    });

    test('named keeps the first five arguments', () {
      final named = refactor('EXTRACT_WIDGET')!.command!.named('PageBody');

      expect(named.name, 'refactor.perform');
      expect(named.arguments, <Object?>[
        'EXTRACT_WIDGET',
        path,
        3,
        10,
        4,
        <String, Object?>{'name': 'PageBody'},
      ]);
    });

    test('groups follow the kind', () {
      final edit = changes(<Object?>[document(path)]);
      for (final (kind, group, isIgnore) in <(String, DartActionGroup, bool)>[
        ('quickfix.import.libraryProject1', DartActionGroup.fix, false),
        ('quickfix.ignore.line', DartActionGroup.fix, true),
        ('quickfix.ignore.file', DartActionGroup.fix, true),
        ('quickfix.ignore.analysis', DartActionGroup.fix, true),
        ('refactor.flutter.wrap.center', DartActionGroup.change, false),
        ('source.organizeImports', DartActionGroup.file, false),
        ('source.fixAll', DartActionGroup.file, false),
      ]) {
        final listed = action(kind: kind, edit: edit)!;
        expect(listed.group, group, reason: kind);
        expect(listed.isIgnore, isIgnore, reason: kind);
      }
    });

    test('editsOf is null when anything but the file changes', () {
      for (final entries in <List<Object?>>[
        <Object?>[document('/work/app/analysis_options.yaml')],
        <Object?>[
          <String, Object?>{'kind': 'create', 'uri': 'file:///work/app/lib/new.dart'},
          document(path),
        ],
        <Object?>[
          document(path),
          <String, Object?>{
            'kind': 'rename',
            'oldUri': 'file://$path',
            'newUri': 'file:///work/app/lib/new.dart',
          },
        ],
        <Object?>[document(path), document('/work/app/lib/other.dart')],
        // The ranges of the second are those of the text the first one made.
        <Object?>[document(path), document(path)],
      ]) {
        final edit = DartWorkspaceEdit.fromJson(changes(entries));
        expect(edit, isNotNull, reason: '$entries');
        expect(edit!.editsOf(path), isNull, reason: '$entries');
      }
    });

    test('editsOf is null for a uri that names no local file', () {
      for (final uri in <String>[
        'file://host/w/a.dart',
        'file:///w/a.dart#x',
        'file:///w/%FF.dart',
        'untitled:a.dart',
        '::',
      ]) {
        final edit = DartWorkspaceEdit.fromJson(
          changes(<Object?>[
            <String, Object?>{
              'textDocument': <String, Object?>{'uri': uri},
              'edits': <Object?>[textEdit('x')],
            },
          ]),
        )!;

        expect(edit.editsOf('/w/a.dart'), isNull, reason: uri);
      }
    });

    test('insertTextFormat 2 is a snippet', () {
      final edit = DartWorkspaceEdit.fromJson(
        changes(<Object?>[
          document(path, <Object?>[textEdit(r'${1:a}', format: 2), textEdit('b', format: 1)]),
        ]),
      )!;

      expect(edit.editsOf(path)!.map((e) => e.isSnippet), <bool>[true, false]);
    });

    test('a plain changes map is understood', () {
      final edit = DartWorkspaceEdit.fromJson(<String, Object?>{
        'changes': <String, Object?>{
          'file://$path': <Object?>[textEdit('x')],
        },
      })!;

      expect(edit.editsOf(path)!.single.edit.newText, 'x');
    });
  });

  group('DartProjectEdit.fromJson', () {
    const range = <String, Object?>{
      'start': <String, Object?>{'line': 1, 'character': 2},
      'end': <String, Object?>{'line': 1, 'character': 5},
    };
    Map<String, Object?> document(String uri) => <String, Object?>{
      'textDocument': <String, Object?>{'uri': uri, 'version': null},
      'edits': <Object?>[
        <String, Object?>{'range': range, 'newText': 'Crate'},
      ],
    };
    Map<String, Object?> operation(String kind, {String to = 'file:///w/crate.dart'}) =>
        <String, Object?>{'kind': kind, 'oldUri': 'file:///w/box.dart', 'newUri': to};
    DartProjectEdit? parse(List<Object?> entries) =>
        DartProjectEdit.fromJson(<String, Object?>{'documentChanges': entries});

    test('reads the edits of each file by its path', () {
      final edit = parse(<Object?>[
        document('file:///w/box.dart'),
        document('file:///w/my%20app/other.dart'),
      ])!;

      expect(edit.files.keys, <String>['/w/box.dart', '/w/my app/other.dart']);
      expect(edit.files['/w/box.dart'], <LspTextEdit>[
        const LspTextEdit(
          range: LspRange(
            start: LspPosition(line: 1, character: 2),
            end: LspPosition(line: 1, character: 5),
          ),
          newText: 'Crate',
        ),
      ]);
      expect(edit.fileRename, isNull);
    });

    test('reads the file that gets another name', () {
      final edit = parse(<Object?>[document('file:///w/box.dart'), operation('rename')])!;

      expect(edit.files.keys, <String>['/w/box.dart']);
      expect(edit.fileRename, (from: '/w/box.dart', to: '/w/crate.dart'));
    });

    test('an empty answer has no files', () {
      final edit = parse(<Object?>[])!;

      expect(edit.files, isEmpty);
      expect(edit.fileRename, isNull);
    });

    test('is null for what it cannot do as a whole', () {
      for (final entries in <List<Object?>>[
        <Object?>[operation('create')],
        <Object?>[operation('delete')],
        <Object?>[operation('rename'), operation('rename')],
        <Object?>[operation('rename', to: 'http://host/crate.dart')],
        <Object?>[document('file:///w/box.dart'), document('file:///w/box.dart')],
        <Object?>[document('http://host/box.dart')],
        <Object?>[document('file:///w/%FF.dart')],
        <Object?>[
          <String, Object?>{
            'textDocument': <String, Object?>{'uri': 'file:///w/box.dart'},
            'edits': <Object?>[
              <String, Object?>{'range': range},
            ],
          },
        ],
        <Object?>['x'],
      ]) {
        expect(parse(entries), isNull, reason: '$entries');
      }
      expect(DartProjectEdit.fromJson(null), isNull);
      expect(DartProjectEdit.fromJson(<String, Object?>{'documentChanges': 1}), isNull);
    });
  });

  group('DartFileLabels.fromJson', () {
    Map<String, Object?> label(Object? text, {int line = 4}) => <String, Object?>{
      'label': text,
      'range': <String, Object?>{
        'start': <String, Object?>{'line': 1, 'character': 2},
        'end': <String, Object?>{'line': line, 'character': 3},
      },
    };

    test('a label belongs to the line its range ends on; a malformed one is left out', () {
      final labels = DartFileLabels.fromJson(<String, Object?>{
        'uri': 'file:///w/a.dart',
        'labels': <Object?>[
          label('Column', line: 7),
          label(1),
          <String, Object?>{'label': 'Row'},
          'x',
          label('Center', line: 9),
        ],
      })!;

      expect(labels.path, '/w/a.dart');
      expect(labels.labels, <DartClosingLabel>[
        (label: 'Column', line: 7),
        (label: 'Center', line: 9),
      ]);
    });

    test('is null without a local file or a list', () {
      for (final params in <Object?>[
        null,
        <String, Object?>{'uri': 'untitled:a.dart', 'labels': <Object?>[]},
        <String, Object?>{'uri': 'file:///w/a.dart'},
      ]) {
        expect(DartFileLabels.fromJson(params), isNull, reason: '$params');
      }
    });
  });
}

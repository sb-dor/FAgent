import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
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
}

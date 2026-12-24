import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';

/// What a [DartSymbol] is, as far as navigation cares.
enum DartSymbolKind {
  /// A class, mixin, enum, extension or extension type, a typedef of a function type, or a value of
  /// an enum, which has the kind of its enum (LSP kinds 5, 10 and 3).
  classLike,

  /// A constructor (LSP kind 9).
  constructor,

  /// Everything else, a typedef of a class (`typedef Cat = Dog`) included.
  other,
}

/// {@template dart_symbol}
/// A declaration in a document, with the declarations inside it.
/// {@endtemplate}
@immutable
final class DartSymbol {
  /// {@macro dart_symbol}
  const DartSymbol({
    required this.name,
    required this.kind,
    required this.range,
    required this.selectionRange,
    this.children = const <DartSymbol>[],
  });

  /// Parses a `DocumentSymbol`; `null` without a name or with a malformed range.
  static DartSymbol? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['name'];
    final range = LspRange.fromJson(json['range']);
    final selectionRange = LspRange.fromJson(json['selectionRange']);
    if (name is! String || range == null || selectionRange == null) return null;
    return DartSymbol(
      name: name,
      kind: switch (json['kind']) {
        3 || 5 || 10 => DartSymbolKind.classLike,
        9 => DartSymbolKind.constructor,
        _ => DartSymbolKind.other,
      },
      range: range,
      selectionRange: selectionRange,
      children: listFromJson(json['children']),
    );
  }

  /// Parses a list of `DocumentSymbol`s; empty for `null`.
  static List<DartSymbol> listFromJson(Object? json) => <DartSymbol>[
    if (json is List)
      for (final entry in json) ?DartSymbol.fromJson(entry),
  ];

  /// The name; a constructor's is `Dog` or `Dog.named`.
  final String name;

  /// What it is.
  final DartSymbolKind kind;

  /// The whole declaration.
  final LspRange range;

  /// Its name in it (of a named constructor, only the part after the dot).
  final LspRange selectionRange;

  /// The declarations inside it.
  final List<DartSymbol> children;

  @override
  bool operator ==(Object other) =>
      other is DartSymbol &&
      other.name == name &&
      other.kind == kind &&
      other.range == range &&
      other.selectionRange == selectionRange &&
      listEquals(other.children, children);

  @override
  int get hashCode => Object.hash(name, kind, range, selectionRange, Object.hashAll(children));

  @override
  String toString() => 'DartSymbol($name, ${kind.name}, $range)';
}

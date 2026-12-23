import 'package:meta/meta.dart';

/// {@template dart_signature}
/// The signature of the call around the caret, as the parameter hints show it.
/// {@endtemplate}
@immutable
final class DartSignature {
  /// {@macro dart_signature}
  const DartSignature({
    required this.label,
    this.parameters = const <(int, int)>[],
    this.active,
    this.documentation,
  });

  /// Parses a `SignatureHelp` to its active signature; `null` when it has none.
  static DartSignature? fromJson(Object? json) {
    if (json is! Map) return null;
    final signatures = json['signatures'];
    if (signatures is! List || signatures.isEmpty) return null;
    final index = switch (json['activeSignature']) {
      final int index when index >= 0 && index < signatures.length => index,
      _ => 0,
    };
    final signature = signatures[index];
    if (signature is! Map) return null;
    final label = signature['label'];
    if (label is! String) return null;
    final parameters = _ranges(label, signature['parameters']);
    final active = json['activeParameter'];
    return DartSignature(
      label: label,
      parameters: parameters,
      // The server points past the last parameter when none is active.
      active: active is int && active >= 0 && active < parameters.length ? active : null,
      documentation: _firstParagraph(signature['documentation']),
    );
  }

  /// Where each parameter is in [label]. One that cannot be found keeps its place as an empty
  /// range, so the ones after it keep their index.
  static List<(int, int)> _ranges(String label, Object? parameters) {
    if (parameters is! List) return const <(int, int)>[];
    final ranges = <(int, int)>[];
    // A text is looked for inside the parentheses, after the parameter before it: `max(x, x)`.
    var from = label.indexOf('(') + 1;
    for (final parameter in parameters) {
      var range = (0, 0);
      switch (parameter is Map ? parameter['label'] : null) {
        case [final int start, final int end]
            when start >= 0 && start <= end && end <= label.length:
          range = (start, end);
          from = end;
        case final String text:
          final start = label.indexOf(text, from);
          if (start >= 0) {
            from = start + text.length;
            range = (start, from);
          }
      }
      ranges.add(range);
    }
    return ranges;
  }

  /// The first paragraph of a plain string or `MarkupContent`.
  static String? _firstParagraph(Object? documentation) {
    final text = switch (documentation) {
      final String text => text,
      {'value': final String value} => value,
      _ => '',
    };
    final paragraph = text.trim().split(RegExp(r'\n\s*\n')).first;
    return paragraph.isEmpty ? null : paragraph;
  }

  /// The whole signature, `f(int a, {int? b})`.
  final String label;

  /// The ranges of the parameters in [label]; `(0, 0)` for one that was not found there.
  final List<(int, int)> parameters;

  /// The index in [parameters] of the one being typed; `null` when none is.
  final int? active;

  /// The first paragraph of the documentation.
  final String? documentation;

  @override
  String toString() => 'DartSignature($label, $active)';
}

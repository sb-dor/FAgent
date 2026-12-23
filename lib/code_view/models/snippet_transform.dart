import 'package:meta/meta.dart';

/// {@template snippet_transform}
/// What a snippet does to the text of a stop or a variable before showing it, with the meaning it
/// has in VS Code: `/regex/format/options` in `${1/(.*)/${1:/upcase}/g}`.
/// {@endtemplate}
@immutable
final class SnippetTransform {
  const SnippetTransform._(this._pattern, this._format, {required this._everyMatch});

  /// Reads the transform in [body] whose expression begins at [start], up to and with the `}` that
  /// closes it; the transform and the offset after it, or `null` when it does not end.
  static (SnippetTransform, int)? read(String body, int start) {
    final reader = _TransformReader(body, start);
    final source = reader.expression();
    if (source == null) return null;
    final format = reader.format();
    if (format == null) return null;
    final options = reader.until('}');
    if (options == null) return null;
    return (
      SnippetTransform._(_compile(source, options), format, everyMatch: options.contains('g')),
      reader.offset,
    );
  }

  /// `null` for a broken expression.
  final RegExp? _pattern;
  final List<_FormatPart> _format;

  /// The option `g`: every match is replaced, not only the first.
  final bool _everyMatch;

  static RegExp? _compile(String source, String options) {
    try {
      return RegExp(
        source,
        caseSensitive: !options.contains('i'),
        multiLine: options.contains('m'),
        dotAll: options.contains('s'),
        unicode: options.contains('u'),
      );
    } on FormatException {
      return null;
    }
  }

  /// [text] with the match replaced by the format. A text that does not match stays as it is,
  /// unless the format says what to show without a group; so does any text when the expression is
  /// broken.
  String apply(String text) {
    final pattern = _pattern;
    if (pattern == null) return text;
    if (!pattern.hasMatch(text)) {
      return _format.any((part) => part is _Group && part.hasOtherwise) ? _formatted(null) : text;
    }
    return _everyMatch
        ? text.replaceAllMapped(pattern, _formatted)
        : text.replaceFirstMapped(pattern, _formatted);
  }

  String _formatted(Match? match) => _format.map((part) => part.format(match)).join();
}

/// A piece of the format of a [SnippetTransform].
sealed class _FormatPart {
  const _FormatPart();

  /// What it puts in for [match]; `null` when nothing matched.
  String format(Match? match);
}

final class _Literal extends _FormatPart {
  const _Literal(this.text);

  final String text;

  @override
  String format(Match? match) => text;
}

/// `$1`, `${1:/upcase}`, `${1:+then}`, `${1:-otherwise}` or `${1:?then:otherwise}`.
final class _Group extends _FormatPart {
  const _Group(this.index, {this.change, this.then, this.otherwise});

  final int index;

  /// The name after the slash, `upcase`.
  final String? change;

  /// Shown instead of a group that has text.
  final String? then;

  /// Shown for a group without text.
  final String? otherwise;

  bool get hasOtherwise => otherwise?.isNotEmpty ?? false;

  @override
  String format(Match? match) {
    final group = match == null || index > match.groupCount ? '' : match.group(index) ?? '';
    if (group.isEmpty) return otherwise ?? '';
    return switch (change) {
      'upcase' => group.toUpperCase(),
      'downcase' => group.toLowerCase(),
      'capitalize' => _capitalized(group),
      'camelcase' => _joined(group, firstLetter: (letter) => letter.toLowerCase()),
      'pascalcase' => _joined(group, firstLetter: (letter) => letter.toUpperCase()),
      _ => then ?? group,
    };
  }

  static String _capitalized(String word) => word[0].toUpperCase() + word.substring(1);

  /// The words of [text] (letters and digits) without what is between them, each with a capital;
  /// [firstLetter] says how the first one begins.
  static String _joined(String text, {required String Function(String letter) firstLetter}) {
    final words = RegExp('[A-Za-z0-9]+').allMatches(text).map((word) => word[0]!).toList();
    if (words.isEmpty) return text;
    final joined = words.map(_capitalized).join();
    return firstLetter(joined[0]) + joined.substring(1);
  }
}

/// Reads the parts of a transform one after the other.
final class _TransformReader {
  _TransformReader(this._body, this.offset);

  final String _body;

  /// Where the next part begins.
  int offset;

  static final RegExp _simpleGroup = RegExp(r'\$(\d+)|\$\{(\d+)\}');
  static final RegExp _bracedGroup = RegExp(r'\$\{(\d+):([/+?-]?)');

  /// The regular expression, up to its `/`. Only `\/` loses its backslash.
  String? expression() {
    final source = StringBuffer();
    while (offset < _body.length) {
      if (_body.startsWith(r'\/', offset)) {
        source.write('/');
        offset += 2;
      } else if (_body[offset] == r'\' && offset + 1 < _body.length) {
        source.write(_body.substring(offset, offset + 2));
        offset += 2;
      } else if (_body[offset] == '/') {
        offset++;
        return source.toString();
      } else {
        source.write(_body[offset]);
        offset++;
      }
    }
    return null;
  }

  /// The format, up to its `/`.
  List<_FormatPart>? format() {
    final parts = <_FormatPart>[];
    while (offset < _body.length) {
      if (_body[offset] == '/') {
        offset++;
        return parts;
      }
      final group = _body[offset] == r'$' ? _group() : null;
      parts.add(group ?? _Literal(_character()));
    }
    return null;
  }

  _Group? _group() {
    final simple = _simpleGroup.matchAsPrefix(_body, offset);
    if (simple != null) {
      offset = simple.end;
      return _Group(_number(simple[1] ?? simple[2]!));
    }
    final braced = _bracedGroup.matchAsPrefix(_body, offset);
    if (braced == null) return null;
    final start = offset;
    offset = braced.end;
    final index = _number(braced[1]!);
    final kind = braced[2]!;
    final then = kind == '?' ? until(':') : null;
    final rest = until('}');
    if (rest == null) {
      offset = start;
      return null;
    }
    return switch (kind) {
      '/' => _Group(index, change: rest),
      '+' => _Group(index, then: rest),
      '?' => _Group(index, then: then, otherwise: rest),
      _ => _Group(index, otherwise: rest),
    };
  }

  /// The text up to [end], which is skipped; `null` when it does not come.
  String? until(String end) {
    final text = StringBuffer();
    while (offset < _body.length) {
      if (_body[offset] == end) {
        offset++;
        return text.toString();
      }
      text.write(_character());
    }
    return null;
  }

  /// The next character; one that means something here can be written with a backslash.
  String _character() {
    if (_body[offset] == r'\' &&
        offset + 1 < _body.length &&
        r'\$}/:'.contains(_body[offset + 1])) {
      offset += 2;
      return _body[offset - 1];
    }
    return _body[offset++];
  }

  /// A number too long for an `int` is a group no expression has.
  static int _number(String digits) => int.tryParse(digits) ?? _noGroup;

  static const int _noGroup = 0x7fffffff;
}

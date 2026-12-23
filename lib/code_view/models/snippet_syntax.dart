import 'package:flutter_code_agent/code_view/models/snippet_transform.dart';
import 'package:meta/meta.dart';

/// A piece of a snippet's body as it is written, before variables and mirrors have their text.
@immutable
sealed class SnippetNode {
  const SnippetNode();
}

/// Plain text, its escapes resolved.
final class SnippetText extends SnippetNode {
  /// Creates the text [value].
  const SnippetText(this.value);

  /// What it shows.
  final String value;
}

/// `$1`, `${1:text}`, `${1|a,b|}` or `${1/regex/format/options}`.
final class SnippetPlaceholder extends SnippetNode {
  /// Creates a place of the stop [index].
  const SnippetPlaceholder(
    this.index, {
    this.children = const <SnippetNode>[],
    this.choices = const <String>[],
    this.transform,
  });

  /// The number of its stop.
  final int index;

  /// The text it brings, which may have other stops inside; the first option of a choice.
  final List<SnippetNode> children;

  /// The options of a choice.
  final List<String> choices;

  /// What it does to the text of its stop.
  final SnippetTransform? transform;
}

/// `$NAME`, `${NAME:default}` or `${NAME/regex/format/options}`.
final class SnippetVariable extends SnippetNode {
  /// Creates the variable [name].
  const SnippetVariable(this.name, {this.children = const <SnippetNode>[], this.transform});

  /// Its name, `TM_FILENAME`.
  final String name;

  /// Shown when nothing is known by that name.
  final List<SnippetNode> children;

  /// What it does to its value.
  final SnippetTransform? transform;
}

/// Reads the [body] of a snippet. `\$`, `\}` and `\\` are literal, and so is everything that only
/// looks like a stop or a variable; a stop that is not closed goes on to the end.
List<SnippetNode> parseSnippetBody(String body) => _BodyReader(body).nodes(nested: false);

final class _BodyReader {
  _BodyReader(this._body);

  final String _body;
  int _offset = 0;

  static final RegExp _simple = RegExp(r'\$(\d+|[A-Za-z_]\w*)');
  static final RegExp _braced = RegExp(r'\$\{(\d+|[A-Za-z_]\w*)');

  /// Reads up to the end, or up to the `}` that closes the stop it is in when [nested].
  List<SnippetNode> nodes({required bool nested}) {
    final nodes = <SnippetNode>[];
    final text = StringBuffer();
    while (_offset < _body.length && !(nested && _body[_offset] == '}')) {
      final node = _body[_offset] == r'$' ? _node() : null;
      if (node == null) {
        text.write(_character(r'\$}'));
        continue;
      }
      if (text.isNotEmpty) nodes.add(SnippetText(text.toString()));
      text.clear();
      nodes.add(node);
    }
    if (text.isNotEmpty) nodes.add(SnippetText(text.toString()));
    return nodes;
  }

  /// The stop or variable that begins here; `null`, and nothing read, when it is none.
  SnippetNode? _node() {
    final simple = _simple.matchAsPrefix(_body, _offset);
    if (simple != null) {
      _offset = simple.end;
      return _named(simple[1]!);
    }
    final braced = _braced.matchAsPrefix(_body, _offset);
    if (braced == null) return null;
    final name = braced[1]!;
    if (braced.end == _body.length) {
      _offset = braced.end;
      return _named(name);
    }
    switch (_body[braced.end]) {
      case '}':
        _offset = braced.end + 1;
        return _named(name);
      case ':':
        _offset = braced.end + 1;
        final children = nodes(nested: true);
        // Its `}`, or already the end of the body.
        _offset++;
        return _named(name, children: children);
      case '/':
        final read = SnippetTransform.read(_body, braced.end + 1);
        if (read == null) return null;
        _offset = read.$2;
        return _named(name, transform: read.$1);
      case '|' when int.tryParse(name) != null:
        _offset = braced.end + 1;
        final options = _options();
        return SnippetPlaceholder(
          int.parse(name),
          children: <SnippetNode>[SnippetText(options.first)],
          choices: options,
        );
      default:
        return null;
    }
  }

  SnippetNode _named(
    String name, {
    List<SnippetNode> children = const <SnippetNode>[],
    SnippetTransform? transform,
  }) => switch (int.tryParse(name)) {
    final index? => SnippetPlaceholder(index, children: children, transform: transform),
    null => SnippetVariable(name, children: children, transform: transform),
  };

  /// The options of a choice up to its `|}`, at least one.
  List<String> _options() {
    final options = <String>[];
    final option = StringBuffer();
    while (_offset < _body.length && !_body.startsWith('|}', _offset)) {
      if (_body[_offset] == ',') {
        options.add(option.toString());
        option.clear();
        _offset++;
      } else {
        option.write(_character(r'\,|'));
      }
    }
    _offset += 2;
    return options..add(option.toString());
  }

  /// The next character; one of [escapable] can be written with a backslash.
  String _character(String escapable) {
    if (_body[_offset] == r'\' &&
        _offset + 1 < _body.length &&
        escapable.contains(_body[_offset + 1])) {
      _offset += 2;
      return _body[_offset - 1];
    }
    return _body[_offset++];
  }
}

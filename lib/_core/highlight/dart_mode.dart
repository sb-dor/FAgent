import 'package:re_highlight/re_highlight.dart';

/// Words that are always keywords, except after a dot.
const List<String> _keywords = <String>[
  'abstract', 'as', 'class', 'const', 'covariant', 'deferred', 'dynamic', 'enum', 'export', //
  'extends', 'external', 'factory', 'false', 'final', 'implements', 'import', 'is', 'late',
  'library', 'null', 'required', 'static', 'super', 'this', 'true', 'typedef', 'var', 'void',
  'with',
];

/// Words of control flow, always keywords, except after a dot.
const List<String> _control = <String>[
  'assert', 'await', 'break', 'case', 'catch', 'continue', 'default', 'do', 'else', 'finally', //
  'for', 'if', 'in', 'new', 'rethrow', 'return', 'switch', 'throw', 'try', 'while', 'yield',
];

/// Keywords in their own place only: elsewhere they name things (`http.get(url)`, `Row(on: 1)`).
const List<String> _contextual = <String>[
  'base', 'extension', 'get', 'hide', 'interface', 'mixin', 'of', 'operator', 'part', 'sealed', //
  'set', 'show',
];

/// [_contextual] words of control flow.
const List<String> _contextualControl = <String>['async', 'on', 'sync', 'when'];

/// Types whose name begins with a small letter.
const List<String> _smallTypes = <String>['bool', 'double', 'int', 'num'];

/// Not in the middle of a name.
const String _start = r'(?<![\w$])';

/// Not in the middle of a name, but after the dot of `a.b`, `a?.b` or `a..b` (not of `...b`).
const String _afterDot = r'(?<=(?<!\.\.)\.)';

final String _reserved = <String>[..._keywords, ..._control, ..._smallTypes].join('|');
final String _placed = <String>[..._contextual, ..._contextualControl].join('|');

/// What follows a contextual word that is used as a name.
const String _nameFollows = r'(?:[.:(,;)\[\]?!]| =(?!>))';

/// A name that begins with a small letter and is not a keyword.
final String _name =
    '(?:$_afterDot|$_start(?!(?:$_reserved)(?![\\w\$])|(?:$_placed)(?![\\w\$])(?!$_nameFollows)))'
    r'[a-z_$][\w$]*';

/// The highlight rules of Dart. The ones of `re_highlight` know only keywords, literals and
/// comments; these also tell types, functions and variables apart by how they are written, so the
/// code looks as it does in VS Code: types begin with a capital, a function is followed by its
/// parentheses, any other name is a variable.
final Mode dartMode = Mode(
  name: 'Dart',
  refs: <String, Mode>{
    'comment': Mode(
      scope: 'comment',
      begin: r'/\*',
      end: r'\*/',
      contains: <Mode>[Mode(ref: 'comment')],
    ),
    'string': Mode(
      scope: 'string',
      variants: <Mode>[
        Mode(begin: "r'''", end: "'''"),
        Mode(begin: 'r"""', end: '"""'),
        // An unclosed string ends with its line: the rest of the file keeps its colors.
        Mode(begin: "r'", end: r"'|$"),
        Mode(begin: 'r"', end: r'"|$'),
        Mode(begin: "'''", end: "'''", contains: _inString),
        Mode(begin: '"""', end: '"""', contains: _inString),
        Mode(begin: "'", end: r"'|$", contains: _inString),
        Mode(begin: '"', end: r'"|$', contains: _inString),
      ],
    ),
    'interpolation': Mode(
      scope: 'subst',
      begin: r'\$\{',
      end: r'\}',
      keywords: _words,
      contains: <Mode>[
        Mode(ref: 'braces'),
        ..._code,
      ],
    ),
    'braces': Mode(
      begin: r'\{',
      end: r'\}',
      keywords: _words,
      contains: <Mode>[
        Mode(ref: 'braces'),
        ..._code,
      ],
    ),
  },
  keywords: _words,
  contains: _code,
);

final Map<String, dynamic> _words = <String, dynamic>{
  r'$pattern': r'[A-Za-z_$][\w$]*',
  'keyword': <String>[..._keywords, ..._contextual],
  'control': <String>[..._control, ..._contextualControl],
  'type': _smallTypes,
};

final List<Mode> _inString = <Mode>[
  Mode(begin: r'\\.'),
  Mode(scope: 'variable', begin: r'\$[A-Za-z_]\w*'),
  Mode(ref: 'interpolation'),
];

final List<Mode> _code = <Mode>[
  Mode(ref: 'string'),
  Mode(scope: 'comment', begin: '//', end: r'$'),
  Mode(ref: 'comment'),
  Mode(scope: 'meta', begin: r'@[A-Za-z_$][\w$]*(?:\.[\w$]+)*'),
  Mode(
    scope: 'number',
    begin: '$_start(?:0[xX][0-9a-fA-F_]+|[0-9][0-9_]*(?:\\.[0-9][0-9_]*)?(?:[eE][+-]?[0-9]+)?)',
  ),
  Mode(scope: 'type', begin: '$_start[_\$]*[A-Z][\\w\$]*'),
  // A function is followed by its parentheses, with the type arguments between them if any.
  Mode(scope: 'title', begin: '$_name(?=(?:<[\\w\\s\$,.?<>\\[\\]]*>)?\\()'),
  Mode(scope: 'variable', begin: _name),
];

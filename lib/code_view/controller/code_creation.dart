/// What stands before a name (and its import prefix) that is matched, not called.
final RegExp _caseBefore = RegExp(r'\bcase\s+([\w$]+\.)?$');

/// What stands before a name (and its import prefix) that is compared: no pattern starts there.
final RegExp _comparisonBefore = RegExp(r'[=!]=\s*([\w$]+\.)?$');

/// What stands after the closing bracket of a pattern: `=>`, `when` and `||` in a switch
/// expression, `=` (not `==`) and `in` where it declares variables.
final RegExp _patternAfter = RegExp(r'^\s*(=(?!=)|\|\||(when|in)\b)');

final RegExp _memberAfter = RegExp(r'^\.([\w$]+)');

/// Whether the class name at [start]–[end] of [line] creates an object: a call (type arguments
/// allowed), or one of the class's named [constructors] (the names after the dot; `new` always
/// counts), called or not. A pattern (`case Dog(…)`, `Dog(…) => …`, `final Dog(…) = …`) looks like
/// a call but creates nothing, and neither does a comment. Only this line is looked at.
bool isCreation(
  String line, {
  required int start,
  required int end,
  required Set<String> constructors,
}) {
  final before = line.substring(0, start);
  if (before.trimLeft().startsWith('//') || _caseBefore.hasMatch(before)) return false;
  var at = end;
  if (line.startsWith('<', at)) {
    final close = _closing(line, at, '<', '>');
    if (close == null) return false;
    at = close + 1;
  }
  if (_memberAfter.firstMatch(line.substring(at))?.group(1) case final member?) {
    return member == 'new' || constructors.contains(member);
  }
  if (!line.startsWith('(', at)) return false;
  if (_comparisonBefore.hasMatch(before)) return true;
  final close = _closing(line, at, '(', ')');
  // The call goes on below: what follows it is not known.
  return close == null || !_patternAfter.hasMatch(line.substring(close + 1));
}

/// Where the bracket [open] at [from] of [line] is closed, strings skipped; `null` when it is not
/// on this line.
int? _closing(String line, int from, String open, String close) {
  var depth = 0;
  String? quote;
  for (var i = from; i < line.length; i++) {
    final character = line[i];
    if (quote != null) {
      if (character == r'\') {
        i++;
      } else if (character == quote) {
        quote = null;
      }
    } else if (character == "'" || character == '"') {
      quote = character;
    } else if (character == open) {
      depth++;
    } else if (character == close && --depth == 0) {
      return i;
    }
  }
  return null;
}

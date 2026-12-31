/// Those of [messages] that have every word of [query] in any order and case, at most [limit].
List<String> searchMessages(List<String> messages, String query, {int limit = 8}) {
  final words = _wordsOf(query);
  return messages
      .where((message) {
        final text = message.toLowerCase();
        return words.every(text.contains);
      })
      .take(limit)
      .toList();
}

/// [message] on one line, from a little before the first word of [query] when that is far inside.
String excerpt(String message, String query) {
  final line = message.trim().replaceAll(RegExp(r'\s+'), ' ');
  final text = line.toLowerCase();
  final at = _wordsOf(query).map(text.indexOf).where((index) => index >= 0);
  final first = at.isEmpty ? 0 : at.reduce((a, b) => a < b ? a : b);
  // About a line of the list: up to there it is seen anyway.
  if (first < 80) return line;
  final space = line.indexOf(' ', first - 30);
  return '…${line.substring(space < first ? space + 1 : first)}';
}

List<String> _wordsOf(String query) =>
    query.toLowerCase().split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();

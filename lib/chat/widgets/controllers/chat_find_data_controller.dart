import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/chat/models/feed_grouping.dart';
import 'package:flutter_code_agent/chat/models/feed_match.dart';

/// What the user looks for in the feed of a chat and where it is.
class ChatFindDataController with ChangeNotifier {
  /// Creates it; [entries] gives the rows of the feed as they are now.
  ChatFindDataController({required this._entries, this._projectRoot});

  final ValueGetter<List<FeedEntry>> _entries;
  final ValueGetter<String>? _projectRoot;

  bool _isOpen = false;
  String _query = '';
  List<FeedMatch> _matches = const <FeedMatch>[];
  int _index = 0;
  int _jumps = 0;

  /// Whether the bar is shown.
  bool get isOpen => _isOpen;

  /// The text looked for; kept while the bar is closed.
  String get query => _query;

  /// The rows that have it, the newest first; empty while the bar is closed.
  List<FeedMatch> get matches => _matches;

  /// Which of the [matches] is the [current] one.
  int get index => _index;

  /// The match the feed marks.
  FeedMatch? get current => _matches.isEmpty ? null : _matches[_index];

  /// Grows whenever the feed has to go to [current]; not when the chat only went on.
  int get jumps => _jumps;

  /// Shows the bar, with the last text.
  void open() {
    if (_isOpen) return;
    _isOpen = true;
    search(_query);
  }

  /// Hides the bar and the mark.
  void close() {
    if (!_isOpen) return;
    _isOpen = false;
    _matches = const <FeedMatch>[];
    _index = 0;
    notifyListeners();
  }

  /// Looks for [query], from the newest message on.
  void search(String query) {
    _query = query;
    _matches = _find();
    _index = 0;
    _jumps++;
    notifyListeners();
  }

  /// Goes to the next older match, after the oldest one to the newest.
  void next() => _step(1);

  /// Goes to the next newer match, after the newest one to the oldest.
  void previous() => _step(-1);

  void _step(int by) {
    if (_matches.isEmpty) return;
    _index = (_index + by) % _matches.length;
    _jumps++;
    notifyListeners();
  }

  /// The feed has changed: looks again and stays on the current match.
  void refresh() {
    if (!_isOpen || _query.isEmpty) return;
    final matches = _find();
    if (listEquals(matches, _matches)) return;
    final seq = current?.seq;
    _matches = matches;
    final index = matches.indexWhere((match) => match.seq == seq);
    _index = index == -1 ? 0 : index;
    notifyListeners();
  }

  List<FeedMatch> _find() => _query.isEmpty
      ? const <FeedMatch>[]
      : findInFeed(_entries(), _query, projectRoot: _projectRoot?.call());
}

import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/_core/utils/line_diff.dart';
import 'package:flutter_code_agent/change_comments/models/change_comment.dart';

/// {@template change_comments_draft}
/// The comments on the changes of one chat that the agent has not got yet, one for a line at most,
/// and the one being written.
/// {@endtemplate}
class ChangeCommentsDraft extends ChangeNotifier {
  /// {@macro change_comments_draft}
  ChangeCommentsDraft();

  /// The text of the comment being written.
  final TextEditingController field = TextEditingController();

  final Map<DiffPlace, ChangeComment> _comments = <DiffPlace, ChangeComment>{};
  DiffPlace? _opened;
  List<DiffLine> _excerpt = const <DiffLine>[];

  /// The comments, in the order they were added.
  List<ChangeComment> get comments => List<ChangeComment>.unmodifiable(_comments.values);

  /// The line whose comment is being written.
  DiffPlace? get opened => _opened;

  /// The comment on the line at [place].
  ChangeComment? at(DiffPlace place) => _comments[place];

  /// How many comments the file [path] has.
  int countOf(String path) => _comments.keys.where((place) => place.path == path).length;

  /// The files that have a comment, or get one now.
  Set<String> get paths => <String>{for (final place in _comments.keys) place.path, ?_opened?.path};

  /// The lines of the file [path] that have a comment, or get one now.
  Set<DiffPlace> placesIn(String path) => <DiffPlace>{
    for (final place in _comments.keys)
      if (place.path == path) place,
    if (_opened case final place? when place.path == path) place,
  };

  /// Opens the field at [place], a line of the diff [lines], with the comment it has. What was being
  /// written at another line is added there.
  void open(DiffPlace place, List<DiffLine> lines) => _open(place, excerptOf(lines, place.line));

  /// Opens the field with [comment], also when its line is gone.
  void edit(ChangeComment comment) => _open(comment.place, comment.excerpt);

  void _open(DiffPlace place, List<DiffLine> excerpt) {
    if (place == _opened) return;
    _keepWritten();
    _opened = place;
    _excerpt = excerpt;
    field.text = _comments[place]?.text ?? '';
    notifyListeners();
  }

  /// Adds what the agent has [found], below what the line has already.
  void addOfAgent(ChangeComment found) {
    final place = found.place;
    String joined(String text) => text.trim().isEmpty ? found.text : '$text\n${found.text}';
    final comment = _comments[place];
    if (comment != null && comment.text.contains(found.text)) return;
    _comments[place] = ChangeComment(
      place: place,
      excerpt: found.excerpt,
      text: joined(comment?.text ?? ''),
      isOfAgent: comment?.isOfAgent ?? true,
    );
    // What is being written replaces the comment once it is added; the caret stays where it is.
    if (place == _opened) field.value = field.value.copyWith(text: joined(field.text));
    notifyListeners();
  }

  /// Adds the comment being written and closes the field. An empty one is not added, and deletes the
  /// comment there was.
  void submit() {
    if (_opened == null) return;
    _keepWritten();
    notifyListeners();
  }

  void _keepWritten() {
    if (_opened case final place?) {
      final text = field.text.trim();
      text.isEmpty
          ? _comments.remove(place)
          : _comments[place] = ChangeComment(
              place: place,
              excerpt: _excerpt,
              text: text,
              isOfAgent: switch (_comments[place]) {
                final comment? => comment.isOfAgent && comment.text == text,
                null => false,
              },
            );
    }
    _close();
  }

  void _close() {
    _opened = null;
    field.clear();
  }

  /// Closes the field and leaves the comment as it was.
  void close() {
    if (_opened == null) return;
    _close();
    notifyListeners();
  }

  /// Deletes the comment on the line at [place].
  void remove(DiffPlace place) {
    if (_comments.remove(place) != null) notifyListeners();
  }

  /// Deletes every comment.
  void clear() {
    _comments.clear();
    _close();
    notifyListeners();
  }

  /// The comments, the one being written too, which are no longer here afterwards.
  List<ChangeComment> take() {
    _keepWritten();
    final taken = comments;
    clear();
    return taken;
  }

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }
}

/// The [ChangeCommentsDraft] of every chat, as long as the window lives.
final class ChangeCommentsDrafts {
  final Map<int, ChangeCommentsDraft> _drafts = <int, ChangeCommentsDraft>{};

  /// The comments in chat [sessionId].
  ChangeCommentsDraft of(int sessionId) => _drafts.putIfAbsent(sessionId, ChangeCommentsDraft.new);

  /// Drops all of them.
  void dispose() {
    for (final draft in _drafts.values) {
      draft.dispose();
    }
    _drafts.clear();
  }
}

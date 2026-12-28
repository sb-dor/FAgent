import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';

/// {@template commit_draft}
/// The commit being prepared in one chat: the message, and the files the user added or left out.
/// {@endtemplate}
class CommitDraft extends ChangeNotifier {
  /// {@macro commit_draft}
  CommitDraft() {
    message.addListener(notifyListeners);
  }

  /// The message.
  final TextEditingController message = TextEditingController();

  /// What the user chose against [_isChosenAtFirst], by path.
  final Map<String, bool> _choices = <String, bool>{};

  /// Whether [file] goes into the commit. Without a choice of the user that is a file [ofChat].
  bool isSelected(GitFile file, {required bool ofChat}) =>
      !file.isConflict && (_choices[file.path] ?? _isChosenAtFirst(file, ofChat));

  static bool _isChosenAtFirst(GitFile file, bool ofChat) => ofChat && !file.isSecret;

  /// Adds [file] or leaves it out.
  void toggle(GitFile file, {required bool ofChat}) {
    if (file.isConflict) return;
    _choices[file.path] = !isSelected(file, ofChat: ofChat);
    notifyListeners();
  }

  /// Starts over: the commit is made.
  void clear() {
    _choices.clear();
    message.text.isEmpty ? notifyListeners() : message.clear();
  }

  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }
}

/// The [CommitDraft] of every chat, as long as the window lives.
final class CommitDrafts {
  final Map<Object, CommitDraft> _drafts = <Object, CommitDraft>{};

  /// The draft of [sessionId], or of project [projectId] while no chat is open.
  CommitDraft of({required int projectId, required int? sessionId}) =>
      _drafts.putIfAbsent((projectId: projectId, sessionId: sessionId), CommitDraft.new);

  /// Drops all drafts.
  void dispose() {
    for (final draft in _drafts.values) {
      draft.dispose();
    }
    _drafts.clear();
  }
}

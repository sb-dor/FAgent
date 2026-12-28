import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/pull_request/models/pull_request_draft.dart';

/// {@template pull_request_form}
/// The fields of a pull request. Notifies when one of them changes.
/// {@endtemplate}
class PullRequestForm with ChangeNotifier {
  /// {@macro pull_request_form}
  PullRequestForm({required this.changes}) {
    base.text = changes.mainBranch ?? '';
    for (final field in _fields) {
      field.addListener(notifyListeners);
    }
  }

  /// The repository.
  final GitChanges changes;

  /// The title.
  final TextEditingController title = TextEditingController();

  /// The description.
  final TextEditingController body = TextEditingController();

  /// The branch it goes into.
  final TextEditingController base = TextEditingController();

  /// The name of the new branch; used only when [needsBranch].
  final TextEditingController branch = TextEditingController();

  List<TextEditingController> get _fields => <TextEditingController>[title, body, base, branch];

  /// The commits are on the main branch, or on none.
  bool get needsBranch => changes.isOnMain;

  /// The new branch, if there has to be one.
  String? get newBranch => needsBranch ? branch.text.trim() : null;

  /// Everything needed is there. The description may be empty; the title is needed only
  /// [withTitle], when it is not written on the page of the site.
  bool isComplete({required bool withTitle}) =>
      (!withTitle || title.text.trim().isNotEmpty) &&
      base.text.trim().isNotEmpty &&
      (!needsBranch || branch.text.trim().isNotEmpty) &&
      !isSameBranch;

  /// The new branch would be the one the pull request goes into, or the one the commits are on.
  bool get isSameBranch {
    final name = branch.text.trim();
    if (!needsBranch || name.isEmpty) return false;
    return name == base.text.trim() || name == changes.mainBranch || name == changes.branch;
  }

  /// Starts with [draft].
  void fill(PullRequestDraft draft) {
    title.text = draft.title;
    body.text = draft.body;
    branch.text = branchNameFor(draft.title);
  }

  @override
  void dispose() {
    for (final field in _fields) {
      field.dispose();
    }
    super.dispose();
  }
}

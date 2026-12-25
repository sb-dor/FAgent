import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/project_changes.dart';
import 'package:flutter_code_agent/code_view/models/project_change.dart';
import 'package:flutter_code_agent/code_view/models/rename_message.dart';
import 'package:flutter_code_agent/code_view/models/rename_plan.dart';

/// {@template project_renames}
/// Makes the renames of one project and their undo, and keeps what there is to say about them: a
/// [message] and what was [undone] for a while, and a [failure] until it is closed. They are here
/// whether the code is shown or not, so that nothing is lost while the chat or another project is.
/// {@endtemplate}
final class ProjectRenames extends ChangeNotifier {
  /// {@macro project_renames}
  ProjectRenames(this._changes);

  final ProjectChanges _changes;

  /// How long a [message] stays that offers the undo or names files.
  static const Duration messageDuration = Duration(seconds: 10);

  /// How long [RenameOutdated] and [undone] stay, which have nothing to read twice.
  static const Duration shortDuration = Duration(seconds: 2);

  /// What to say for a while.
  RenameMessage? get message => _message;
  RenameMessage? _message;
  Timer? _timer;

  /// What the last undo or redo did in files that are not in view, for a short while. Beside the
  /// [message] and not in its place: that can name files to look at.
  RenameUndone? get undone => _undone;
  RenameUndone? _undone;
  Timer? _undoneTimer;

  /// Files were left half changed: they have to be corrected by hand.
  RenameRefused? get failure => _failure;
  RenameRefused? _failure;

  bool _disposed = false;

  /// Makes the rename of [plan], with the new name of its file when [renameFile] says so. One that
  /// changed only the text of the file [shown] is in view and gets no message.
  Future<void> make(RenamePlan plan, {required bool renameFile, required String shown}) async {
    final change = plan.change(renameFile: renameFile);
    final (:refusal, :unsaved) = await _changes.apply(change);
    if (refusal != null) return _refused(refusal, isUndo: false);
    if (change.files.every((step) => step.from == shown && step.to == shown)) return;
    _say(
      RenameDone(
        change,
        places: plan.files.fold(0, (sum, file) => sum + file.places),
        files: plan.files.length,
        unsaved: unsaved,
      ),
    );
  }

  /// Takes [change] back in all its files, or makes it again with [redo]; `false` when that was
  /// refused. [shown] is the file in front: when its key was about this change, the next one is the
  /// editor's then.
  Future<bool> undo(ProjectChange change, {required bool redo, CodeDocument? shown}) async {
    if (_changes.busy) return false;
    final front = shown?.path;
    // "Undo" in the message can be about other files than the one in front, or that was edited
    // since: its next ⌘Z is about something else and stays as it is.
    final isOfKey =
        shown != null &&
        identical(redo ? _changes.redoable(shown) : _changes.undoable(shown), change);
    final (:refusal, unsaved: _) = await (redo ? _changes.redo(change) : _changes.undo(change));
    if (_disposed) return refusal == null;
    // Its "Undo" has nothing to do any more; why it was not undone comes in its place.
    if (_message case RenameDone(change: final done) when !redo && identical(done, change)) {
      _hide();
    }
    if (refusal == null) {
      if (change.files.any((step) => (redo ? step.from : step.to) != front)) {
        _sayUndone(RenameUndone(files: change.files.length, isRedo: redo));
      }
      return true;
    }
    if (isOfKey) _changes.release(shown, change);
    _refused(refusal, isUndo: !redo);
    return false;
  }

  /// Says that the code changed before a rename could be made.
  void sayOutdated() => _say(const RenameOutdated());

  /// Closes the [failure].
  void closeFailure() {
    _failure = null;
    notifyListeners();
  }

  void _refused(ProjectChangeRefusal refusal, {required bool isUndo}) {
    switch (refusal) {
      case FilesChanged(paths: []):
        // Another change is being made, or the project was closed.
        break;
      case WriteFailed(:final notPutBack) when notPutBack.isNotEmpty:
        if (_disposed) return;
        _failure = RenameRefused(refusal, isUndo: isUndo);
        notifyListeners();
      case FilesChanged() || FileExists() || WriteFailed(changedMeanwhile: true) when !isUndo:
        sayOutdated();
      case FilesChanged() || FileExists() || WriteFailed():
        _say(RenameRefused(refusal, isUndo: isUndo));
    }
  }

  void _say(RenameMessage message) {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(message is RenameOutdated ? shortDuration : messageDuration, _hide);
    _message = message;
    // It is about what was before.
    _undoneTimer?.cancel();
    _undone = null;
    notifyListeners();
  }

  void _sayUndone(RenameUndone undone) {
    _undoneTimer?.cancel();
    _undoneTimer = Timer(shortDuration, () {
      _undone = null;
      notifyListeners();
    });
    _undone = undone;
    notifyListeners();
  }

  void _hide() {
    _timer?.cancel();
    _message = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _undoneTimer?.cancel();
    super.dispose();
  }
}

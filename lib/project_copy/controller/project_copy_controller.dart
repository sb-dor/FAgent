import 'dart:async';

import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/utils/error_util.dart';
import 'package:flutter_code_agent/project_copy/data/project_copy_repository.dart';
import 'package:flutter_code_agent/project_copy/models/chat_place.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'project_copy_controller.freezed.dart';

/// What a chat has to say about its copy: the [error] that kept it from being made or removed, or
/// the [warning] of `flutter pub get` in one that was made.
typedef CopyNote = ({Object? error, String? warning});

@freezed
sealed class ProjectCopyState with _$ProjectCopyState {
  /// The chats a copy is being made or removed for, and the notes of the others.
  const factory ProjectCopyState({
    @Default(<int, CopyWork>{}) Map<int, CopyWork> working,
    @Default(<int, CopyNote>{}) Map<int, CopyNote> notes,
  }) = _ProjectCopyState;
}

/// Makes copies of projects for the chats of the window, several at a time but one per chat.
final class ProjectCopyController extends StateController<ProjectCopyState> {
  /// Creates the controller.
  ProjectCopyController({required this._repository, super.initialState = const ProjectCopyState()});

  final IProjectCopyRepository _repository;

  /// Gives chat [sessionId] a copy of its project.
  void make(int sessionId) =>
      _run(sessionId, CopyWork.making, () async => (await _repository.make(sessionId)).warning);

  /// Puts chat [sessionId] back into its project.
  void leave(int sessionId) => _run(sessionId, CopyWork.removing, () async {
    await _repository.leave(sessionId);
    return null;
  });

  void _run(int sessionId, CopyWork work, Future<String?> Function() action) {
    if (state.working.containsKey(sessionId)) return;
    setState(
      state.copyWith(
        working: <int, CopyWork>{...state.working, sessionId: work},
        notes: _without(sessionId),
      ),
    );
    handle(() async {
      final warning = await action();
      _end(sessionId, warning == null ? null : (error: null, warning: warning));
    }, error: (error, stackTrace) async => _end(sessionId, (error: error, warning: null))).ignore();
  }

  void _end(int sessionId, CopyNote? note) => setState(
    state.copyWith(
      working: <int, CopyWork>{...state.working}..remove(sessionId),
      notes: <int, CopyNote>{..._without(sessionId), sessionId: ?note},
    ),
  );

  Map<int, CopyNote> _without(int sessionId) => <int, CopyNote>{...state.notes}..remove(sessionId);

  /// Takes the note of chat [sessionId] away.
  void dismiss(int sessionId) => setState(state.copyWith(notes: _without(sessionId)));

  /// Names the branch of copy [projectId] by the first [message] of its chat. A failure is only
  /// logged: the message must go out.
  Future<void> nameBranch(int projectId, String message) async {
    try {
      await _repository.nameBranch(projectId, message);
    } on Exception catch (error, stackTrace) {
      unawaited(
        ErrorUtil.logError(error, stackTrace, hint: 'the branch of a copy keeps its number'),
      );
    }
  }
}

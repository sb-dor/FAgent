import 'package:control/control.dart';
import 'package:flutter_code_agent/turn_restore/data/turn_restore_repository.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_preview.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'turn_restore_controller.freezed.dart';

@freezed
sealed class TurnRestoreState with _$TurnRestoreState {
  const factory TurnRestoreState.initial() = TurnRestore$InitialState;

  const factory TurnRestoreState.inProgress() = TurnRestore$InProgressState;

  const factory TurnRestoreState.error({Object? error}) = TurnRestore$ErrorState;

  /// The files to choose from.
  const factory TurnRestoreState.loaded(RestorePreview preview) = TurnRestore$LoadedState;

  /// The files are back, but for [failed] (path → reason).
  const factory TurnRestoreState.completed(Map<String, String> failed) = TurnRestore$CompletedState;
}

/// Takes the changes of a turn, or an earlier restore, back.
final class TurnRestoreController extends StateController<TurnRestoreState>
    with DroppableControllerHandler {
  TurnRestoreController({
    required this._repository,
    super.initialState = const TurnRestoreState.initial(),
  });

  final ITurnRestoreRepository _repository;

  /// Lists the files that go back to before event [seq] of chat [sessionId].
  ///
  /// With [restoreIfPlain] they go back at once when there is nothing to decide.
  void load(int sessionId, int seq, {bool restoreIfPlain = false}) => handle(() async {
    setState(const TurnRestoreState.inProgress());
    final preview = await _repository.preview(sessionId, seq);
    setState(
      restoreIfPlain && preview.isPlain
          ? TurnRestoreState.completed(
              await _repository.restore(preview, <String>{
                for (final entry in preview.entries) entry.path,
              }),
            )
          : TurnRestoreState.loaded(preview),
    );
  }, error: (error, stackTrace) async => setState(TurnRestoreState.error(error: error)));

  /// Brings the files [paths] of [preview] back.
  void restore(RestorePreview preview, Set<String> paths) => handle(() async {
    setState(const TurnRestoreState.inProgress());
    setState(TurnRestoreState.completed(await _repository.restore(preview, paths)));
  }, error: (error, stackTrace) async => setState(TurnRestoreState.error(error: error)));
}

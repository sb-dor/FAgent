import 'package:control/control.dart';
import 'package:flutter_code_agent/snippets/data/snippets_repository.dart';
import 'package:flutter_code_agent/snippets/models/snippet_library.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'snippets_controller.freezed.dart';

@freezed
sealed class SnippetsState with _$SnippetsState {
  /// The user's file was not read yet.
  const factory SnippetsState.initial() = Snippets$InitialState;

  /// The user's file is being opened.
  const factory SnippetsState.inProgress({required UserSnippets file}) = Snippets$InProgressState;

  /// The user's file could not be opened.
  const factory SnippetsState.error({required UserSnippets file, required Object error}) =
      Snippets$ErrorState;

  const factory SnippetsState.completed({required UserSnippets file}) = Snippets$CompletedState;
}

/// What a state knows of the user's file.
extension SnippetsStateX on SnippetsState {
  /// The state of the user's file; `null` before it was read.
  UserSnippets? get file => switch (this) {
    Snippets$InitialState() => null,
    Snippets$InProgressState(:final file) ||
    Snippets$ErrorState(:final file) ||
    Snippets$CompletedState(:final file) => file,
  };
}

/// The user's snippet file in Settings: what is in it now, and opening it.
final class SnippetsController extends StateController<SnippetsState>
    with DroppableControllerHandler {
  SnippetsController({
    required this._repository,
    super.initialState = const SnippetsState.initial(),
  }) {
    _repository.library.addListener(_onLibrary);
  }

  final ISnippetsRepository _repository;

  /// Reads the snippets if nothing did yet; from then on the state follows the user's file.
  ///
  /// Not through [handle], which would drop an [openUserFile] meanwhile; the repository never
  /// throws here.
  Future<void> load() async {
    await _repository.load();
    if (!isDisposed) _onLibrary();
  }

  /// Opens the user's file in the system's editor and creates it when it is missing.
  void openUserFile() => handle(() async {
    setState(SnippetsState.inProgress(file: _file));
    await _repository.openUserFile();
    setState(SnippetsState.completed(file: _file));
  }, error: (error, stackTrace) async => setState(SnippetsState.error(file: _file, error: error)));

  UserSnippets get _file => _repository.library.value.file;

  void _onLibrary() => setState(
    state is Snippets$InProgressState
        ? SnippetsState.inProgress(file: _file)
        : SnippetsState.completed(file: _file),
  );

  @override
  void dispose() {
    _repository.library.removeListener(_onLibrary);
    super.dispose();
  }
}

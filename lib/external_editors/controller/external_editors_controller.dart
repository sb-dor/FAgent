import 'package:control/control.dart';
import 'package:flutter_code_agent/external_editors/data/external_editors_repository.dart';
import 'package:flutter_code_agent/external_editors/models/external_editor.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'external_editors_controller.freezed.dart';

/// The editors that are installed, and how the last opening went.
@freezed
sealed class ExternalEditorsState with _$ExternalEditorsState {
  /// Nothing went wrong.
  const factory ExternalEditorsState.ready(List<ExternalEditor> installed) =
      ExternalEditors$ReadyState;

  /// The last project was not opened, because of [error].
  const factory ExternalEditorsState.error(List<ExternalEditor> installed, Object error) =
      ExternalEditors$ErrorState;
}

/// Opens projects in the other editors of the computer.
final class ExternalEditorsController extends StateController<ExternalEditorsState>
    with SequentialControllerHandler {
  /// Creates the controller.
  ExternalEditorsController({
    required this._repository,
    super.initialState = const ExternalEditorsState.ready(<ExternalEditor>[]),
  });

  final IExternalEditorsRepository _repository;

  /// The installed editors that can open the project at [folder].
  List<ExternalEditor> editorsFor(String folder) => <ExternalEditor>[
    for (final editor in state.installed)
      if (_repository.canOpen(editor, folder)) editor,
  ];

  /// Looks which editors there are.
  void load() => handle(
    () async => setState(ExternalEditorsState.ready(await _repository.installed())),
    error: (error, stackTrace) async =>
        setState(ExternalEditorsState.error(state.installed, error)),
  );

  /// Opens the project at [folder] in [editor].
  void open(ExternalEditor editor, String folder) => handle(
    () async {
      await _repository.open(editor, folder);
      setState(ExternalEditorsState.ready(state.installed));
    },
    error: (error, stackTrace) async =>
        setState(ExternalEditorsState.error(state.installed, error)),
  );
}

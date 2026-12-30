import 'package:control/control.dart';
import 'package:flutter_code_agent/chat_export/data/chat_export_repository.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_export_controller.freezed.dart';

/// Where the export of a chat stands.
@freezed
sealed class ChatExportState with _$ChatExportState {
  /// Nothing was exported.
  const factory ChatExportState.idle() = ChatExport$IdleState;

  /// The page is being made.
  const factory ChatExportState.inProgress() = ChatExport$InProgressState;

  /// [markdown] is to be copied.
  const factory ChatExportState.ready(String markdown) = ChatExport$ReadyState;

  /// The page is in the file at [path].
  const factory ChatExportState.saved(String path) = ChatExport$SavedState;

  /// It failed with [error].
  const factory ChatExportState.error(Object error) = ChatExport$ErrorState;
}

/// Takes a chat out of the app as Markdown.
final class ChatExportController extends StateController<ChatExportState>
    with DroppableControllerHandler {
  /// Creates the controller.
  ChatExportController({
    required this._repository,
    super.initialState = const ChatExportState.idle(),
  });

  final IChatExportRepository _repository;

  /// The name of a file for the chat named [title].
  String fileName(String title) => _repository.fileName(title);

  /// Makes the page of chat [sessionId] to copy.
  void copy(int sessionId, ExportNames names) =>
      _make(() async => ChatExportState.ready(await _repository.markdown(sessionId, names)));

  /// Writes the page of chat [sessionId] to the file at [path].
  void save(int sessionId, ExportNames names, String path) => _make(() async {
    await _repository.save(path, await _repository.markdown(sessionId, names));
    return ChatExportState.saved(path);
  });

  void _make(Future<ChatExportState> Function() work) => handle(() async {
    setState(const ChatExportState.inProgress());
    setState(await work());
  }, error: (error, stackTrace) async => setState(ChatExportState.error(error)));
}

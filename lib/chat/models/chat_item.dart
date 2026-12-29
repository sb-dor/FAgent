import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_code_agent/_core/acp/question_form.dart';
import 'package:flutter_code_agent/chat/models/app_action.dart';
import 'package:flutter_code_agent/chat/models/turn_usage.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_plan.dart';
import 'package:meta/meta.dart';

/// One entry of the chat feed, folded from the journal by `ChatTranscript`.
@immutable
sealed class ChatItem {
  const ChatItem(this.seq);

  /// `seq` of the journal event that created the item (stable list key).
  final int seq;
}

/// A prompt the user sent.
final class UserMessageItem extends ChatItem {
  /// Creates a user message.
  const UserMessageItem(
    super.seq, {
    required this.text,
    this.resources = const <String>[],
    this.images = const <MessageImage>[],
  });

  /// Prompt text.
  final String text;

  /// Paths or URIs of attached files (`resource_link`).
  final List<String> resources;

  /// The images sent with the prompt (ACP `image` blocks), in order.
  final List<MessageImage> images;
}

/// {@template message_image}
/// An image of a user message, as its ACP `image` block carries it in the journal.
/// {@endtemplate}
@immutable
final class MessageImage {
  /// {@macro message_image}
  const MessageImage({required this.mimeType, required this.data, this.isThumbnail = false});

  /// `image/png`, `image/jpeg`, …
  final String mimeType;

  /// The image, base64-encoded.
  final String data;

  /// [data] is the app's small copy of the image; the agent got the full one.
  final bool isThumbnail;

  /// The decoded [data]; `null` when it is not base64. Decoded once per image for the whole app:
  /// the feed is folded again on every event, so the same image comes back in new objects.
  Uint8List? get bytes => _decoded.of(data);

  static final _DecodedImages _decoded = _DecodedImages();

  @override
  bool operator ==(Object other) =>
      other is MessageImage &&
      other.mimeType == mimeType &&
      other.data == data &&
      other.isThumbnail == isThumbnail;

  @override
  int get hashCode => Object.hash(mimeType, data, isThumbnail);
}

/// The decoded bytes of the latest [_limit] images by their base64 text.
final class _DecodedImages {
  static const int _limit = 64;

  // Insertion order is use order: a hit moves to the end, the first entry is the oldest.
  final Map<String, Uint8List?> _bytes = <String, Uint8List?>{};

  Uint8List? of(String data) {
    if (_bytes.containsKey(data)) return _bytes[data] = _bytes.remove(data);
    Uint8List? bytes;
    try {
      bytes = base64Decode(data);
    } on FormatException {
      bytes = null;
    }
    _bytes[data] = bytes;
    if (_bytes.length > _limit) _bytes.remove(_bytes.keys.first);
    return bytes;
  }
}

/// Agent reply text (Markdown), merged from chunks with the same message id.
final class AgentMessageItem extends ChatItem {
  /// Creates an agent message.
  const AgentMessageItem(super.seq, {required this.text, this.messageId});

  /// Markdown text so far.
  final String text;

  /// ACP `messageId`, when the agent sends one.
  final String? messageId;
}

/// Agent reasoning (shown collapsed).
final class AgentThoughtItem extends ChatItem {
  /// Creates a thought.
  const AgentThoughtItem(super.seq, {required this.text, this.messageId, this.duration});

  /// Thought text so far.
  final String text;

  /// ACP `messageId`, when the agent sends one.
  final String? messageId;

  /// Time between the first and the last chunk; `null` for a single chunk.
  final Duration? duration;
}

/// Content of a tool call.
@immutable
sealed class ToolContent {
  const ToolContent();
}

/// Plain text produced by a tool.
final class ToolTextContent extends ToolContent {
  /// Creates text content.
  const ToolTextContent(this.text);

  /// The text.
  final String text;
}

/// A file change; [oldText] is `null` for a new file.
final class ToolDiffContent extends ToolContent {
  /// Creates a diff.
  const ToolDiffContent({required this.path, required this.newText, this.oldText});

  /// Absolute path of the file.
  final String path;

  /// Text before the change, `null` when the file is new.
  final String? oldText;

  /// Text after the change.
  final String newText;
}

/// A tool call (read, edit, run a command…), updated in place as it runs.
final class ToolCallItem extends ChatItem {
  /// Creates a tool call.
  const ToolCallItem(
    super.seq, {
    required this.toolCallId,
    required this.title,
    this.kind,
    this.status = 'pending',
    this.content = const <ToolContent>[],
    this.locations = const <String>[],
    this.rawOutput,
    this.parentToolCallId,
  });

  /// ACP `toolCallId`.
  final String toolCallId;

  /// Human-readable title.
  final String title;

  /// ACP tool kind (`read`, `edit`, `execute`, …).
  final String? kind;

  /// `pending`, `in_progress`, `completed` or `failed`.
  final String status;

  /// Text and diffs.
  final List<ToolContent> content;

  /// Files the tool touches.
  final List<String> locations;

  /// Raw tool output, shown on demand.
  final String? rawOutput;

  /// `toolCallId` of the call that started the subagent this call belongs to; `null` for a call of
  /// the agent itself.
  final String? parentToolCallId;

  /// Diffs among [content].
  Iterable<ToolDiffContent> get diffs => content.whereType<ToolDiffContent>();

  /// Copy with the fields an update carries.
  ToolCallItem merge({
    String? title,
    String? kind,
    String? status,
    List<ToolContent>? content,
    List<String>? locations,
    String? rawOutput,
    String? parentToolCallId,
  }) => ToolCallItem(
    seq,
    toolCallId: toolCallId,
    title: title ?? this.title,
    kind: kind ?? this.kind,
    status: status ?? this.status,
    content: content ?? this.content,
    locations: locations ?? this.locations,
    rawOutput: rawOutput ?? this.rawOutput,
    parentToolCallId: parentToolCallId ?? this.parentToolCallId,
  );
}

/// One step of the agent's plan.
@immutable
final class PlanEntry {
  /// Creates a plan entry.
  const PlanEntry({required this.content, required this.status});

  /// What the step does.
  final String content;

  /// `pending`, `in_progress` or `completed`.
  final String status;
}

/// The agent's current plan (replaced by later plan updates of the turn).
final class PlanItem extends ChatItem {
  /// Creates a plan.
  const PlanItem(super.seq, {required this.entries});

  /// Steps in order.
  final List<PlanEntry> entries;
}

/// An option the agent offers in a permission request.
@immutable
final class PermissionOptionView {
  /// Creates an option.
  const PermissionOptionView({required this.optionId, required this.name, required this.kind});

  /// `optionId` to answer with.
  final String optionId;

  /// Button label.
  final String name;

  /// `allow_once`, `allow_always`, `reject_once` or `reject_always`.
  final String kind;

  /// Whether the option allows the action.
  bool get allows => kind.startsWith('allow');
}

/// State of a permission request in the feed.
enum PermissionState {
  /// Waiting for the user.
  pending,

  /// The user picked an option.
  selected,

  /// Cancelled (Stop, the agent withdrew it, the app closed).
  cancelled,

  /// Left open when the app stopped; can no longer be answered.
  stale,
}

/// The agent asks before doing something.
final class PermissionItem extends ChatItem {
  /// Creates a permission request.
  const PermissionItem(
    super.seq, {
    required this.requestId,
    required this.title,
    required this.options,
    this.toolCallId,
    this.diffs = const <ToolDiffContent>[],
    this.command,
    this.action,
    this.state = PermissionState.pending,
    this.selectedOptionId,
  });

  /// Key to answer with.
  final String requestId;

  /// What the agent wants to do.
  final String title;

  /// Buttons.
  final List<PermissionOptionView> options;

  /// Tool call the request belongs to.
  final String? toolCallId;

  /// Proposed file changes, for edits.
  final List<ToolDiffContent> diffs;

  /// Shell command, for command runs.
  final String? command;

  /// What it does in the running app, for the app's own tools that act there.
  final AppAction? action;

  /// Where the request stands.
  final PermissionState state;

  /// The option the user chose.
  final String? selectedOptionId;

  /// The option Enter picks: the first `allow_once`. Enter never grants a standing permission, so
  /// without one it does nothing.
  PermissionOptionView? get acceptOption =>
      options.where((o) => o.kind == 'allow_once').firstOrNull;

  /// The option Escape picks: the first `reject_once`, a "not this time" decline. Escape never
  /// picks a standing `reject_always`, so without one it does nothing.
  PermissionOptionView? get rejectOption =>
      options.where((o) => o.kind == 'reject_once').firstOrNull;

  /// A copy in [state] (with the picked [optionId]).
  PermissionItem resolve(PermissionState state, {String? optionId}) => PermissionItem(
    seq,
    requestId: requestId,
    title: title,
    options: options,
    toolCallId: toolCallId,
    diffs: diffs,
    command: command,
    action: action,
    state: state,
    selectedOptionId: optionId,
  );
}

/// Where a question of the agent stands.
enum QuestionState {
  /// Waits for the user.
  pending,

  /// The user answered.
  answered,

  /// The user skipped it: the agent went on without an answer.
  skipped,

  /// The turn was stopped or the agent took the question back.
  cancelled,

  /// The app was closed before an answer.
  stale,

  /// The app cannot show the form; it was declined at once.
  unsupported,
}

/// The agent asks the user something, for itself or for an MCP server.
final class QuestionItem extends ChatItem {
  /// Creates a question.
  const QuestionItem(
    super.seq, {
    required this.requestId,
    required this.form,
    this.state = QuestionState.pending,
    this.answers = const <String, Object?>{},
  });

  /// Key to answer with.
  final String requestId;

  /// What is asked. Without fields when the app cannot show the form.
  final QuestionForm form;

  /// Where the question stands.
  final QuestionState state;

  /// What the user answered, by the keys of the form.
  final Map<String, Object?> answers;

  /// A copy in [state] (with the [answers]).
  QuestionItem resolve(
    QuestionState state, {
    Map<String, Object?> answers = const <String, Object?>{},
  }) => QuestionItem(seq, requestId: requestId, form: form, state: state, answers: answers);
}

/// One file a turn changed.
@immutable
final class TurnFile {
  /// Creates a changed file.
  const TurnFile({required this.path, required this.status});

  /// Path relative to the repository root.
  final String path;

  /// Git status letters now (`??`, ` M`, `R `, ` D`) or `clean`.
  final String status;
}

/// Files a turn changed, including changes without a diff event (shell
/// commands, hooks, formatters). Git repositories only.
final class TurnFilesItem extends ChatItem {
  /// Creates the list.
  const TurnFilesItem(super.seq, {required this.files, this.root, this.canRestore = false});

  /// Changed files, sorted by path.
  final List<TurnFile> files;

  /// Absolute path of the git working tree the [files] are relative to; `null` in journals written
  /// before it was recorded.
  final String? root;

  /// The turn left its snapshots, so its changes can be taken back.
  final bool canRestore;
}

/// A file the user took back ([RestoredFilesItem]).
@immutable
final class RestoredFile {
  /// Creates a restored file.
  const RestoredFile({required this.path, required this.status, required this.kind});

  /// Path relative to the repository root.
  final String path;

  /// Git status letters after the restore, or `clean` ([TurnFile.status]).
  final String status;

  /// What happened to the file.
  final RestoreKind kind;
}

/// The user brought files back to before a message, or undid that.
final class RestoredFilesItem extends ChatItem {
  /// Creates the list.
  const RestoredFilesItem(
    super.seq, {
    required this.files,
    this.root,
    this.failed = const <String, String>{},
    this.canUndo = true,
  });

  /// The files that are back, sorted by path.
  final List<RestoredFile> files;

  /// Absolute path of the git working tree the [files] are relative to.
  final String? root;

  /// The files that could not be restored, with the reason.
  final Map<String, String> failed;

  /// What the restore replaced is kept, so it can be undone.
  final bool canUndo;
}

/// A turn ended in a way worth showing (cancelled, refused, limits hit), or with the tokens it
/// used.
final class TurnEndItem extends ChatItem {
  /// Creates a turn end marker.
  const TurnEndItem(super.seq, {required this.stopReason, this.usage});

  /// ACP `stopReason`.
  final String stopReason;

  /// The tokens of the turn, when the agent reported them.
  final TurnUsage? usage;
}

/// A note from the app (errors, lost agent context).
final class SystemItem extends ChatItem {
  /// Creates a system note.
  const SystemItem(super.seq, {required this.type, this.message});

  /// `error`, `context_lost`, `invalid_transition`, …
  final String type;

  /// Details.
  final String? message;
}

/// An event the app does not understand (kept for diagnostics).
final class UnknownItem extends ChatItem {
  /// Creates an unknown item.
  const UnknownItem(super.seq, {required this.kind});

  /// Journal kind.
  final String kind;
}

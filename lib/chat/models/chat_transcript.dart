// ignore_for_file: avoid_classes_with_only_static_members

import 'package:flutter_code_agent/_core/acp/prompt_images.dart';
import 'package:flutter_code_agent/_core/acp/question_form.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/chat/models/app_action.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/turn_usage.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_plan.dart';

/// Folds a chat journal into the feed.
///
/// One pure function serves history and the live stream: live events are
/// appended to the same list and folded again. Agent frames are raw ACP
/// JSON, read leniently — an unknown field is ignored, an unknown event kind
/// becomes an [UnknownItem].
abstract final class ChatTranscript {
  /// Update kinds that carry state, not feed content.
  static const Set<String> _silentKinds = <String>{
    'usage_update',
    'session_info_update',
    'current_mode_update',
    'config_option_update',
    'available_commands_update',
    'user_message_chunk',
  };

  /// Turn ends worth a marker; `end_turn` is the normal case and is hidden unless the turn
  /// reported its tokens.
  static const Set<String> _shownStopReasons = <String>{
    'cancelled',
    'refusal',
    'max_tokens',
    'max_turn_requests',
  };

  /// Folds [events] (any order; sorted by `seq`).
  ///
  /// Permission requests and questions still open in this run of the app are listed in
  /// [openPermissionIds]; any other unanswered one is stale.
  static List<ChatItem> fold(
    Iterable<SessionEvent> events, {
    Set<String> openPermissionIds = const <String>{},
  }) {
    final items = <ChatItem>[];
    final toolCalls = <String, int>{};
    final permissions = <String, int>{};
    final questions = <String, int>{};
    final thoughtStarts = <int, DateTime>{};
    int? planIndex;

    // Ids start over with each run of the app: a request left open in an earlier one is closed
    // before a new one takes its id.
    void closeEarlier(String requestId) {
      if (permissions.remove(requestId) case final int index) {
        final item = items[index] as PermissionItem;
        if (item.state == PermissionState.pending) {
          items[index] = item.resolve(PermissionState.stale);
        }
      }
      if (questions.remove(requestId) case final int index) {
        final item = items[index] as QuestionItem;
        if (item.state == QuestionState.pending) items[index] = item.resolve(QuestionState.stale);
      }
    }

    for (final event in events.toList()..sort((a, b) => a.seq.compareTo(b.seq))) {
      final payload = event.payload;
      switch (event.kind) {
        case SessionEventKind.prompt:
          items.add(_userMessage(event.seq, payload));
          planIndex = null;
        case SessionEventKind.permissionRequest:
          final item = _permission(event.seq, payload);
          if (item != null) {
            closeEarlier(item.requestId);
            permissions[item.requestId] = items.length;
            items.add(item);
          }
        case SessionEventKind.permissionResolution:
          final index = permissions[payload['requestId']];
          if (index != null) {
            final item = items[index] as PermissionItem;
            items[index] = payload['outcome'] == 'selected'
                ? item.resolve(PermissionState.selected, optionId: _string(payload['optionId']))
                : item.resolve(PermissionState.cancelled);
          }
        case SessionEventKind.questionRequest:
          final requestId = _string(payload['requestId']);
          final params = _map(payload['params']);
          if (requestId == null || params == null) continue;
          closeEarlier(requestId);
          questions[requestId] = items.length;
          items.add(
            QuestionItem(
              event.seq,
              requestId: requestId,
              form:
                  QuestionForm.parse(params) ??
                  QuestionForm(
                    message: _string(params['message']) ?? '',
                    fields: const <QuestionField>[],
                  ),
            ),
          );
        case SessionEventKind.questionResolution:
          final index = questions[payload['requestId']];
          if (index != null) {
            final item = items[index] as QuestionItem;
            items[index] = switch (payload['outcome']) {
              'answered' => item.resolve(
                QuestionState.answered,
                answers: _map(payload['content']) ?? const <String, Object?>{},
              ),
              'skipped' => item.resolve(QuestionState.skipped),
              'unsupported' => item.resolve(QuestionState.unsupported),
              _ => item.resolve(QuestionState.cancelled),
            };
          }
        case SessionEventKind.system:
          final type = _string(payload['type']) ?? 'system';
          if (type == 'turn_end') {
            final reason = _string(payload['stopReason']) ?? 'end_turn';
            final usage = TurnUsage.fromJson(payload['usage']);
            if (_shownStopReasons.contains(reason) || usage != null)
              items.add(TurnEndItem(event.seq, stopReason: reason, usage: usage));
          } else {
            items.add(SystemItem(event.seq, type: type, message: _string(payload['message'])));
          }
        case SessionEventKind.turnFiles:
          final files = <TurnFile>[
            for (final file in (_list(payload['files']) ?? const <Object?>[]).map(_map))
              if (_string(file?['path']) case final String path)
                TurnFile(path: path, status: _string(file?['status']) ?? ''),
          ];
          if (files.isNotEmpty) {
            items.add(
              TurnFilesItem(
                event.seq,
                files: files,
                root: _string(payload['root']),
                canRestore:
                    payload['before'] is String &&
                    payload['after'] is String &&
                    !isCopiedEvent(event),
              ),
            );
          }
        case SessionEventKind.restoredFiles:
          items.add(
            RestoredFilesItem(
              event.seq,
              canUndo: !isCopiedEvent(event),
              root: _string(payload['root']),
              files: <RestoredFile>[
                for (final file in (_list(payload['files']) ?? const <Object?>[]).map(_map))
                  if (_string(file?['path']) case final String path)
                    RestoredFile(
                      path: path,
                      status: _string(file?['status']) ?? '',
                      kind: file?['after'] == null
                          ? RestoreKind.delete
                          : file?['before'] == null
                          ? RestoreKind.recreate
                          : RestoreKind.revert,
                    ),
              ],
              failed: <String, String>{
                for (final file in (_list(payload['failed']) ?? const <Object?>[]).map(_map))
                  if (_string(file?['path']) case final String path)
                    path: _string(file?['reason']) ?? '',
              },
            ),
          );
        default:
          final update = _map(_map(payload['params'])?['update']);
          if (update == null) {
            items.add(UnknownItem(event.seq, kind: event.kind));
            continue;
          }
          switch (event.kind) {
            case 'agent_message_chunk':
              _appendText(items, toolCalls, event.seq, update, thought: false);
            case 'agent_thought_chunk':
              _appendText(
                items,
                toolCalls,
                event.seq,
                update,
                thought: true,
                createdAt: event.createdAt,
                thoughtStarts: thoughtStarts,
              );
            case 'tool_call':
              final id = _string(update['toolCallId']);
              if (id == null) continue;
              final call = ToolCallItem(
                event.seq,
                toolCallId: id,
                title: _string(update['title']) ?? '',
                kind: _string(update['kind']),
                status: _string(update['status']) ?? 'pending',
                content: _content(update['content']),
                locations: _locations(update['locations']),
                parentToolCallId: _parentToolCall(update),
              );
              final existing = toolCalls[id];
              if (existing == null) {
                toolCalls[id] = items.length;
                items.add(call);
              } else {
                items[existing] = (items[existing] as ToolCallItem).merge(
                  title: call.title.isEmpty ? null : call.title,
                  kind: call.kind,
                  status: call.status,
                  content: update.containsKey('content') ? call.content : null,
                  locations: update.containsKey('locations') ? call.locations : null,
                  parentToolCallId: call.parentToolCallId,
                );
              }
            case 'tool_call_update':
              final index = toolCalls[_string(update['toolCallId'])];
              if (index == null) continue;
              items[index] = (items[index] as ToolCallItem).merge(
                title: _string(update['title']),
                kind: _string(update['kind']),
                status: _string(update['status']),
                content: update['content'] is List ? _content(update['content']) : null,
                locations: update['locations'] is List ? _locations(update['locations']) : null,
                rawOutput: _text(update['rawOutput']),
                parentToolCallId: _parentToolCall(update),
              );
            case 'plan':
              final plan = PlanItem(event.seq, entries: _planEntries(update['entries']));
              if (planIndex == null) {
                planIndex = items.length;
                items.add(plan);
              } else {
                items[planIndex] = PlanItem(items[planIndex].seq, entries: plan.entries);
              }
            default:
              if (!_silentKinds.contains(event.kind))
                items.add(UnknownItem(event.seq, kind: event.kind));
          }
      }
    }

    for (final index in permissions.values) {
      final item = items[index] as PermissionItem;
      if (item.state == PermissionState.pending && !openPermissionIds.contains(item.requestId)) {
        items[index] = item.resolve(PermissionState.stale);
      }
    }
    for (final index in questions.values) {
      final item = items[index] as QuestionItem;
      if (item.state == QuestionState.pending && !openPermissionIds.contains(item.requestId)) {
        items[index] = item.resolve(QuestionState.stale);
      }
    }
    return items;
  }

  static UserMessageItem _userMessage(int seq, Map<String, Object?> payload) {
    final blocks =
        _list(payload['prompt']) ?? _list(_map(payload['params'])?['prompt']) ?? const <Object?>[];
    final text = StringBuffer();
    final resources = <String>[];
    final images = <MessageImage>[];
    for (final block in blocks.map(_map).whereType<Map<String, Object?>>()) {
      // `resource` blocks (a skill the user picked, the rules a new agent session starts with)
      // are context for the agent, not part of what the user wrote.
      switch (block['type']) {
        case 'text':
          text.write(_string(block['text']) ?? '');
        case 'resource_link':
          if (_string(block['uri']) case final String uri) resources.add(uri);
        case 'image':
          if ((_string(block['mimeType']), _string(block['data'])) case (
            final String mimeType,
            final String data,
          )) {
            images.add(
              MessageImage(
                mimeType: mimeType,
                data: data,
                isThumbnail: isJournaledThumbnail(block),
              ),
            );
          }
      }
    }
    return UserMessageItem(seq, text: text.toString(), resources: resources, images: images);
  }

  /// The call that started the subagent an update belongs to, as the Claude adapter names it.
  static String? _parentToolCall(Map<String, Object?> update) =>
      _string(_map(_map(update['_meta'])?['claudeCode'])?['parentToolUseId']);

  /// Index of the last item of the agent itself. A subagent in the background works while the agent
  /// writes, and its calls do not end the message.
  static int _lastOwn(List<ChatItem> items, Map<String, int> toolCalls) {
    bool isOfSubagent(String? toolCallId) => switch (toolCalls[toolCallId]) {
      final int index => toolCalls.containsKey((items[index] as ToolCallItem).parentToolCallId),
      null => false,
    };
    return items.lastIndexWhere(
      (item) => switch (item) {
        ToolCallItem(:final toolCallId) => !isOfSubagent(toolCallId),
        PermissionItem(:final toolCallId) => !isOfSubagent(toolCallId),
        _ => true,
      },
    );
  }

  static void _appendText(
    List<ChatItem> items,
    Map<String, int> toolCalls,
    int seq,
    Map<String, Object?> update, {
    required bool thought,
    DateTime? createdAt,
    Map<int, DateTime>? thoughtStarts,
  }) {
    final content = _map(update['content']);
    final text = content?['type'] == 'text' ? _string(content?['text']) ?? '' : '';
    final messageId = _string(update['messageId']);
    final index = _lastOwn(items, toolCalls);
    final last = index < 0 ? null : items[index];
    // Consecutive chunks of one message merge; a new messageId starts a new item.
    if (thought) {
      if (last is AgentThoughtItem && last.messageId == messageId) {
        final start = thoughtStarts?[index];
        items[index] = AgentThoughtItem(
          last.seq,
          text: last.text + text,
          messageId: messageId,
          duration: start == null || createdAt == null
              ? last.duration
              : createdAt.difference(start),
        );
        return;
      }
      if (createdAt != null) thoughtStarts?[items.length] = createdAt;
      items.add(AgentThoughtItem(seq, text: text, messageId: messageId));
    } else {
      if (last is AgentMessageItem && last.messageId == messageId) {
        items[index] = AgentMessageItem(last.seq, text: last.text + text, messageId: messageId);
        return;
      }
      items.add(AgentMessageItem(seq, text: text, messageId: messageId));
    }
  }

  static PermissionItem? _permission(int seq, Map<String, Object?> payload) {
    final requestId = _string(payload['requestId']);
    final params = _map(payload['params']);
    if (requestId == null || params == null) return null;
    final toolCall = _map(params['toolCall']);
    final content = _content(toolCall?['content']);
    final rawInput = _map(toolCall?['rawInput']);
    final action = AppAction.parse(params['_meta']);
    return PermissionItem(
      seq,
      requestId: requestId,
      title: action?.summary ?? _string(toolCall?['title']) ?? 'The agent asks for permission',
      action: action,
      toolCallId: _string(toolCall?['toolCallId']),
      // The rest of an app call is what the agent put into it, and the tool ignores it.
      diffs: action == null
          ? content.whereType<ToolDiffContent>().toList()
          : const <ToolDiffContent>[],
      command: action == null ? _string(rawInput?['command']) : null,
      options: <PermissionOptionView>[
        for (final option in (_list(params['options']) ?? const <Object?>[]).map(_map))
          if (option != null)
            if (_string(option['optionId']) case final String optionId)
              PermissionOptionView(
                optionId: optionId,
                name: _string(option['name']) ?? optionId,
                kind: _string(option['kind']) ?? 'allow_once',
              ),
      ],
    );
  }

  static List<ToolContent> _content(Object? value) => <ToolContent>[
    for (final block in (_list(value) ?? const <Object?>[]).map(_map))
      if (block != null)
        ...switch (block['type']) {
          'diff' => <ToolContent>[
            if (_string(block['path']) case final String path)
              ToolDiffContent(
                path: path,
                oldText: _string(block['oldText']),
                newText: _string(block['newText']) ?? '',
              ),
          ],
          'content' => <ToolContent>[
            if (_map(block['content']) case {'type': 'text', 'text': final String text})
              ToolTextContent(text),
          ],
          _ => const <ToolContent>[],
        },
  ];

  static List<String> _locations(Object? value) => <String>[
    for (final location in (_list(value) ?? const <Object?>[]).map(_map))
      if (_string(location?['path']) case final String path) path,
  ];

  static List<PlanEntry> _planEntries(Object? value) => <PlanEntry>[
    for (final entry in (_list(value) ?? const <Object?>[]).map(_map))
      if (entry != null)
        PlanEntry(
          content: _string(entry['content']) ?? '',
          status: _string(entry['status']) ?? 'pending',
        ),
  ];

  static Map<String, Object?>? _map(Object? value) => switch (value) {
    final Map<Object?, Object?> map => map.cast<String, Object?>(),
    _ => null,
  };

  static List<Object?>? _list(Object? value) => value is List<Object?> ? value : null;

  static String? _string(Object? value) => value is String ? value : null;

  /// Tool output may be a string or structured JSON.
  static String? _text(Object? value) => switch (value) {
    null => null,
    final String text => text,
    _ => '$value',
  };
}

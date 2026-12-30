import 'package:flutter_code_agent/_core/acp/session_event.dart';

/// A `session/update` the agent sent while it loaded a session: its kind and the whole message.
typedef ReplayedFrame = ({String kind, Map<String, Object?> message});

/// The journal of a chat that takes over the session the agent replayed with [frames]; every event
/// gets the time [at], since the agent does not tell the real one.
///
/// The app journals a prompt when it sends it, so the agent's echo of one becomes a prompt here.
List<SessionEvent> replayedHistory(Iterable<ReplayedFrame> frames, {required DateTime at}) {
  final events = <SessionEvent>[];
  // The prompt at the end of [events], while it may get another part.
  ({String? messageId, List<Object?> blocks})? open;
  for (final (:kind, :message) in frames) {
    if (kind != 'user_message_chunk') {
      open = null;
      events.add(
        SessionEvent(
          seq: events.length,
          origin: SessionEventOrigin.agent,
          kind: kind,
          payload: message,
          createdAt: at,
        ),
      );
      continue;
    }
    final params = message['params'];
    if (params case {'update': final Map<Object?, Object?> update}) {
      final block = update['content'];
      if (block is! Map || _isForSubagent(update)) continue;
      final messageId = switch (update['messageId']) {
        final String id => id,
        _ => null,
      };
      if (open case final prompt? when prompt.messageId == messageId) {
        prompt.blocks.add(block);
        continue;
      }
      final blocks = <Object?>[block];
      open = (messageId: messageId, blocks: blocks);
      events.add(
        SessionEvent(
          seq: events.length,
          origin: SessionEventOrigin.user,
          kind: SessionEventKind.prompt,
          payload: <String, Object?>{'sessionId': params['sessionId'], 'prompt': blocks},
          createdAt: at,
        ),
      );
    }
  }
  return events;
}

/// The Claude adapter also echoes what the agent told a subagent.
bool _isForSubagent(Map<Object?, Object?> update) => switch (update['_meta']) {
  {'claudeCode': {'parentToolUseId': String()}} => true,
  _ => false,
};

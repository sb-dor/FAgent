import 'dart:convert';

import 'package:flutter_code_agent/_core/acp/prompt_images.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/utils/image_thumbnail.dart';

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

/// Puts thumbnails in place of the images of the user's messages in [frames], as the journal keeps
/// the images of the app's own prompts. An image that cannot be read stays as it is.
///
/// [frames] may get more frames meanwhile; those are looked at too.
Future<void> shrinkReplayedImages(List<ReplayedFrame> frames) async {
  for (var i = 0; i < frames.length; i++) {
    final (:kind, :message) = frames[i];
    if (kind != 'user_message_chunk') continue;
    if (message case {
      'params':
          {
            'update':
                {
                  'content':
                      {'type': 'image', 'data': final String data} &&
                      final Map<Object?, Object?> block,
                } &&
                final Map<Object?, Object?> update,
          } &&
          final Map<Object?, Object?> params,
    }) {
      final String thumbnail;
      try {
        thumbnail = base64Encode(await imageThumbnail(base64Decode(data)));
      } on Object {
        continue;
      }
      frames[i] = (
        kind: kind,
        message: <String, Object?>{
          ...message,
          'params': <String, Object?>{
            ...params.cast<String, Object?>(),
            'update': <String, Object?>{
              ...update.cast<String, Object?>(),
              'content': promptBlockForJournal(<String, Object?>{
                ...block.cast<String, Object?>(),
                '_meta': <String, Object?>{
                  kAppMetaKey: <String, Object?>{
                    'thumbnail': thumbnail,
                    'thumbnailMimeType': 'image/png',
                  },
                },
              }),
            },
          },
        },
      );
    }
  }
}

/// The Claude adapter also echoes what the agent told a subagent.
bool _isForSubagent(Map<Object?, Object?> update) => switch (update['_meta']) {
  {'claudeCode': {'parentToolUseId': String()}} => true,
  _ => false,
};

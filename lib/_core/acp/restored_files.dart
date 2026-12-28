import 'package:flutter_code_agent/_core/acp/session_event.dart';

/// `resource.uri` of the prompt block that tells the agent about restored files.
const String restoredFilesResourceUri = 'flutter-agent://restored-files';

/// Whether the prompt [block] is a note about restored files.
bool isRestoredFilesResource(Map<String, Object?> block) => switch (block) {
  {'type': 'resource', 'resource': {'uri': final Object? uri}} => uri == restoredFilesResourceUri,
  _ => false,
};

/// The updates an agent sends only while it works on a prompt.
const Set<String> _answers = <String>{
  'agent_message_chunk',
  'agent_thought_chunk',
  'tool_call',
  'tool_call_update',
  'plan',
};

/// The note for the agent about the files the user restored ([SessionEventKind.restoredFiles])
/// since the last prompt the agent answered, as a prompt block; `null` when there is nothing to
/// tell: no restore, or all of it was undone.
Map<String, Object?>? restoredFilesNote(List<SessionEvent> events) {
  final restores = <SessionEvent>[];
  var answered = false;
  for (final event in events.reversed) {
    if (event.kind == SessionEventKind.restoredFiles) restores.add(event);
    if (event.kind == SessionEventKind.prompt && answered) break;
    // A prompt that failed never reached the agent, and neither did its note. Other events of the
    // agent, like its settings after a new start, are no answer.
    answered |=
        (event.origin == SessionEventOrigin.agent && _answers.contains(event.kind)) ||
        (event.kind == SessionEventKind.system && event.payload['type'] == 'turn_end');
  }
  final files = <String, ({Object? before, Object? after})>{};
  for (final event in restores.reversed) {
    final root = event.payload['root'];
    final entries = event.payload['files'];
    if (root is! String || entries is! List<Object?>) continue;
    for (final entry in entries) {
      if (entry case {'path': final String path}) {
        final full = '$root/$path';
        files[full] = (
          before: files.containsKey(full) ? files[full]!.before : entry['before'],
          after: entry['after'],
        );
      }
    }
  }
  files.removeWhere((_, change) => change.before == change.after);
  if (files.isEmpty) return null;
  final paths = files.keys.toList()..sort();
  String list(String title, bool Function(({Object? before, Object? after}) change) test) {
    final lines = <String>[
      for (final path in paths)
        if (test(files[path]!)) '- $path',
    ];
    return lines.isEmpty ? '' : '\n\n$title\n${lines.join('\n')}';
  }

  return <String, Object?>{
    'type': 'resource',
    'resource': <String, Object?>{
      'uri': restoredFilesResourceUri,
      'mimeType': 'text/markdown',
      'text':
          'The user restored files of this project to an earlier state after your last message. '
          'What you remember of them is out of date: read them again before you use them, and do '
          'not redo the changes unless the user asks for it.'
          '${list('Now with other content:', (c) => c.before != null && c.after != null)}'
          '${list('Deleted:', (c) => c.after == null)}'
          '${list('There again:', (c) => c.before == null)}',
    },
  };
}

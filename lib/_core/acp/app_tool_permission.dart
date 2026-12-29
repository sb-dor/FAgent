import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/app_mcp/app_mcp_server.dart' show appMcpServerName;

/// The forms of a tool call title (regular expressions) that name a tool of
/// the app's own MCP server, as the agents really send them; group 1 is the
/// tool. Only one so far:
///
/// * codex-acp 2.5.0: `mcp.<server>.<tool>`, in the `tool_call` update that
///   announces the call (its permission request has no title). It counts only
///   together with `rawInput` `{server, tool}` and `_meta.is_mcp_tool_call`
///   ([isAppToolPermission]): a shell command can have any title.
///
/// Gemini CLI has no form: it builds a title from a `command` argument, so
/// any server's tool can be titled `x (flutter_code_agent MCP Server)`. Its
/// app-tool calls ask the user.
///
/// The whole title must match, so `mcp.my_flutter_code_agent.x` never does.
const List<String> appToolTitleForms = <String>['^mcp\\.$appMcpServerName\\.([A-Za-z0-9_-]+)\$'];

/// Whether the `session/request_permission` [params] (raw JSON) ask for a tool
/// of the app's own MCP server ([appMcpServerName]), which the app allows
/// once without asking the user.
///
/// [announced] is the call as the agent's earlier `tool_call` updates
/// described it ([announcedToolCall]); the request's own fields win over it,
/// as an ACP `ToolCallUpdate` does.
///
/// Only Codex's calls qualify: the title in the form of [appToolTitleForms],
/// `rawInput.server` equal to the name, `rawInput.tool` equal to the titled
/// tool and `_meta.is_mcp_tool_call` `true` (codex-acp reports every MCP call
/// as kind `execute`). Argument values, `content`, `locations` and the call
/// id are never read (they can mention the name without being the app's
/// tool).
bool isAppToolPermission(Map<String, Object?> params, {Map<String, Object?>? announced}) =>
    codexAppCall(params, announced: announced) != null;

/// A call of a tool of the app's own MCP server.
typedef AppToolCall = ({String tool, Map<String, Object?> arguments});

/// The tool of the app's server Codex asks for with [params], by the rules of
/// [isAppToolPermission]; `null` when it is something else.
AppToolCall? codexAppCall(Map<String, Object?> params, {Map<String, Object?>? announced}) {
  final toolCall = _merged(params, announced);
  final title = toolCall['title'];
  if (title is! String) return null;
  final tool = RegExp(appToolTitleForms.single).firstMatch(title)?.group(1);
  final rawInput = toolCall['rawInput'];
  final meta = toolCall['_meta'];
  if (tool == null ||
      rawInput is! Map<Object?, Object?> ||
      rawInput['server'] != appMcpServerName ||
      rawInput['tool'] != tool ||
      meta is! Map<Object?, Object?> ||
      meta['is_mcp_tool_call'] != true) {
    return null;
  }
  return (tool: tool, arguments: _object(rawInput['arguments']));
}

/// The tool of the app's server Claude asks for with [params]; `null` when it is something else.
///
/// claude-agent-acp 0.96.0 names the tool in `toolCall.name` of the request and in
/// `_meta.claudeCode.toolName` of the update that announced it, as Claude Code does:
/// `mcp__<server>__<tool>`. Both come from the adapter. The title is not read: it can have the
/// words of a tool.
AppToolCall? claudeAppCall(Map<String, Object?> params, {Map<String, Object?>? announced}) {
  const prefix = 'mcp__${appMcpServerName}__';
  final toolCall = _merged(params, announced);
  final names = <Object>[
    ?toolCall['name'],
    if (toolCall['_meta'] case {'claudeCode': {'toolName': final Object name}}) name,
  ];
  if (names.isEmpty || names.toSet().length > 1) return null;
  final name = names.first;
  if (name is! String || !name.startsWith(prefix)) return null;
  return (tool: name.substring(prefix.length), arguments: _object(toolCall['rawInput']));
}

/// The option the app itself offers for the tools that act in the running app
/// (`appMcpActingTools`): it allows all of them in this chat, and the app remembers it.
///
/// It takes the place of the agent's own "always" options, which reach further: Claude writes a
/// rule for the whole project.
const String allowInChatOption = 'flutter_code_agent_allow_in_chat';

/// Words for what a call of a tool of the app is about, for example the text of the button it
/// taps; `null` when there are none.
typedef AppCallDescriber = Future<String?> Function(
  int sessionId,
  String tool,
  Map<String, Object?> arguments,
);

/// The permission request [params] for [call] as the user sees it: with what the app knows of the
/// call ([target] are the words of an [AppCallDescriber]), and with [allowInChatOption] when the
/// agent can be allowed one call.
Map<String, Object?> describedAppCall(
  Map<String, Object?> params,
  AppToolCall call, {
  String? target,
}) {
  final options = params['options'];
  Object? kindOf(Object? option) => option is Map<Object?, Object?> ? option['kind'] : null;
  return <String, Object?>{
    ...params,
    '_meta': <String, Object?>{
      ..._object(params['_meta']),
      appMcpServerName: <String, Object?>{
        'tool': call.tool,
        'arguments': call.arguments,
        'target': ?target,
      },
    },
    if (options is List<Object?> && options.any((option) => kindOf(option) == 'allow_once'))
      'options': <Object?>[
        for (final option in options)
          if (kindOf(option) != 'allow_always') ...<Object?>[
            option,
            if (kindOf(option) == 'allow_once')
              const <String, Object?>{
                'optionId': allowInChatOption,
                'name': 'Always in this chat',
                'kind': 'allow_always',
              },
          ],
      ],
  };
}

/// [params] without the entry only the app writes ([describedAppCall]): with it an agent could have
/// the card say something else than what it asks for.
Map<String, Object?> withoutAppWords(Map<String, Object?> params) {
  final meta = _object(params['_meta']);
  if (!meta.containsKey(appMcpServerName)) return params;
  return <String, Object?>{...params, '_meta': meta..remove(appMcpServerName)};
}

Map<String, Object?> _merged(Map<String, Object?> params, Map<String, Object?>? announced) =>
    params['toolCall'] is Map<Object?, Object?>
    ? <String, Object?>{...?announced, ..._object(params['toolCall'])}
    : const <String, Object?>{};

Map<String, Object?> _object(Object? value) => value is Map<Object?, Object?>
    ? <String, Object?>{
        for (final MapEntry(:key, :value) in value.entries)
          if (key is String) key: value,
      }
    : const <String, Object?>{};

/// The tool call [toolCallId] as the agent's `tool_call` and
/// `tool_call_update` frames among [events] describe it, merged in order
/// (later fields win); `null` when the agent announced no such call or
/// [toolCallId] is `null`.
Map<String, Object?>? announcedToolCall(Iterable<SessionEvent> events, Object? toolCallId) {
  if (toolCallId == null) return null;
  Map<String, Object?>? merged;
  for (final event in events) {
    if (event.origin != SessionEventOrigin.agent) continue;
    if (event.kind != 'tool_call' && event.kind != 'tool_call_update') continue;
    if (event.payload case {'params': {'update': final Map<Object?, Object?> update}}
        when update['toolCallId'] == toolCallId) {
      merged = <String, Object?>{
        ...?merged,
        for (final MapEntry(:key, :value) in update.entries)
          if (key is String && key != 'sessionUpdate') key: value,
      };
    }
  }
  return merged;
}

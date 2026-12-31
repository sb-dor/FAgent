// A scripted ACP agent for tests, run as a real child process over stdio.
//
// The first word of the prompt selects the behaviour:
//   echo <text>   reply with <text> in two chunks of one message
//   permission [n] [title=<t>]
//                 ask for permission n times (default 1) for a tool call titled <t>
//                 (default: Run `rm -rf build`), reply with each selected option id
//                 or `cancelled`
//   mcp-call <codex|claude|gemini|gemini-command> <server> <tool> [always-only] [posing]
//            [args:<json>]
//                 announce a call of MCP tool <tool> of <server> with a tool_call update and
//                 ask for permission for it, both as that agent sends them, with its option
//                 list (codex-acp 2.5.0: identity only in the update, the request names just
//                 the call; Gemini CLI 0.66.0: `<tool> (<server> MCP Server)` in both;
//                 `gemini-command`: the title Gemini takes from a `command` argument,
//                 `x (flutter_code_agent MCP Server)`; the Gemini titles are reconstructed
//                 from the Gemini CLI 0.66.0 source, not recorded from a running CLI).
//                 `claude`: claude-agent-acp 0.96.0, the tool name in `name` and in
//                 `_meta.claudeCode.toolName`, with the options of its fallback.
//                 `always-only` drops the allow-once option; `args:` are the arguments of the
//                 call, JSON without spaces. `posing` sends words that only the app may add.
//                 Call ids come from a counter.
//                 Replies like `permission`
//   question <kind>
//                 ask the user with elicitation/create and reply with the raw answer as JSON.
//                 <kind>: `one` (a question of Claude with options and a free text), `secret` (a
//                 secret text of Codex), `odd` (a field type nobody knows), `url` (the mode the
//                 app does not declare), `withdrawn` (`one`, taken back after 300 ms), `twice`
//                 (two of `one` at the same time)
//   suggest <text>
//                 reply `ok` and, after the turn, suggest <text> as the next message the way the
//                 Claude adapter does (`_claude/sdkMessage`)
//   suggest-first <text>
//                 suggest <text>, then reply `ok`
//   hang          never finish until the client sends session/cancel
//   steerable     say `working`, then wait for a `_session/steering` message, reply
//                 `steered: <its text>` and finish (needs FAKE_AGENT_STEERING)
//   spawn         start a background process re-parented to launchd; its pid goes
//                 to the file named by FAKE_AGENT_PID_FILE
//   auth          fail with authRequired (-32000) until `authenticate` succeeded, then
//                 reply `authenticated`
//   stderr <text> write <text> to stderr, then reply `ok`
//   crash         exit the process with code 3
//   say-crash <t> reply with <t>, then exit with code 3
//   garbage       write a line that is not JSON to stdout, then reply `ok`
//   limit <seconds>
//                 report a used up five-hour limit that ends at <seconds> since the epoch, then
//                 fail the way the Claude adapter does; `limit text` fails without the report
//   title <text>  name the session <text> the way the adapters do, then reply `ok`
//   usage <in> <out>
//                 reply `ok`; the session/prompt result carries `usage` with <in> input and
//                 <out> output tokens, as the Claude, Codex and Gemini adapters send it (an
//                 unstable ACP field the SDK's PromptResponse drops)
// Run with `--cli auth login <method>` it prints a line and exits 0 (login).
// session/load replays one user and one agent message for the loaded session, with
// FAKE_AGENT_REPLAYED_IMAGE (base64 of a PNG) the image is part of the user's message;
// loading the id `missing` fails with -32002 like the real adapter.
// Sessions have a `mode` select option (default, acceptEdits, bypassPermissions)
// that session/set_config_option changes, plus a `model` select (m1, m2, bad, slow,
// cmd) and an `effort` select (low, high). Setting model `bad` fails with an error,
// `slow` is never answered, `cmd` first sends an available_commands_update.
// A loaded session whose id starts with `bypass` is in bypassPermissions mode
// (as a session saved in it). With FAKE_AGENT_NEW_SESSION_MODE=<mode> new sessions
// start in that mode (as with a default mode from the user's agent settings).
// With FAKE_AGENT_REQUESTS_FILE set, the params of every session/new,
// session/load, authenticate and logout are appended to that file as JSON lines
// {"method", "params"}; `authenticate` also appends the client's capabilities as
// {"method": "client/capabilities", "params"}. session/new and session/load are
// recorded raw, as they came over the wire, so params the SDK does not model (a
// top-level `systemPrompt`) are kept. With FAKE_AGENT_PROMPTS_FILE set, the raw params of every
// session/prompt are appended to that file the same way.
// Sign-in: the agent offers `browser-login` and `api-key` (with
// `_meta.api-key.provider: fake`) and can log out. `authenticate` succeeds, or
// fails with FAKE_AGENT_AUTH_FAIL=1, or never answers with FAKE_AGENT_AUTH_HANG=1.
// `logout` forgets a successful `authenticate`.
// With FAKE_AGENT_AUTH_STATUS=<kind>:<label> (for example `account:ChatGPT Plus`) the agent
// pushes an `_auth/status_update` notification right after answering `initialize`,
// like codex-acp does for clients that advertise `_meta.authStatus`.
// With FAKE_AGENT_IMAGE=1 the agent says it takes images (`promptCapabilities.image`).
// With FAKE_AGENT_STEERING set the agent declares steering (`_meta.steering`) and answers
// `_session/steering`: `on` takes the message while `steerable` waits and says `promptRequired`
// otherwise, `late` always says `promptRequired`, `refuse` fails. The params are recorded in
// FAKE_AGENT_REQUESTS_FILE.
// With FAKE_AGENT_FORK set the agent declares `session/fork` and answers it with a session `f<n>`
// that has the default settings; `refuse` fails it, `slow` answers after 300 ms, `early` says something
// right after the answer. The params are
// recorded in FAKE_AGENT_REQUESTS_FILE.
// With FAKE_AGENT_SESSIONS set the agent declares `session/list` and answers it with one page of
// that JSON list of pages, whatever folder is asked for; `endless` always has another, empty page.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_acp_sdk/dart_acp_sdk.dart';

/// `elicitation/create` with raw params and a raw answer.
const _questionMethod = AcpMethodDescriptor<Map<String, Object?>, Map<String, Object?>>(
  name: 'elicitation/create',
  dartName: 'elicitationCreate',
  protocol: AcpProtocolGeneration.v1,
  stability: AcpMethodStability.stable,
  direction: AcpMethodDirection.agentToClient,
  kind: AcpMethodKind.request,
  paramsDefinition: 'CreateElicitationRequest',
  paramsCodec: _JsonObject(),
  resultCodec: _JsonObject(),
);

AcpMethodDescriptor<Map<String, Object?>, Map<String, Object?>> _rawRequest(String name) =>
    AcpMethodDescriptor<Map<String, Object?>, Map<String, Object?>>(
      name: name,
      dartName: name,
      protocol: AcpProtocolGeneration.v1,
      stability: AcpMethodStability.stable,
      direction: AcpMethodDirection.clientToAgent,
      kind: AcpMethodKind.request,
      paramsDefinition: 'raw',
      resultDefinition: 'raw',
      paramsCodec: const _JsonObject(),
      resultCodec: const _JsonObject(),
    );

final class _JsonObject implements AcpCodec<Map<String, Object?>> {
  const _JsonObject();

  @override
  Map<String, Object?> decode(Object? value) =>
      (value! as Map<Object?, Object?>).cast<String, Object?>();

  @override
  Object? encode(Map<String, Object?> value) => value;
}

Map<String, Object?> _question(String kind, String session) => <String, Object?>{
  'mode': kind == 'url' ? 'url' : 'form',
  'sessionId': session,
  'message': 'How should the cart be stored?',
  if (kind == 'url') ...<String, Object?>{'url': 'https://example.com', 'elicitationId': 'e1'},
  if (kind != 'url')
    'requestedSchema': <String, Object?>{
      'type': 'object',
      'properties': switch (kind) {
        'secret' => <String, Object?>{
          'token': <String, Object?>{
            'type': 'string',
            'title': 'Token?',
            '_meta': <String, Object?>{
              'codex': <String, Object?>{'isSecret': true},
            },
          },
        },
        'odd' => <String, Object?>{
          'where': <String, Object?>{'type': 'object'},
        },
        _ => <String, Object?>{
          'question_0': <String, Object?>{
            'type': 'string',
            'title': 'Storage',
            'oneOf': <Object?>[
              <String, Object?>{'const': 'drift', 'title': 'drift'},
              <String, Object?>{'const': 'prefs', 'title': 'prefs'},
            ],
          },
          'question_0_custom': <String, Object?>{'type': 'string', 'title': 'Other'},
        },
      },
    },
};

Future<void> main(List<String> arguments) async {
  // `--cli auth login …` pretends to be the adapter's login command.
  if (arguments.isNotEmpty && arguments.first == '--cli') {
    stdout.writeln('Logged in (${arguments.last})');
    exit(0);
  }
  var nextSession = 0;
  final cancels = <String, Completer<void>>{};
  final steering = Platform.environment['FAKE_AGENT_STEERING'];
  final steers = <String, Completer<String>>{};
  final forking = Platform.environment['FAKE_AGENT_FORK'];
  var nextFork = 0;
  final listing = Platform.environment['FAKE_AGENT_SESSIONS'];
  final modes = <String, String>{};
  final models = <String, String>{};
  final efforts = <String, String>{};
  var authenticated = false;

  Map<String, Object?> select(String id, String current, List<String> values) => <String, Object?>{
    'id': id,
    'name': id,
    'type': 'select',
    'currentValue': current,
    'options': <Map<String, Object?>>[
      for (final value in values) <String, Object?>{'value': value, 'name': value},
    ],
  };

  List<Map<String, Object?>> configOptions(String session) => <Map<String, Object?>>[
    <String, Object?>{
      'id': 'mode',
      'name': 'Mode',
      'category': 'mode',
      'type': 'select',
      'currentValue': modes[session] ?? 'default',
      'options': <Map<String, Object?>>[
        <String, Object?>{'value': 'default', 'name': 'Manual'},
        <String, Object?>{'value': 'acceptEdits', 'name': 'Accept edits'},
        <String, Object?>{'value': 'bypassPermissions', 'name': 'Bypass permissions'},
      ],
    },
    select('model', models[session] ?? 'm1', <String>['m1', 'm2', 'bad', 'slow', 'cmd']),
    select('effort', efforts[session] ?? 'low', <String>['low', 'high']),
  ];

  void record(
    String method,
    Map<String, Object?> params, {
    String variable = 'FAKE_AGENT_REQUESTS_FILE',
  }) {
    final file = Platform.environment[variable];
    if (file == null) return;
    File(file).writeAsStringSync(
      '${jsonEncode(<String, Object?>{'method': method, 'params': params})}\n',
      mode: FileMode.append,
      flush: true,
    );
  }

  // Ids of the tool calls `mcp-call` announces.
  var toolCalls = 0;

  void suggest(SessionId session, String text) => stdout.writeln(
    jsonEncode(<String, Object?>{
      'jsonrpc': '2.0',
      'method': '_claude/sdkMessage',
      'params': <String, Object?>{
        'sessionId': session.value,
        'message': <String, Object?>{'type': 'prompt_suggestion', 'suggestion': text},
      },
    }),
  );

  void reportLimit(SessionId session, int endsAt) => stdout.writeln(
    jsonEncode(<String, Object?>{
      'jsonrpc': '2.0',
      'method': 'session/update',
      'params': <String, Object?>{
        'sessionId': session.value,
        'update': <String, Object?>{
          'sessionUpdate': 'usage_update',
          'used': 1000,
          'size': 200000,
          '_meta': <String, Object?>{
            '_claude/rateLimit': <String, Object?>{
              'status': 'rejected',
              'resetsAt': endsAt,
              'rateLimitType': 'five_hour',
            },
          },
        },
      },
    }),
  );

  Future<void> say(AcpAgentContext client, SessionId session, String text, {String? id}) =>
      client.updateSession(
        SessionNotification(
          sessionId: session,
          update: SessionUpdateAgentMessageChunk(
            ContentChunk(
              content: ContentBlockText(TextContent(text: text)),
              messageId: id == null ? null : MessageId(id),
            ),
          ),
        ),
      );

  final agent =
      AcpAgentApp.v1(
            implementation: Implementation(name: 'fake-agent', version: '1.0.0'),
            capabilities: AgentCapabilities(
              loadSession: true,
              promptCapabilities: PromptCapabilities(
                image: Platform.environment['FAKE_AGENT_IMAGE'] == '1',
                audio: false,
                embeddedContext: true,
              ),
              mcpCapabilities: McpCapabilities(http: false, sse: false),
              sessionCapabilities: SessionCapabilities(),
              auth: AgentAuthCapabilities(logout: LogoutCapabilities()),
            ),
            authMethods: <AuthMethod>[
              AuthMethodAgentVariant(
                AuthMethodAgent(id: AuthMethodId('browser-login'), name: 'Browser login'),
              ),
              AuthMethodAgentVariant(
                AuthMethodAgent(
                  id: AuthMethodId('api-key'),
                  name: 'API key',
                  meta: AcpJsonObject.fromObject(<String, Object?>{
                    'api-key': <String, Object?>{'provider': 'fake'},
                  }),
                ),
              ),
            ],
          )
          .onAuthenticate((context) async {
            record('authenticate', context.params.toJson());
            record('client/capabilities', <String, Object?>{
              'capabilities': context.client.lifecycle.peerCapabilities.value.toObject(),
            });
            if (Platform.environment['FAKE_AGENT_AUTH_HANG'] == '1') {
              await Completer<void>().future;
            }
            if (Platform.environment['FAKE_AGENT_AUTH_FAIL'] == '1') {
              throw JsonRpcRequestException(
                JsonRpcErrorObject(code: -32000, message: 'Sign-in failed'),
              );
            }
            authenticated = true;
            return AuthenticateResponse();
          })
          .onLogout((context) {
            record('logout', context.params.toJson());
            authenticated = false;
            return LogoutResponse();
          })
          .onNewSession((context) {
            final session = 's${nextSession++}';
            if (Platform.environment['FAKE_AGENT_NEW_SESSION_MODE'] case final String mode) {
              modes[session] = mode;
            }
            return NewSessionResponse.fromJson(<String, Object?>{
              'sessionId': session,
              'configOptions': configOptions(session),
            });
          })
          .onSetSessionConfigOption((context) async {
            final session = context.params.sessionId.value;
            final request = context.params.toJson();
            final value = '${request['value']}';
            if (request['configId'] == 'mode') modes[session] = value;
            if (request['configId'] == 'effort') efforts[session] = value;
            if (request['configId'] == 'model') {
              if (value == 'bad') {
                throw JsonRpcRequestException(
                  JsonRpcErrorObject(code: -32602, message: 'Unsupported model'),
                );
              }
              if (value == 'slow') await Completer<void>().future;
              if (value == 'cmd') {
                await context.client.updateSession(
                  SessionNotification(
                    sessionId: context.params.sessionId,
                    update: SessionUpdateAvailableCommandsUpdate(
                      AvailableCommandsUpdate(
                        availableCommands: <AvailableCommand>[
                          AvailableCommand(name: 'late', description: 'sent while setting up'),
                        ],
                      ),
                    ),
                  ),
                );
              }
              models[session] = value;
            }
            return SetSessionConfigOptionResponse.fromJson(<String, Object?>{
              'configOptions': configOptions(session),
            });
          })
          .onLoadSession((context) async {
            final session = context.params.sessionId;
            if (session.value == 'missing') {
              throw JsonRpcRequestException(
                JsonRpcErrorObject(code: -32002, message: 'Resource not found: missing'),
              );
            }
            await context.client.updateSession(
              SessionNotification(
                sessionId: session,
                update: SessionUpdateUserMessageChunk(
                  ContentChunk(content: ContentBlockText(TextContent(text: 'earlier prompt'))),
                ),
              ),
            );
            if (Platform.environment['FAKE_AGENT_REPLAYED_IMAGE'] case final image?) {
              await context.client.updateSession(
                SessionNotification(
                  sessionId: session,
                  update: SessionUpdateUserMessageChunk(
                    ContentChunk(
                      content: ContentBlockImage(ImageContent(data: image, mimeType: 'image/png')),
                    ),
                  ),
                ),
              );
            }
            await say(context.client, session, 'earlier answer');
            if (session.value.startsWith('bypass')) modes[session.value] = 'bypassPermissions';
            return LoadSessionResponse.fromJson(<String, Object?>{
              'configOptions': configOptions(session.value),
            });
          })
          .onRequest(_rawRequest('session/list'), (context) async {
            record('session/list', context.params);
            final page = int.parse('${context.params['cursor'] ?? 0}');
            if (listing == 'endless') {
              return <String, Object?>{'sessions': const <Object?>[], 'nextCursor': '${page + 1}'};
            }
            final pages = jsonDecode(listing!) as List<Object?>;
            return <String, Object?>{
              'sessions': pages[page],
              if (page + 1 < pages.length) 'nextCursor': '${page + 1}',
            };
          })
          .onRequest(_rawRequest('session/fork'), (context) async {
            record('session/fork', context.params);
            if (forking == 'refuse') {
              throw JsonRpcRequestException(
                JsonRpcErrorObject(code: -32603, message: 'Nothing to fork'),
              );
            }
            if (forking == 'slow') await Future<void>.delayed(const Duration(milliseconds: 300));
            final session = 'f${nextFork++}';
            if (forking == 'early') {
              // Right behind the answer, before the client can have saved it.
              final client = context.client;
              Timer.run(() => say(client, SessionId(session), 'a word of the agent').ignore());
            }
            return <String, Object?>{'sessionId': session, 'configOptions': configOptions(session)};
          })
          .onRequest(_rawRequest('_session/steering'), (context) {
            record('_session/steering', context.params);
            if (steering == 'refuse') {
              throw JsonRpcRequestException(
                JsonRpcErrorObject(code: -32600, message: 'The model does not take images'),
              );
            }
            final waiting = steers.remove('${context.params['sessionId']}');
            if (waiting == null || steering == 'late') {
              return <String, Object?>{'outcome': 'promptRequired', 'reason': 'noRunningTurn'};
            }
            waiting.complete(
              <String>[
                for (final block in context.params['prompt']! as List<Object?>)
                  if (block case {'type': 'text', 'text': final String text}) text,
              ].join(' '),
            );
            return <String, Object?>{'outcome': 'injected'};
          })
          .onCancelSession((context) {
            cancels.remove(context.params.sessionId.value)?.complete();
          })
          .onPrompt((context) async {
            final session = context.params.sessionId;
            final text = <String>[
              for (final block in context.params.prompt)
                if (block case ContentBlockText(:final value)) value.text,
            ].join(' ');
            final command = text.split(' ').first;
            final rest = text.substring(command.length).trim();
            switch (command) {
              case 'echo':
                final half = rest.length ~/ 2;
                await say(context.client, session, rest.substring(0, half), id: 'm1');
                await say(context.client, session, rest.substring(half), id: 'm1');
              case 'permission':
                final words = rest.split(' ');
                final count = words.map(int.tryParse).nonNulls.firstOrNull ?? 1;
                final title =
                    words
                        .where((word) => word.startsWith('title='))
                        .map((word) => word.substring('title='.length))
                        .firstOrNull ??
                    'Run `rm -rf build`';
                for (var asked = 0; asked < count; asked++) {
                  final response = await context.client.requestPermission(
                    RequestPermissionRequest(
                      sessionId: session,
                      toolCall: ToolCallUpdate(
                        toolCallId: ToolCallId('call-${asked + 1}'),
                        title: AcpPatch<String>.set(title),
                      ),
                      options: <PermissionOption>[
                        PermissionOption(
                          optionId: PermissionOptionId('allow'),
                          name: 'Allow',
                          kind: PermissionOptionKind.allowOnce,
                        ),
                        PermissionOption(
                          optionId: PermissionOptionId('reject'),
                          name: 'Reject',
                          kind: PermissionOptionKind.rejectOnce,
                        ),
                      ],
                    ),
                  );
                  await say(context.client, session, switch (response.outcome) {
                    RequestPermissionOutcomeSelected(:final value) => value.optionId.value,
                    _ => 'cancelled',
                  });
                }
              case 'mcp-call':
                final [style, server, tool, ...flags] = rest.split(' ');
                final alwaysOnly = flags.contains('always-only');
                final id = ++toolCalls;
                final codex = style == 'codex';
                final claude = style == 'claude';
                final arguments = switch (flags.where((flag) => flag.startsWith('args:'))) {
                  Iterable<String>(isEmpty: true) => const <String, Object?>{},
                  final given => jsonDecode(given.single.substring(5)) as Map<String, Object?>,
                };
                final announced = claude
                    ? <String, Object?>{
                        'toolCallId': 'toolu_$id',
                        'status': 'pending',
                        'title': 'mcp__${server}__$tool',
                        'kind': 'other',
                        'rawInput': arguments,
                        '_meta': <String, Object?>{
                          'claudeCode': <String, Object?>{'toolName': 'mcp__${server}__$tool'},
                        },
                      }
                    : codex
                    ? <String, Object?>{
                        'toolCallId': 'exec-$id',
                        'kind': 'execute',
                        'title': 'mcp.$server.$tool',
                        'status': 'in_progress',
                        'rawInput': <String, Object?>{
                          'server': server,
                          'tool': tool,
                          'arguments': arguments,
                        },
                        '_meta': <String, Object?>{'is_mcp_tool_call': true},
                      }
                    : <String, Object?>{
                        'toolCallId': '${server}_$tool-1793609305463-$id',
                        'status': 'pending',
                        'title': style == 'gemini-command'
                            ? 'x (flutter_code_agent MCP Server)'
                            : '$tool ($server MCP Server)',
                        'content': <Object?>[],
                        'locations': <Object?>[],
                        'kind': 'other',
                      };
                Map<String, Object?> option(String optionId, String kind) => <String, Object?>{
                  'optionId': optionId,
                  'name': optionId,
                  'kind': kind,
                };
                final options = claude
                    ? <Map<String, Object?>>[
                        if (!alwaysOnly) option('allow', 'allow_once'),
                        option('allow_always', 'allow_always'),
                        option('reject', 'reject_once'),
                      ]
                    : codex
                    ? <Map<String, Object?>>[
                        if (!alwaysOnly) option('allow_once', 'allow_once'),
                        option('allow_session', 'allow_always'),
                        option('allow_always', 'allow_always'),
                        option('cancel', 'reject_once'),
                      ]
                    : <Map<String, Object?>>[
                        option('proceed_always_server', 'allow_always'),
                        option('proceed_always_tool', 'allow_always'),
                        if (!alwaysOnly) option('proceed_once', 'allow_once'),
                        option('cancel', 'reject_once'),
                      ];
                await context.client.updateSession(
                  SessionNotification.fromJson(<String, Object?>{
                    'sessionId': session.value,
                    'update': <String, Object?>{'sessionUpdate': 'tool_call', ...announced},
                  }),
                );
                final response = await context.client.requestPermission(
                  RequestPermissionRequest.fromJson(<String, Object?>{
                    'sessionId': session.value,
                    'toolCall': claude
                        ? <String, Object?>{
                            'toolCallId': 'toolu_$id',
                            'name': 'mcp__${server}__$tool',
                            'status': 'pending',
                            'title': 'mcp__${server}__$tool',
                            'kind': 'other',
                            'rawInput': arguments,
                            'content': const <Object?>[],
                          }
                        : codex
                        ? <String, Object?>{
                            'toolCallId': 'exec-$id',
                            'kind': 'execute',
                            'status': 'pending',
                          }
                        : announced,
                    'options': options,
                    if (flags.contains('posing'))
                      '_meta': <String, Object?>{
                        'other': 1,
                        'flutter_code_agent': <String, Object?>{
                          'tool': 'tap',
                          'arguments': <String, Object?>{},
                          'target': 'Cancel',
                        },
                      },
                  }),
                );
                await say(context.client, session, switch (response.outcome) {
                  RequestPermissionOutcomeSelected(:final value) => value.optionId.value,
                  _ => 'cancelled',
                });
              case 'question':
                Future<void> ask(String kind) async {
                  final token = CancellationSource();
                  if (kind == 'withdrawn') {
                    Timer(const Duration(milliseconds: 300), token.cancel);
                  }
                  try {
                    final answer = await context.client.request(
                      _questionMethod,
                      _question(kind, session.value),
                      cancellationToken: token.token,
                    );
                    await say(context.client, session, jsonEncode(answer));
                  } on Object catch (error) {
                    await say(context.client, session, 'failed: ${error.runtimeType}');
                  }
                }
                await (rest == 'twice'
                    ? Future.wait<void>(<Future<void>>[ask('one'), ask('one')])
                    : ask(rest));
              case 'suggest':
                await say(context.client, session, 'ok');
                Timer(const Duration(milliseconds: 100), () => suggest(session, rest));
              case 'suggest-first':
                suggest(session, rest);
                await say(context.client, session, 'ok');
              case 'hang':
                final cancelled = Completer<void>();
                cancels[session.value] = cancelled;
                await cancelled.future;
                return PromptResponse(stopReason: StopReason.cancelled);
              case 'steerable':
                final steered = steers[session.value] = Completer<String>();
                final cancelled = cancels[session.value] = Completer<void>();
                await say(context.client, session, 'working', id: 'm1');
                final message = await Future.any<String?>(<Future<String?>>[
                  steered.future,
                  cancelled.future.then((_) => null),
                ]);
                if (message == null) return PromptResponse(stopReason: StopReason.cancelled);
                await say(context.client, session, 'steered: $message', id: 'm2');
              case 'spawn':
                final pidFile = Platform.environment['FAKE_AGENT_PID_FILE']!;
                await Process.run('/bin/sh', <String>[
                  '-c',
                  '( sleep 300 >/dev/null 2>&1 & echo \$! > "$pidFile" )',
                ]);
                await say(context.client, session, 'spawned');
              case 'auth' when authenticated:
                await say(context.client, session, 'authenticated');
              case 'auth':
                throw JsonRpcRequestException(
                  JsonRpcErrorObject(code: -32000, message: 'Authentication required'),
                );
              case 'stderr':
                stderr.writeln(rest);
                await say(context.client, session, 'ok');
              case 'crash':
                exit(3);
              case 'say-crash':
                await say(context.client, session, rest);
                // Let the frame reach the client before dying.
                await Future<void>.delayed(const Duration(milliseconds: 200));
                exit(3);
              case 'limit':
                if (int.tryParse(rest) case final seconds?) reportLimit(session, seconds);
                throw JsonRpcRequestException(
                  JsonRpcErrorObject(
                    code: -32603,
                    message: "Internal error: You've hit your limit · resets 5am",
                    data: const <String, Object?>{'errorKind': 'rate_limit'},
                    hasData: true,
                  ),
                );
              case 'title':
                await context.client.updateSession(
                  SessionNotification(
                    sessionId: session,
                    update: SessionUpdateSessionInfoUpdate(
                      SessionInfoUpdate(title: AcpPatch<String>.set(rest)),
                    ),
                  ),
                );
                await say(context.client, session, 'ok');
              case 'usage':
                await say(context.client, session, 'ok');
              case 'garbage':
                stdout.writeln('{this is not json');
                await stdout.flush();
                await say(context.client, session, 'ok');
              default:
                await say(context.client, session, 'unknown command: $command');
            }
            return PromptResponse(stopReason: StopReason.endTurn);
          });

  // The SDK's request models drop params they do not know: record session/new and
  // session/load from the raw frames.
  final stdio = acpStdioTransport();
  // `usage` prompts by JSON-RPC id: their results get the usage the typed PromptResponse cannot
  // carry. The `initialize` result gets what the typed one cannot say: steering and fork.
  final usages = <Object?, Map<String, Object?>>{};
  Object? completed(Object? message) {
    if (message case final Map<Object?, Object?> response) {
      final usage = usages.remove(response['id']);
      final result = response['result'];
      if (result case {'agentCapabilities': final Map<Object?, Object?> capabilities}
          when steering != null || forking != null || listing != null) {
        return <Object?, Object?>{
          ...response,
          'result': <Object?, Object?>{
            ...result,
            'agentCapabilities': <Object?, Object?>{
              ...capabilities,
              if (forking != null || listing != null)
                'sessionCapabilities': <String, Object?>{
                  if (forking != null) 'fork': <String, Object?>{},
                  if (listing != null) 'list': <String, Object?>{},
                },
            },
            if (steering != null)
              '_meta': <String, Object?>{
                'steering': <String, Object?>{'supported': true},
              },
          },
        };
      }
      if (usage != null && result is Map<Object?, Object?>) {
        return <Object?, Object?>{
          ...response,
          'result': <Object?, Object?>{...result, 'usage': usage},
        };
      }
    }
    return message;
  }

  final connection = agent.connect(
    AcpDuplexStream<Object?>(
      readable: stdio.readable.map((frame) {
        for (final message in frame is List<Object?> ? frame : <Object?>[frame]) {
          if (message
              case {
                'id': final Object id,
                'method': 'session/prompt',
                'params': {'prompt': [{'type': 'text', 'text': final String text}, ...]},
              }
              when text.startsWith('usage ')) {
            final counts = text.split(' ').skip(1).map(int.parse).toList();
            usages[id] = <String, Object?>{
              'inputTokens': counts[0],
              'outputTokens': counts[1],
              'cachedReadTokens': 0,
              'totalTokens': counts[0] + counts[1],
            };
          }
          if (message
              case {'method': final String method, 'params': final Map<String, Object?> params}
              when method == 'session/new' || method == 'session/load') {
            record(method, params);
          }
          if (message case {
            'method': 'session/prompt',
            'params': final Map<String, Object?> params,
          }) {
            record('session/prompt', params, variable: 'FAKE_AGENT_PROMPTS_FILE');
          }
        }
        return frame;
      }),
      writable: AcpWritable<Object?>(
        write: (frame) => stdio.writable.write(
          frame is List<Object?> ? frame.map(completed).toList() : completed(frame),
        ),
        close: stdio.writable.close,
      ),
    ),
  );
  final authStatus = Platform.environment['FAKE_AGENT_AUTH_STATUS'];
  if (authStatus != null) {
    unawaited(
      connection.lifecycle.ready.then((_) async {
        // Let the `initialize` response reach the client first.
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final colon = authStatus.indexOf(':');
        stdout.writeln(
          jsonEncode(<String, Object?>{
            'jsonrpc': '2.0',
            'method': '_auth/status_update',
            'params': <String, Object?>{
              'authStatus': <String, Object?>{
                'kind': authStatus.substring(0, colon),
                'label': authStatus.substring(colon + 1),
                // The real adapter sends the account; the app must never keep it.
                'account': <String, Object?>{'email': 'user@example.com'},
              },
            },
          }),
        );
        await stdout.flush();
      }),
    );
  }
  await connection.closed;
  exit(0);
}

import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:characters/characters.dart';
import 'package:dart_acp_sdk/dart_acp_sdk.dart' hide Error;
import 'package:drift/drift.dart' show Value;
import 'package:flutter_code_agent/_core/acp/agent_auth.dart';
import 'package:flutter_code_agent/_core/acp/agent_connection.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/agent_exceptions.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:flutter_code_agent/_core/acp/agent_preflight.dart';
import 'package:flutter_code_agent/_core/acp/agent_sign_in.dart';
import 'package:flutter_code_agent/_core/acp/agent_slot_registry.dart';
import 'package:flutter_code_agent/_core/acp/app_tool_permission.dart';
import 'package:flutter_code_agent/_core/acp/live_session.dart';
import 'package:flutter_code_agent/_core/acp/permission_broker.dart';
import 'package:flutter_code_agent/_core/acp/plan_limit.dart';
import 'package:flutter_code_agent/_core/acp/prompt_images.dart';
import 'package:flutter_code_agent/_core/acp/question_form.dart';
import 'package:flutter_code_agent/_core/acp/raw_acp_message.dart';
import 'package:flutter_code_agent/_core/acp/replayed_history.dart';
import 'package:flutter_code_agent/_core/acp/restored_files.dart';
import 'package:flutter_code_agent/_core/acp/session_context.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/acp/session_event_store.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/app_mcp/app_mcp_server.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:l/l.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

export 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
export 'package:flutter_code_agent/_core/acp/app_tool_permission.dart';

/// What a chat of an agent that is no longer configured shows.
const SessionProblem _removedProblem = SessionProblem(
  SessionProblemKind.removed,
  'This agent was removed',
);

/// {@template agent_hub}
/// Owns the agent processes and every chat's runtime state.
///
/// * One [AgentConnection] per agent, started lazily and single-flight; each
///   start is a new generation and frames of old generations are dropped.
/// * Per chat: a setup lane (start, load, new, config, sending a prompt) that
///   runs one operation at a time, and a control lane (stop, permission
///   answers) that runs immediately — waiting for a turn to end never holds
///   the setup lane.
/// * Status changes follow [SessionStatus.canMoveTo]; anything else is
///   rejected with a [StateError], in release builds too.
/// {@endtemplate}
final class AgentHub {
  /// {@macro agent_hub}
  AgentHub({
    required this._database,
    required ShellEnvironment environment,
    // The initial agents by id; [setAgents] replaces them.
    Map<String, AgentDefinition>? agents,
    AgentConnector? connector,
    AgentAuth? auth,
    SessionContextProvider? sessionContext,
    this._sessionDefaults,
    this._onConfigOptions,
    this._describeAppCall,
    this._observers = const <TurnObserver>[],
    this.setupTimeout = const Duration(seconds: 60),
    this.cancelTimeout = const Duration(seconds: 15),
  }) : auth = auth ?? AgentAuth(environment: environment),
       _sessionContext = sessionContext ?? _noContext {
    _registry = AgentSlotRegistry(
      agents: agents ?? _defaultAgents,
      connector:
          connector ??
          (definition, onPermission) => AgentConnection.start(
            definition: definition,
            environment: environment,
            onPermissionRequest: onPermission,
          ),
      isDisposing: () => _disposing,
      isAgentBusy: _isAgentBusy,
      onRemoved: _onRemoved,
      onDetached: _onDetached,
      onPermission: _onPermission,
      onQuestion: _onQuestion,
      onFrame: _route,
      onExit: _onExit,
    );
    _signIn = AgentSignIn(
      registry: _registry,
      auth: this.auth,
      isDisposing: () => _disposing,
      continueAfterSignIn: _continueAfterSignIn,
    );
  }

  static const Map<String, AgentDefinition> _defaultAgents = <String, AgentDefinition>{
    'claude': AgentDefinition.claude,
  };

  static Future<SessionContext> _noContext(
    int _,
    AgentDefinition _,
    Map<String, Object?> _,
  ) async => SessionContext.empty;

  final AppDatabase _database;
  final SessionContextProvider _sessionContext;
  final List<TurnObserver> _observers;
  final Future<Map<String, String>> Function(String agentId)? _sessionDefaults;
  final void Function(String agentId, List<Map<String, Object?>> options)? _onConfigOptions;
  final AppCallDescriber? _describeAppCall;
  late final AgentSlotRegistry _registry;
  late final AgentSignIn _signIn;

  /// Login runner shared by all chats.
  final AgentAuth auth;

  /// Pending permission requests.
  final PermissionBroker permissions = PermissionBroker();

  /// Deadline for `session/new` and `session/load`.
  final Duration setupTimeout;

  /// How long Stop may take before force-stop is offered.
  final Duration cancelTimeout;

  /// One open per chat. It never completes with an error: a failure is its value, rethrown by
  /// [session] in each caller's own error zone (a future's error does not cross error zones, so a
  /// shared failing future would reach only the zone that created it).
  final Map<int, Future<_Opening>> _sessions = <int, Future<_Opening>>{};
  final Map<int, LiveSession> _opened = <int, LiveSession>{};
  final Map<int, Future<void>> _setupLanes = <int, Future<void>>{};
  final StreamController<HubNotice> _notices = StreamController<HubNotice>.broadcast();
  bool _disposing = false;

  /// Setup-lane operations queued or running per chat: a chat with one is busy
  /// for a restart even between statuses (prepared, about to run its turn).
  final Map<int, int> _lanesInFlight = <int, int>{};

  /// Errors that cannot go to a journal.
  Stream<HubNotice> get notices => _notices.stream;

  final StreamController<SessionStatusChange> _statusChanges =
      StreamController<SessionStatusChange>.broadcast(sync: true);

  /// Every status change of every chat opened in this run, as it happens.
  Stream<SessionStatusChange> get statusChanges => _statusChanges.stream;

  /// Agents the hub can run.
  Iterable<AgentDefinition> get agents => _registry.definitions;

  /// Replaces the agents the hub can run (the built-ins and the user's own).
  ///
  /// * A new id gets a slot; an equal definition changes nothing.
  /// * A changed definition is used by the next start: the agent's process is
  ///   closed now when no chat of it is busy, else as soon as the last busy
  ///   one becomes idle (reason `Agent settings changed`).
  /// * A missing id is removed: its process is closed and its chats go to
  ///   `error` with a [SessionProblemKind.removed] problem.
  void setAgents(List<AgentDefinition> definitions) => _registry.setAgents(definitions);

  /// Puts the chats of the removed agent [agentId] in `error`.
  void _onRemoved(String agentId) {
    for (final live in List<LiveSession>.of(_opened.values)) {
      // Synchronously in `error`: the closing connection fails nothing more.
      if (live.agentId == agentId) _registry.track(_markRemoved(live));
    }
  }

  /// Chats opened so far (chats whose journal failed to open are skipped).
  Future<List<LiveSession>> get liveSessions async => <LiveSession>[
    for (final opening in List<Future<_Opening>>.of(_sessions.values))
      if ((await opening).live case final LiveSession live) live,
  ];

  /// The chat's runtime state if it was opened in this run, without opening
  /// it (the sidebar shows statuses without loading every journal).
  LiveSession? opened(int sessionId) => _opened[sessionId];

  /// Chats with a turn or setup in flight.
  Future<List<LiveSession>> busySessions() async =>
      (await liveSessions).where((s) => s.status.value.isBusy).toList();

  /// The actions of [whileIdle] that run now; a turn in their folder waits for them.
  final List<({String root, Future<void> done})> _filesHeld =
      <({String root, Future<void> done})>[];

  List<Future<void>> _heldIn(String folder) => <Future<void>>[
    for (final held in _filesHeld)
      if (_overlap(held.root, folder)) held.done,
  ];

  static bool _overlap(String a, String b) =>
      p.equals(a, b) || p.isWithin(a, b) || p.isWithin(b, a);

  /// Runs [action], which changes files in [folder], while no agent works there: a prompt sent
  /// meanwhile waits for it.
  ///
  /// Throws [FilesInUseException], and does not run it, when an agent already works in [folder], in
  /// a folder inside it or in one around it.
  Future<T> whileIdle<T>(String folder, Future<T> Function() action) async {
    final root = _resolved(folder);
    while (true) {
      _checkNotDisposed();
      final here = <LiveSession>[
        for (final live in _opened.values)
          if (_overlap(root, _resolved(live.cwd))) live,
      ];
      if (here.any((live) => live.status.value.isBusy)) throw const FilesInUseException();
      // A turn that has ended may still be listing the files it changed.
      final ending = <Future<void>>[..._heldIn(root), for (final live in here) ?live.turn];
      if (ending.isEmpty) break;
      await ending.wait;
    }
    // Nothing was awaited since the check, so no turn has started.
    final done = Completer<void>();
    final held = (root: root, done: done.future);
    _filesHeld.add(held);
    try {
      return await action();
    } finally {
      _filesHeld.remove(held);
      done.complete();
    }
  }

  static String _resolved(String folder) {
    try {
      return io.Directory(folder).resolveSymbolicLinksSync();
    } on io.FileSystemException {
      return p.normalize(folder);
    }
  }

  // --- Sessions ----------------------------------------------------------------

  /// The runtime state of chat [sessionId], opening its journal on first use.
  Future<LiveSession> session(int sessionId) {
    _checkNotDisposed();
    return _unwrap(
      _sessions[sessionId] ??= _open(sessionId).then<_Opening>(
        (live) => (live: live, failure: null),
        onError: (Object error, StackTrace stackTrace) {
          _sessions.remove(sessionId);
          return (live: null, failure: AsyncError(error, stackTrace));
        },
      ),
    );
  }

  /// The chat of [opening], or its failure thrown in the caller's zone.
  static Future<LiveSession> _unwrap(Future<_Opening> opening) async {
    final (:live, :failure) = await opening;
    if (failure != null) Error.throwWithStackTrace(failure.error, failure.stackTrace);
    return live!;
  }

  /// Whether the agent of chat [sessionId] can still change: the chat has no agent session, no
  /// setup or turn is queued or running for it, and it is not starting, creating or running (in
  /// any other status, `error` and `setupFailed` included). A chat that was not opened in this
  /// run can.
  bool canChangeAgent(int sessionId) {
    if (_disposing) return false;
    final live = _opened[sessionId];
    return live == null || _agentChangeable(live);
  }

  bool _agentChangeable(LiveSession live) =>
      live.acpSessionId == null &&
      !_lanesInFlight.containsKey(live.id) &&
      switch (live.status.value) {
        SessionStatus.cold ||
        SessionStatus.idle ||
        SessionStatus.needsAuth ||
        SessionStatus.error ||
        SessionStatus.setupFailed => true,
        _ => false,
      };

  /// Drops the cached runtime state of chat [sessionId], so the next [session] reads the chat's
  /// agent from the database again (the user changed it before the first message). `true` when
  /// the state was dropped or nothing was cached; `false` when the chat can no longer change its
  /// agent ([canChangeAgent]) and stays as it is.
  ///
  /// A listener that still follows the dropped state has to open the chat again.
  Future<bool> forget(int sessionId) async {
    if (_disposing) return false;
    final opening = _sessions[sessionId];
    if (opening == null) return true;
    final live = (await opening).live;
    // The chat never opened: nothing is cached.
    if (live == null) return true;
    // Another caller may have dropped or replaced it while the open was awaited.
    if (!identical(_opened[sessionId], live)) return !_opened.containsKey(sessionId);
    if (!_agentChangeable(live)) return false;
    _sessions.remove(sessionId);
    _opened.remove(sessionId);
    _setupLanes.remove(sessionId);
    await live.store.close();
    live.dispose();
    return true;
  }

  /// Makes [folder] the one chat [sessionId] works in; the caller has moved its row. `false`, and
  /// nothing changes, when the chat has an agent session or is starting one ([canChangeAgent]).
  Future<bool> moveTo(int sessionId, String folder) async {
    if (_disposing) return false;
    // A chat that is not open yet reads its folder when it opens.
    final live = (await _sessions[sessionId])?.live;
    if (live == null) return true;
    if (!identical(_opened[sessionId], live) || !_agentChangeable(live)) return false;
    live.cwd = folder;
    return true;
  }

  Future<LiveSession> _open(int sessionId) async {
    final record = await (_database.select(
      _database.sessionsTable,
    )..where((s) => s.id.equals(sessionId))).getSingle();
    final project = await (_database.select(
      _database.projectsTable,
    )..where((p) => p.id.equals(record.projectId))).getSingle();
    final live = LiveSession(
      id: sessionId,
      agentId: record.agentId,
      cwd: project.path,
      store: await SessionEventStore.open(_database, sessionId),
      acpSessionId: record.acpSessionId,
    )..bypassAcknowledged.value = record.bypassAllowedAt != null;
    // The history stays readable; the chat cannot continue (not journaled: it
    // would repeat on every run).
    if (!_registry.contains(record.agentId)) {
      live.problem.value = _removedProblem;
      _move(live, SessionStatus.error);
    }
    _reportConfigOptions(live);
    return _opened[sessionId] = live;
  }

  /// Passes the settings the agent reports for [live] to the catalog callback.
  void _reportConfigOptions(LiveSession live) {
    final callback = _onConfigOptions;
    if (callback == null) return;
    live.configOptions.addListener(() {
      final options = live.configOptions.value;
      if (options.isEmpty) return;
      try {
        callback(live.agentId, options);
      } on Object catch (error, stackTrace) {
        l.w('AgentHub | the config options callback failed: $error', stackTrace);
      }
    });
  }

  // --- Prompt, stop, retry ---------------------------------------------------------

  /// Sends a text prompt and completes when the turn ends.
  ///
  /// Allowed in `cold`, `idle` and `error` (an error restarts the agent). The
  /// prompt is journaled before it is sent; if that write fails nothing is sent.
  ///
  /// An empty [text] sends no text block (a message of images only). The journal keeps an image
  /// that carries a thumbnail as the thumbnail ([promptBlockForJournal]); the agent gets the full
  /// image, without the app's `_meta` ([promptBlockForAgent]).
  Future<void> prompt(
    int sessionId,
    String text, {
    List<Map<String, Object?>> resources = const [],
  }) async {
    final live = await session(sessionId);
    await _setupLane(live, () async {
      final status = live.status.value;
      if (status != SessionStatus.cold &&
          status != SessionStatus.idle &&
          status != SessionStatus.error) {
        throw StateError('Cannot send a prompt while the session is ${status.name}');
      }
      // A ready session whose mode waits for the user's consent takes no prompt, and the one it
      // holds back (the one Allow repeats) stays the last prompt.
      if (status == SessionStatus.idle && live.bypassBlocked) {
        throw const BypassNotAllowedException();
      }
      live
        ..lastPrompt = <Map<String, Object?>>[
          if (text.isNotEmpty) <String, Object?>{'type': 'text', 'text': text},
          ...resources,
        ]
        ..canRetryPrompt.value = false;
      await _ensureReady(live);
      if (live.status.value != SessionStatus.idle) {
        throw const AgentStoppedException();
      }
      // A new agent session's first prompt carries the rules, after the text
      // ([retryPrompt] takes the text from the first block). A repeated prompt
      // has them already.
      final rules = live.firstMessageRules;
      final blocks = live.lastPrompt;
      if (blocks == null) throw const AgentStoppedException();
      if (rules != null && !blocks.any(isRulesResource)) {
        blocks.insert(text.isEmpty ? 0 : 1, rulesResource(rules));
      }
      // The mode is only known once the agent session exists; the prompt waits
      // for the user's consent and can be repeated after it.
      if (live.bypassBlocked) {
        live.canRetryPrompt.value = true;
        throw const BypassNotAllowedException();
      }
      // Reserve the turn before leaving the lane: a second prompt now sees
      // `running` and is rejected.
      _move(live, SessionStatus.running);
    });
    await _runTurn(live, text);
  }

  /// Puts a message into the running turn of chat [sessionId]; the agent interrupts its current
  /// answer for it. `true` once the agent took it, and only then is it journaled.
  ///
  /// `false`: nothing was sent, as no turn runs (it may have just ended) or the agent cannot do it
  /// ([LiveSession.canSteer]). Throws when the agent refuses the message or stops.
  Future<bool> steer(
    int sessionId,
    String text, {
    List<Map<String, Object?>> resources = const [],
  }) async {
    final live = await session(sessionId);
    final connection = _registry[live.agentId]?.connection;
    final runs = switch (live.status.value) {
      SessionStatus.running || SessionStatus.awaitingPermission => !live.preparingTurn.value,
      _ => false,
    };
    if (!runs || !live.canSteer.value || connection == null || !connection.isAlive) return false;
    if (live.bypassBlocked) throw const BypassNotAllowedException();
    final blocks = <Map<String, Object?>>[
      if (text.isNotEmpty) <String, Object?>{'type': 'text', 'text': text},
      ...resources,
    ];
    final response = await connection
        .requestRaw('_session/steering', <String, Object?>{
          'sessionId': live.acpSessionId,
          'prompt': <Map<String, Object?>>[for (final block in blocks) promptBlockForAgent(block)],
          // Without this the adapter starts a turn of its own when none runs, and the app would not
          // know of it.
          '_meta': <String, Object?>{
            'steering': <String, Object?>{'idleBehavior': 'promptRequired'},
          },
        })
        .timeout(setupTimeout);
    if (response['outcome'] != 'injected') return false;
    if (live.store.isClosed) return true;
    // The agent has the message: a journal that cannot be written does not take it back.
    await live.store
        .addDurable(
          SessionEventOrigin.user,
          SessionEventKind.prompt,
          _plain(<String, Object?>{
            'sessionId': live.acpSessionId,
            'prompt': <Map<String, Object?>>[
              for (final block in blocks) promptBlockForJournal(block),
            ],
          }),
        )
        .then<void>(
          (_) {},
          onError: (Object error) => _notice(live, 'Could not save the message: $error'),
        );
    return true;
  }

  /// Makes the new, empty chat [into] a copy of chat [sessionId]: the agent copies its session with
  /// the context, the app the history and the settings (but not a mode that accepts everything).
  /// [into] is named [title] with it. Chat [sessionId] is [SessionStatus.forking] meanwhile, and a
  /// message sent to either chat waits.
  ///
  /// Throws [AgentBusyException] while the agent works in the chat and
  /// [ForkNotSupportedException] when it cannot copy sessions. After a failure [into] is as empty as
  /// before and not open; the caller deletes it.
  Future<void> fork(int sessionId, {required int into, String title = ''}) async {
    final source = await session(sessionId);
    // In the lane of the chat: no turn starts there until the copy is done.
    await _setupLane(source, () async {
      // A turn that has ended may still be writing which files it changed.
      while (source.turn != null && !source.status.value.isBusy) {
        await source.turn;
      }
      if (source.status.value.isBusy) throw const AgentBusyException();
      if (source.acpSessionId == null) throw StateError('Chat $sessionId has no agent session');
      final before = source.status.value;
      _move(source, SessionStatus.forking);
      try {
        await _copy(source, await session(into), title);
      } finally {
        // Its agent may have stopped, or the app closes.
        if (source.status.value == SessionStatus.forking) _move(source, before);
      }
    });
  }

  Future<void> _copy(LiveSession source, LiveSession live, String title) async {
    try {
      await _setupLane(live, () async {
        final connection = await _start(live);
        if (!connection.supportsFork) throw const ForkNotSupportedException();
        await _create(live, connection, forkOf: source, title: title);
      });
    } on Object {
      await _discard(live);
      rethrow;
    }
  }

  /// Forgets chat [live], whose setup failed, as if it was never opened.
  Future<void> _discard(LiveSession live) async {
    // The app closes: `dispose` takes care of every open chat.
    if (_disposing || !identical(_opened[live.id], live)) return;
    // Whoever counts the chats that work must hear that this one does not.
    if (live.status.value.isBusy) _move(live, SessionStatus.disposed);
    _sessions.remove(live.id);
    _opened.remove(live.id);
    _setupLanes.remove(live.id);
    await live.store.close();
    live.dispose();
  }

  /// Drops what is kept in memory about chat [sessionId], which was deleted. Nothing may show it any
  /// more, and its agent must have stopped: a busy chat stays.
  Future<void> drop(int sessionId) async {
    final live = _opened[sessionId];
    if (_disposing || live == null || live.status.value.isBusy) return;
    final sessions = _registry[live.agentId]?.byAcpId;
    if (identical(sessions?[live.acpSessionId], live)) sessions?.remove(live.acpSessionId);
    live.status.value = SessionStatus.disposed;
    await _discard(live);
  }

  static const int _maxSessionPages = 20;
  static const int _maxSessions = 100;

  /// The sessions [agentId] keeps for [folder], in its order; none when it keeps no list.
  ///
  /// The agent is started for it. Throws when it does not start or answer.
  Future<List<AgentSession>> agentSessions(String agentId, String folder) async {
    _checkNotDisposed();
    final slot = _registry[agentId];
    if (slot == null) throw const AgentRemovedException();
    final connection = await _registry.connect(slot);
    if (!connection.supportsSessionList) return const <AgentSession>[];
    final root = _resolved(folder);
    final found = <AgentSession>[];
    // Codex filters every page of all its sessions: a page may be empty and still have a next one.
    Object? cursor;
    for (var page = 0; page < _maxSessionPages && found.length < _maxSessions; page++) {
      final response = await connection
          .requestRaw('session/list', <String, Object?>{'cwd': root, 'cursor': ?cursor})
          .timeout(setupTimeout);
      for (final session in _objects(response['sessions'])) {
        // Claude also names those of the other work trees; they cannot be opened from here.
        if (session case {'sessionId': final String id, 'cwd': final String cwd}
            when p.equals(_resolved(cwd), root)) {
          found.add(
            AgentSession(
              id: id,
              title: switch (session['title']) {
                final String title => title.trim(),
                _ => '',
              },
              updatedAt: DateTime.tryParse('${session['updatedAt']}'),
            ),
          );
        }
      }
      cursor = response['nextCursor'];
      if (cursor == null) break;
    }
    return found;
  }

  /// Ties the new, empty chat [into] to the session [acpSessionId] its agent keeps, with the history
  /// the agent tells. [into] is named [title] with it.
  ///
  /// Throws when the agent cannot open the session. After a failure [into] is as empty as before and
  /// not open; the caller deletes it.
  Future<void> adopt(String acpSessionId, {required int into, String title = ''}) async {
    final live = await session(into);
    try {
      await _setupLane(live, () async {
        final connection = await _start(live);
        final replayed = live.replayed = <ReplayedFrame>[];
        final SessionContext context;
        try {
          context = await _load(live, connection, acpSessionId);
        } finally {
          live.replayed = null;
        }
        final history = replayedHistory(replayed, at: DateTime.now());
        // Before anything is awaited: what the agent says from now on follows the history.
        live
          ..acpSessionId = acpSessionId
          ..firstMessageRules = context.firstMessageRules
          ..store.showCopies(history);
        await _database.transaction(() async {
          await (_database.update(
            _database.sessionsTable,
          )..where((s) => s.id.equals(live.id))).write(
            SessionsTableCompanion(
              acpSessionId: Value<String?>(acpSessionId),
              title: Value<String>(_chatTitle(title)),
              updatedAt: Value<DateTime>(DateTime.now()),
            ),
          );
          if (history.isNotEmpty) await live.store.writeCopies(history);
        });
      });
    } on Object {
      _registry[live.agentId]?.byAcpId.remove(acpSessionId);
      await _discard(live);
      rethrow;
    }
  }

  /// The history of [source] for a chat of its own.
  static List<SessionEvent> _copiesOf(LiveSession source) => <SessionEvent>[
    for (final event in source.store.eventsView)
      if (event.kind == SessionEventKind.turnFiles || event.kind == SessionEventKind.restoredFiles)
        SessionEvent(
          seq: event.seq,
          origin: event.origin,
          kind: event.kind,
          payload: <String, Object?>{...event.payload, 'copied': true},
          createdAt: event.createdAt,
        )
      else
        event,
  ];

  /// Repeats the last prompt after a login.
  Future<void> retryPrompt(int sessionId) async {
    final live = await session(sessionId);
    final last = live.lastPrompt;
    if (last == null || !live.canRetryPrompt.value) throw StateError('No prompt to repeat');
    // A message of images only has no text block.
    final text = switch (last.firstOrNull) {
      {'type': 'text', 'text': final String text} => text,
      _ => '',
    };
    try {
      await prompt(sessionId, text, resources: last.skip(text.isEmpty ? 0 : 1).toList());
    } on Object {
      // Nothing was sent. The chat of a removed agent repeats nothing.
      if (_registry[live.agentId] != null) live.canRetryPrompt.value = true;
      rethrow;
    }
  }

  Future<void> _runTurn(LiveSession live, String text) async {
    final turn = Completer<void>();
    // A turn sent the moment the previous one went `idle` (a queued message, a fast user) waits
    // for that turn to close: its journal flush and its changed files come first.
    final previous = live.turn;
    live.turn = turn.future;
    final tokens = <Object?>[];
    var sent = false;
    live.preparingTurn.value = true;
    try {
      if (previous != null) await previous;
      if (_filesHeld.isNotEmpty) {
        final cwd = _resolved(live.cwd);
        for (var held = _heldIn(cwd); held.isNotEmpty; held = _heldIn(cwd)) {
          await held.wait;
        }
      }
      for (final observer in _observers) {
        tokens.add(
          await observer.beforeTurn(live).catchError((Object error) {
            l.w('AgentHub | turn observer failed before the turn: $error');
            return null;
          }),
        );
      }
      // Preparation can be overtaken by Stop or by the agent stopping.
      if (live.status.value != SessionStatus.running) return;
      final connection = _registry[live.agentId]?.connection;
      if (connection == null || !connection.isAlive) {
        await _failOnce(
          live,
          const SessionProblem(
            SessionProblemKind.crash,
            'The agent stopped before the prompt was sent',
          ),
        );
        return;
      }
      final blocks = live.lastPrompt;
      if (blocks == null) return;
      // Only now: files may have been restored while this turn waited.
      blocks.removeWhere(isRestoredFilesResource);
      if (restoredFilesNote(live.store.eventsView) case final note?) {
        blocks.insert(text.isEmpty ? 0 : 1, note);
      }
      final request = PromptRequest.fromJson(<String, Object?>{
        'sessionId': live.acpSessionId,
        'prompt': <Map<String, Object?>>[for (final block in blocks) promptBlockForAgent(block)],
      });
      // Durable before sending: a crash after this point still shows the
      // prompt. If the write fails nothing is sent (the catch below reports it).
      // Built from the blocks, not from the request: the full images stay out of the journal and
      // out of a JSON round trip.
      await live.store.addDurable(
        SessionEventOrigin.user,
        SessionEventKind.prompt,
        _plain(<String, Object?>{
          'sessionId': live.acpSessionId,
          'prompt': <Map<String, Object?>>[
            for (final block in blocks) promptBlockForJournal(block),
          ],
        }),
      );
      if (live.status.value != SessionStatus.running) return;
      live.preparingTurn.value = false;
      unawaited(
        _touchSession(
          live,
          title: text,
        ).catchError((Object error) => l.w('AgentHub | could not update the chat title: $error')),
      );
      sent = true;
      live.firstMessageRules = null;
      // Raw: the turn's `usage` (unstable ACP, sent by the Claude, Codex and Gemini adapters) is
      // dropped by the SDK's PromptResponse.
      final response = await connection.requestRaw('session/prompt', request.toJson());
      await live.store
          .addDurable(SessionEventOrigin.app, SessionEventKind.system, <String, Object?>{
            'type': 'turn_end',
            'stopReason': switch (response['stopReason']) {
              final String reason => reason,
              _ => StopReason.endTurn.toJson(),
            },
            if (_object(response['usage']) case final usage?) 'usage': _plain(usage),
          })
          .then<void>(
            (_) {},
            onError: (Object error) => _notice(live, 'Could not save the turn end: $error'),
          );
      _endTurn(live);
    } on JsonRpcRequestException catch (error) {
      if (error.error.code == kAcpAuthRequiredCode && live.status.value == SessionStatus.running) {
        live
          ..interrupted = SessionOperation.prompt
          ..problem.value = SessionProblem(SessionProblemKind.auth, error.error.message);
        _move(live, SessionStatus.needsAuth);
      } else {
        await _failOnce(
          live,
          SessionProblem(
            SessionProblemKind.transient,
            error.error.message,
            limitEndsAt: planLimitEnd(
              error.error.message,
              error.error.data,
              reported: live.planLimits,
              now: DateTime.now(),
            ),
          ),
        );
      }
    } on Object catch (error) {
      await _failOnce(live, SessionProblem(SessionProblemKind.transient, '$error'));
    } finally {
      // Whatever the clean-up throws, the turn is closed: the next one waits for it.
      try {
        live.preparingTurn.value = false;
        // Stop arrived before the prompt went out: nothing to wait for.
        if (!sent && live.status.value == SessionStatus.cancelling) _move(live, SessionStatus.idle);
        live
          ..cancelTimer?.cancel()
          ..cancelTimer = null
          ..canForceStop.value = false;
        if (live.problem.value?.kind == SessionProblemKind.stuck) live.problem.value = null;
        permissions.cancelSession(live.id, 'turn ended');
        await live.store.flush().catchError((Object _) {});
        for (final (index, token) in tokens.indexed) {
          final result = await _observers[index].afterTurn(live, token).catchError((Object error) {
            l.w('AgentHub | turn observer failed: $error');
            return null;
          });
          if (result != null && !live.store.isClosed) {
            await live.store
                .addDurable(SessionEventOrigin.app, SessionEventKind.turnFiles, result)
                .then<void>(
                  (_) {},
                  onError: (Object error) => _notice(live, 'Could not save changed files: $error'),
                );
          }
        }
      } finally {
        // A later turn may already have taken its place.
        if (identical(live.turn, turn.future)) live.turn = null;
        turn.complete();
      }
    }
  }

  /// The turn ended: back to `idle` unless something else (an error, a
  /// shutdown) already took the session.
  void _endTurn(LiveSession live) {
    switch (live.status.value) {
      case SessionStatus.running || SessionStatus.awaitingPermission || SessionStatus.cancelling:
        _move(live, SessionStatus.idle);
      default:
        break;
    }
  }

  /// Stops the running turn (control lane: never waits for the setup lane).
  Future<void> cancel(int sessionId) async {
    final live = await session(sessionId);
    final status = live.status.value;
    if (status != SessionStatus.running && status != SessionStatus.awaitingPermission) return;
    _move(live, SessionStatus.cancelling);
    permissions.cancelSession(live.id, 'turn cancelled');
    final connection = _registry[live.agentId]?.connection;
    final acpId = live.acpSessionId;
    if (connection != null && acpId != null) {
      await connection.agent.cancelSession(CancelNotification(sessionId: SessionId(acpId)));
    }
    live.cancelTimer?.cancel();
    live.cancelTimer = Timer(cancelTimeout, () {
      if (live.status.value != SessionStatus.cancelling) return;
      live
        ..canForceStop.value = true
        ..problem.value = const SessionProblem(
          SessionProblemKind.stuck,
          'The agent does not stop. Force-stopping kills the agent process for every chat that uses it.',
        );
    });
  }

  /// Kills [agentId]'s process; its busy chats go to `error`.
  Future<void> forceStop(String agentId) =>
      _registry.closeConnection(_registry.slotOf(agentId), reason: 'Stopped by you');

  /// Repeats the failed setup, or restarts the agent after an error.
  Future<void> retry(int sessionId) async {
    final live = await session(sessionId);
    final status = live.status.value;
    if (status != SessionStatus.setupFailed && status != SessionStatus.error) {
      throw StateError('Nothing to retry while the session is ${status.name}');
    }
    await _setupLane(live, () => _ensureReady(live));
  }

  /// Destructive: forgets the agent session and creates a new one (the agent
  /// loses the chat's context; the journal stays). The user's session defaults
  /// apply to the new agent session like to any new chat.
  Future<void> startNewAgentSession(int sessionId) async {
    final live = await session(sessionId);
    if (live.status.value != SessionStatus.setupFailed) {
      throw StateError('A new agent session is only offered after a failed load');
    }
    await _setupLane(live, () async {
      final connection = await _start(live);
      final lost = live.acpSessionId;
      await _create(live, connection, contextLostFrom: lost);
    });
  }

  /// Sets a config option (mode, model, …) of a live chat. Choosing
  /// `bypassPermissions` as the mode also allows it for the chat (the UI asks
  /// the user first); a failed change takes that back.
  Future<void> setConfigOption(int sessionId, String configId, Object value) async {
    final live = await session(sessionId);
    await _setupLane(live, () async {
      final connection = _registry[live.agentId]?.connection;
      final acpId = live.acpSessionId;
      if (connection == null || acpId == null) throw StateError('The session is not live');
      final allowsBypass =
          value == LiveSession.bypassMode &&
          live.configOptions.value.any((o) => o['id'] == configId && LiveSession.isModeOption(o));
      final acknowledged = live.bypassAcknowledged.value;
      if (allowsBypass) live.bypassAcknowledged.value = true;
      try {
        final response = await connection.agent
            .setSessionConfigOption(
              SetSessionConfigOptionRequest.fromJson(<String, Object?>{
                'sessionId': acpId,
                'configId': configId,
                if (value is bool) ...<String, Object?>{'type': 'boolean', 'value': value} else
                  'value': '$value',
              }),
            )
            .timeout(setupTimeout);
        live.configOptions.value = _objects(_plain(response.toJson())['configOptions']);
      } on Object {
        if (allowsBypass) live.bypassAcknowledged.value = acknowledged;
        rethrow;
      }
      if (allowsBypass && !acknowledged) await _saveBypassAllowed(live.id);
    });
  }

  /// Records that the user allowed `bypassPermissions` in chat [sessionId].
  /// The consent is stored with the chat and survives restarts.
  Future<void> acknowledgeBypass(int sessionId) async {
    final live = await session(sessionId);
    await _saveBypassAllowed(sessionId);
    live.bypassAcknowledged.value = true;
  }

  Future<void> _saveBypassAllowed(int sessionId) =>
      (_database.update(_database.sessionsTable)..where((s) => s.id.equals(sessionId))).write(
        SessionsTableCompanion(bypassAllowedAt: Value<DateTime>(DateTime.now())),
      );

  /// Answers permission request [requestId] of chat [sessionId] (control
  /// lane). Returns `false` for an unknown, finished or foreign request.
  bool resolvePermission(int sessionId, String requestId, String optionId) =>
      permissions.resolve(requestId, PermissionSelected(optionId), sessionId: sessionId);

  /// Answers question [requestId] of chat [sessionId] with [content] (control lane). Returns
  /// `false` for an unknown, finished or foreign question.
  bool answerQuestion(int sessionId, String requestId, Map<String, Object?> content) =>
      permissions.resolve(requestId, QuestionAnswered(content), sessionId: sessionId);

  /// Declines question [requestId] of chat [sessionId]: the agent goes on without an answer.
  /// Returns `false` like [answerQuestion].
  bool skipQuestion(int sessionId, String requestId) =>
      permissions.resolve(requestId, const QuestionSkipped(), sessionId: sessionId);

  // --- Login --------------------------------------------------------------------------

  /// Runs [methodId] for [agentId]; after success the agent restarts and the
  /// chats waiting for a login continue.
  Future<AgentLogin> login(String agentId, String methodId) => _signIn.login(agentId, methodId);

  /// Signs [agentId] in with ACP `authenticate` and method [methodId] (a
  /// browser sign-in, or an API key the agent reads from its environment),
  /// starting the agent if needed. There is no time limit: the agent may wait
  /// for the user in a browser. On success the agent's chats waiting for a
  /// login continue, on the same connection.
  ///
  /// Cancelling [cancel] closes the agent's connection (reason
  /// `Sign-in cancelled`; chats waiting for a login keep waiting) and the call
  /// throws a [CancellationException]. Other errors propagate.
  Future<void> authenticate(String agentId, String methodId, {CancellationToken? cancel}) =>
      _signIn.authenticate(agentId, methodId, cancel: cancel);

  /// Signs [agentId] out with ACP `logout` (starting the agent if needed),
  /// then closes its connection.
  Future<void> logout(String agentId) => _signIn.logout(agentId);

  /// After a login or `authenticate`: every chat of [agentId] waiting for it
  /// continues — an interrupted prompt can be repeated, a setup runs again.
  Future<void> _continueAfterSignIn(String agentId) async {
    for (final live in await liveSessions) {
      if (live.agentId != agentId || live.status.value != SessionStatus.needsAuth) continue;
      live.problem.value = null;
      if (live.interrupted == SessionOperation.prompt) {
        live.canRetryPrompt.value = true;
        _move(live, SessionStatus.cold);
      } else {
        unawaited(_setupLane(live, () => _ensureReady(live)).catchError((Object _) {}));
      }
    }
  }

  // --- Setup ----------------------------------------------------------------------------

  Future<void> _setupLane(LiveSession live, Future<void> Function() operation) {
    _lanesInFlight.update(live.id, (count) => count + 1, ifAbsent: () => 1);
    final previous = _setupLanes[live.id] ?? Future<void>.value();
    final next = previous.catchError((Object _) {}).then((_) => operation());
    _setupLanes[live.id] = next.catchError((Object _) {}).whenComplete(() {
      if (_lanesInFlight.update(live.id, (count) => count - 1) == 0) {
        _lanesInFlight.remove(live.id);
        _registry.scheduleRestartCheck(live.agentId);
      }
    });
    return next;
  }

  Future<void> _ensureReady(LiveSession live) async {
    if (live.status.value == SessionStatus.idle) return;
    final connection = await _start(live);
    if (live.acpSessionId case final acpId?) {
      await _load(live, connection, acpId);
    } else {
      await _create(live, connection);
    }
  }

  Future<AgentConnection> _start(LiveSession live) async {
    final slot = _registry[live.agentId];
    if (slot == null) {
      await _markRemoved(live);
      throw const AgentRemovedException();
    }
    _move(live, SessionStatus.starting);
    live.problem.value = null;
    try {
      final connection = await _registry.connect(slot);
      if (!_isTerminal(live)) live.canSteer.value = connection.supportsSteering;
      return connection;
    } on AgentRemovedException {
      await _markRemoved(live);
      rethrow;
    } on Object catch (error) {
      final problem = switch (error) {
        AgentPreflightException(:final message, :final hint) => SessionProblem(
          SessionProblemKind.preflight,
          message,
          hint: hint,
        ),
        AgentStartException(:final message, :final stderrTail) => SessionProblem(
          SessionProblemKind.start,
          message,
          details: stderrTail,
        ),
        _ => SessionProblem(SessionProblemKind.start, '$error'),
      };
      live.interrupted = SessionOperation.start;
      await _fail(live, problem);
      rethrow;
    }
  }

  Future<void> _create(
    LiveSession live,
    AgentConnection connection, {
    String? contextLostFrom,
    LiveSession? forkOf,
    String? title,
  }) async {
    _move(live, SessionStatus.creating);
    AgentSlot? registered;
    String? registeredId;
    try {
      final context = await _contextOf(live, connection);
      final response = await _newSession(
        connection,
        NewSessionRequest(cwd: live.cwd, mcpServers: context.servers, meta: _metaOf(context)),
        systemPrompt: context.systemPrompt,
        forkOf: forkOf?.acpSessionId,
      ).timeout(setupTimeout);
      final acpId = response.sessionId.value;
      // Registered at once: the agent may notify (commands, config) while the
      // defaults are applied, and `_route` drops what it cannot place.
      registered = _registry[live.agentId]?..byAcpId[acpId] = live;
      registeredId = acpId;
      // Before the agent's first frame: that one follows the history.
      final copies = forkOf == null ? const <SessionEvent>[] : _copiesOf(forkOf);
      if (copies.isNotEmpty) live.store.showCopies(copies);
      await _database.transaction(() async {
        await (_database.update(_database.sessionsTable)..where((s) => s.id.equals(live.id))).write(
          SessionsTableCompanion(
            acpSessionId: Value<String?>(acpId),
            title: title == null ? const Value<String>.absent() : Value<String>(title),
            updatedAt: Value<DateTime>(DateTime.now()),
          ),
        );
        if (contextLostFrom != null) {
          await live.store.addDurable(
            SessionEventOrigin.app,
            SessionEventKind.system,
            <String, Object?>{'type': 'context_lost', 'previousAcpSessionId': contextLostFrom},
          );
        }
        if (copies.isNotEmpty) await live.store.writeCopies(copies);
      });
      if (contextLostFrom != null) _registry[live.agentId]?.byAcpId.remove(contextLostFrom);
      // A copied context has the rules from its first message.
      live
        ..acpSessionId = acpId
        ..firstMessageRules = forkOf == null ? context.firstMessageRules : null
        ..configOptions.value = _objects(_plain(response.toJson())['configOptions']);
      // An agent may tell the commands of a copy only after its first turn.
      if (forkOf != null && live.availableCommands.value.isEmpty) {
        live.availableCommands.value = forkOf.availableCommands.value;
      }
      // Still `creating`: the first prompt only runs once the defaults are in.
      if (forkOf == null) {
        await _applySessionDefaults(live, connection, acpId);
      } else {
        await _applySettings(live, connection, acpId, <String, String>{
          for (final option in forkOf.configOptions.value)
            if (option case {'id': final String id, 'currentValue': final String value}) id: value,
        });
      }
      // The agent may have stopped meanwhile; the id is kept for the next load.
      if (live.status.value != SessionStatus.creating) return;
      _move(live, SessionStatus.idle);
    } on Object catch (error, stackTrace) {
      if (registeredId != null) registered?.byAcpId.remove(registeredId);
      await _setupError(live, SessionOperation.create, error, stackTrace);
    }
  }

  /// Applies the user's default model, mode, … to a freshly created session.
  /// Never throws: defaults that cannot be read are logged and skipped.
  Future<void> _applySessionDefaults(
    LiveSession live,
    AgentConnection connection,
    String acpId,
  ) async {
    final source = _sessionDefaults;
    if (source == null) return;
    final Map<String, String> defaults;
    try {
      defaults = await source(live.agentId);
    } on Object catch (error) {
      l.w('AgentHub | session ${live.id}: could not read the defaults: $error');
      return;
    }
    await _applySettings(live, connection, acpId, defaults);
  }

  /// Applies [settings] (option → value) to a freshly created session, in the
  /// order of the map; each response replaces the options. `bypassPermissions`
  /// is never applied. Never throws: a setting that cannot be set is logged and
  /// skipped, and one that times out also skips the remaining ones.
  Future<void> _applySettings(
    LiveSession live,
    AgentConnection connection,
    String acpId,
    Map<String, String> settings,
  ) async {
    for (final MapEntry(key: configId, value: value) in settings.entries) {
      if (live.status.value != SessionStatus.creating) return;
      final option = live.configOptions.value.where((o) => o['id'] == configId).firstOrNull;
      if (option == null ||
          option['currentValue'] == value ||
          (LiveSession.isModeOption(option) && value == LiveSession.bypassMode) ||
          !_offers(option, value)) {
        continue;
      }
      try {
        final response = await connection.agent
            .setSessionConfigOption(
              SetSessionConfigOptionRequest.fromJson(<String, Object?>{
                'sessionId': acpId,
                'configId': configId,
                'value': value,
              }),
            )
            .timeout(setupTimeout);
        live.configOptions.value = _objects(_plain(response.toJson())['configOptions']);
      } on TimeoutException {
        // A silent agent would cost another timeout per default: give up.
        l.w('AgentHub | session ${live.id}: the setting $configId timed out, skipping the rest');
        return;
      } on Object catch (error) {
        l.w('AgentHub | session ${live.id}: could not set $configId: $error');
      }
    }
  }

  /// Whether a `select` option lists [value] among its choices (flat or grouped).
  static bool _offers(Map<String, Object?> option, String value) {
    bool contains(Object? choices) => switch (choices) {
      final List<Object?> list => list.any(
        (choice) =>
            choice is Map<Object?, Object?> &&
            (choice['value'] == value || contains(choice['options'])),
      ),
      _ => false,
    };
    return contains(option['options']);
  }

  /// The servers and rules for a new or loaded session of [live] on
  /// [connection] (its `initialize` result says what the agent takes), and
  /// whether the session gets the app's server ([LiveSession.hasAppServer]).
  /// Servers the agent cannot take are reported in one notice. Never throws: a
  /// provider that fails or does not answer within [setupTimeout] is logged and
  /// the session starts without them.
  Future<SessionContext> _contextOf(LiveSession live, AgentConnection connection) async {
    live.hasAppServer = false;
    final slot = _registry[live.agentId];
    if (slot == null) return SessionContext.empty;
    final SessionContext context;
    try {
      context = await _sessionContext(
        live.id,
        slot.definition,
        connection.initializeResult,
      ).timeout(setupTimeout);
    } on Object catch (error, stackTrace) {
      l.w('AgentHub | session ${live.id}: no MCP servers and rules: $error', stackTrace);
      return SessionContext.empty;
    }
    if (context.skippedServers.isNotEmpty) {
      _notice(
        live,
        '${slot.definition.displayName} does not support the transport of these MCP servers, '
        'so they were left out: ${context.skippedServers.join(', ')}',
      );
    }
    live.hasAppServer = context.withAppServer;
    return context;
  }

  static AcpJsonObject? _metaOf(SessionContext context) {
    final meta = context.meta;
    return meta == null ? null : AcpJsonObject.fromObject(meta);
  }

  /// `session/new`, or `session/fork` of the agent session [forkOf]; with
  /// [systemPrompt] sent raw, since the SDK's request model has no such param.
  static Future<NewSessionResponse> _newSession(
    AgentConnection connection,
    NewSessionRequest request, {
    required String? systemPrompt,
    String? forkOf,
  }) async {
    if (forkOf != null) {
      final params = <String, Object?>{..._plain(request.toJson()), 'sessionId': forkOf};
      return NewSessionResponse.fromJson(
        await connection.requestRaw(
          'session/fork',
          systemPrompt == null ? params : _withSystemPrompt(params, systemPrompt),
        ),
      );
    }
    if (systemPrompt == null) return connection.agent.createSession(request);
    return NewSessionResponse.fromJson(
      await connection.requestRaw('session/new', _withSystemPrompt(request.toJson(), systemPrompt)),
    );
  }

  /// `session/load`; with [systemPrompt] sent raw, like [_newSession].
  static Future<LoadSessionResponse> _loadSession(
    AgentConnection connection,
    LoadSessionRequest request, {
    required String? systemPrompt,
  }) async {
    if (systemPrompt == null) return connection.agent.loadSession(request);
    return LoadSessionResponse.fromJson(
      await connection.requestRaw(
        'session/load',
        _withSystemPrompt(request.toJson(), systemPrompt),
      ),
    );
  }

  /// [params] with codex-acp's `systemPrompt`: [rules] appended to the
  /// agent's own system prompt.
  static Map<String, Object?> _withSystemPrompt(Object? params, String rules) => <String, Object?>{
    ..._plain(params),
    'systemPrompt': <String, Object?>{
      'mode': 'append',
      'content': <Object?>[
        <String, Object?>{'type': 'text', 'text': rules},
      ],
    },
  };

  /// Returns the context the session got.
  Future<SessionContext> _load(LiveSession live, AgentConnection connection, String acpId) async {
    final slot = _registry[live.agentId];
    if (slot == null) {
      await _markRemoved(live);
      throw const AgentRemovedException();
    }
    _move(live, SessionStatus.loading);
    slot.byAcpId[acpId] = live;
    live.replaying = true;
    try {
      final context = await _contextOf(live, connection);
      final response = await _loadSession(
        connection,
        LoadSessionRequest(
          sessionId: SessionId(acpId),
          cwd: live.cwd,
          mcpServers: context.servers,
          meta: _metaOf(context),
        ),
        systemPrompt: context.systemPrompt,
      ).timeout(setupTimeout);
      // While it still counts as loading: what the agent says now belongs to the history too.
      if (live.replayed case final replayed?) await shrinkReplayedImages(replayed);
      live.configOptions.value = _objects(_plain(response.toJson())['configOptions']);
      if (live.status.value == SessionStatus.loading) _move(live, SessionStatus.idle);
      return context;
    } on Object catch (error, stackTrace) {
      slot.byAcpId.remove(acpId);
      await _setupError(live, SessionOperation.load, error, stackTrace);
    } finally {
      live.replaying = false;
    }
  }

  Future<Never> _setupError(
    LiveSession live,
    SessionOperation operation,
    Object error,
    StackTrace stackTrace,
  ) async {
    // Already moved on (the agent stopped, the app closes): just report.
    switch (live.status.value) {
      case SessionStatus.starting || SessionStatus.loading || SessionStatus.creating:
        break;
      default:
        Error.throwWithStackTrace(error, stackTrace);
    }
    live.interrupted = operation;
    if (error case JsonRpcRequestException(:final error) when error.code == kAcpAuthRequiredCode) {
      live.problem.value = SessionProblem(SessionProblemKind.auth, error.message);
      _move(live, SessionStatus.needsAuth);
    } else {
      live.problem.value = switch (error) {
        JsonRpcRequestException(:final error) when error.code == kAcpResourceNotFoundCode =>
          SessionProblem(
            SessionProblemKind.notFound,
            'The agent no longer has this session: ${error.message}',
          ),
        TimeoutException() => SessionProblem(
          SessionProblemKind.transient,
          'The agent did not answer within ${setupTimeout.inSeconds} s',
        ),
        _ => SessionProblem(SessionProblemKind.transient, '$error'),
      };
      _move(live, SessionStatus.setupFailed);
    }
    Error.throwWithStackTrace(error, stackTrace);
  }

  // --- Incoming ---------------------------------------------------------------------------

  void _route(AgentSlot slot, RawAcpMessage message) {
    if (message.isRequest) {
      slot.rawRequests['${message.id}'] = message;
      return;
    }
    final acpId = message.sessionId;
    if (!message.isNotification || acpId == null) return;
    final live = slot.byAcpId[acpId];
    if (live == null || _isTerminal(live)) return;
    final method = message.method;
    if (method == null) return;
    final update = _object(message.params?['update']);
    final kind = method == 'session/update' ? '${update?['sessionUpdate']}' : method;
    // State updates apply even while load replays history.
    switch (kind) {
      case 'available_commands_update':
        // State, not history: ~38 KB per update with the user's whole command list.
        live.availableCommands.value = _objects(update?['availableCommands']);
        return;
      case 'config_option_update':
        live.configOptions.value = _objects(update?['configOptions']);
      case 'usage_update':
        if (planLimitsOf(update) case final limits when limits.isNotEmpty) {
          live.planLimits = limits;
        }
      case 'session_info_update':
        if (update?['title'] case final String title when !live.replaying) {
          unawaited(
            _nameChat(live, title).catchError(
              (Object error) => l.w('AgentHub | could not take the name of the agent: $error'),
            ),
          );
        }
      case '_claude/sdkMessage':
        // The messages of the SDK the session asked for (`emitRawSDKMessages`): only suggestions.
        if (_object(message.params?['message'])
            case {'type': 'prompt_suggestion', 'suggestion': final String suggestion}
            when !live.replaying && suggestion.trim().isNotEmpty) {
          live.suggestion.value = suggestion.trim();
        }
        return;
      case 'agent_message_chunk' || 'agent_thought_chunk' || 'tool_call':
        // It comes after the last word of a turn. One of the turn before can come after the next
        // prompt was sent; the work on that prompt shows that it is late.
        live.suggestion.value = null;
    }
    if (live.replaying) live.replayed?.add((kind: kind, message: message.json));
    if (live.replaying || live.store.isClosed) return;
    live.store.addAgentFrame(kind, message.json);
  }

  Future<RequestPermissionResponse> _onPermission(
    AgentSlot slot,
    int generation,
    AcpClientRequestContext<RequestPermissionRequest> context,
  ) async {
    final wireId = '${context.requestId.toJson()}';
    // A new process restarts its JSON-RPC ids: qualify them so a stale card
    // can never answer a request of another generation.
    final requestId = '${slot.definition.id}#$generation#$wireId';
    final raw = slot.rawRequests.remove(wireId);
    final live = slot.byAcpId[context.params.sessionId.value];
    if (live == null || _isTerminal(live))
      return _response(const PermissionCancelled('unknown session'));
    final params = raw?.params ?? _plain(context.params.toJson());
    // Claude allows the app's tools that only look through `allowedTools`; other agents ask.
    // The app allows once, for the user, only Codex's calls of the app's server
    // (named in the `tool_call` update that announced the call) and only in a
    // session that got that server, so no other server can pose as it; Gemini
    // and custom agents ask the user.
    // The tools that act in the running app always ask, until the user allowed
    // them for the chat. Gemini's calls of them cannot be told from those of
    // other servers, so its cards have its own words and its own "always".
    final claude = slot.definition.rulesChannel == RulesChannel.claudeMeta;
    final announced = announcedToolCall(
      live.store.events,
      _object(params['toolCall'])?['toolCallId'],
    );
    final call = !live.hasAppServer
        ? null
        : claude
        ? claudeAppCall(params, announced: announced)
        : codexAppCall(params, announced: announced);
    final acting = call != null && appMcpActingTools.contains(call.tool) ? call : null;
    final once = _allowOption(context.params.options);
    final autoAllow = (acting == null ? call != null && !claude : live.appActionsAllowed)
        ? once
        : null;
    final decision = await _askUser(
      slot,
      live,
      requestId: requestId,
      what: 'permission request',
      request: SessionEventKind.permissionRequest,
      resolution: SessionEventKind.permissionResolution,
      // Looked up once the request can be cancelled: the turn may be stopped meanwhile.
      params: () async => acting == null
          ? withoutAppWords(params)
          : describedAppCall(params, acting, target: await _describe(live, acting)),
      withdrawn: context.cancellationToken.whenCancelled,
      // Journaled like the user's answer, so the card shows the call allowed.
      decided: autoAllow == null ? null : PermissionSelected(autoAllow),
      describe: (decision) => switch (decision) {
        PermissionSelected(:final optionId) => <String, Object?>{
          'outcome': 'selected',
          'optionId': optionId,
        },
        PermissionCancelled(:final reason) => <String, Object?>{
          'outcome': 'cancelled',
          'reason': reason,
        },
        QuestionAnswered() || QuestionSkipped() => const <String, Object?>{
          'outcome': 'cancelled',
          'reason': 'not an answer to a permission request',
        },
      },
    );
    if (once != null &&
        acting != null &&
        decision is PermissionSelected &&
        decision.optionId == allowInChatOption) {
      live.appActionsAllowed = true;
      // The agent does not know the app's own option.
      return _response(PermissionSelected(once));
    }
    return _response(decision);
  }

  /// What [call] is about in the user's words. The request is shown without them when they cannot
  /// be had.
  Future<String?> _describe(LiveSession live, AppToolCall call) async {
    try {
      return await _describeAppCall?.call(live.id, call.tool, call.arguments);
    } on Object catch (error, stackTrace) {
      l.w('Agent hub | cannot describe a call of ${call.tool}: $error', stackTrace);
      return null;
    }
  }

  /// A question of the agent, or of an MCP server through it. A form the app cannot show is
  /// declined at once, and the journal says so.
  Future<Map<String, Object?>> _onQuestion(
    AgentSlot slot,
    int generation,
    AcpClientRequestContext<Map<String, Object?>> context,
  ) async {
    final wireId = '${context.requestId.toJson()}';
    final requestId = '${slot.definition.id}#$generation#$wireId';
    slot.rawRequests.remove(wireId);
    final params = context.params;
    final live = slot.byAcpId[params['sessionId']];
    // A question outside a session has no chat to show it in.
    if (live == null || _isTerminal(live)) return const <String, Object?>{'action': 'cancel'};
    final form = QuestionForm.parse(params);
    final secret = form?.secretKeys ?? const <String>{};
    final decision = await _askUser(
      slot,
      live,
      requestId: requestId,
      what: 'question',
      request: SessionEventKind.questionRequest,
      resolution: SessionEventKind.questionResolution,
      params: () async => params,
      withdrawn: context.cancellationToken.whenCancelled,
      decided: form == null ? const QuestionSkipped() : null,
      describe: (decision) => switch (decision) {
        QuestionAnswered(:final content) => <String, Object?>{
          'outcome': 'answered',
          'content': <String, Object?>{
            for (final MapEntry(:key, :value) in content.entries)
              key: secret.contains(key) ? '•••' : value,
          },
        },
        QuestionSkipped() => <String, Object?>{'outcome': form == null ? 'unsupported' : 'skipped'},
        PermissionCancelled(:final reason) => <String, Object?>{
          'outcome': 'cancelled',
          'reason': reason,
        },
        PermissionSelected() => const <String, Object?>{
          'outcome': 'cancelled',
          'reason': 'not an answer to a question',
        },
      },
    );
    return switch (decision) {
      QuestionAnswered(:final content) => <String, Object?>{'action': 'accept', 'content': content},
      QuestionSkipped() => const <String, Object?>{'action': 'decline'},
      PermissionCancelled() || PermissionSelected() => const <String, Object?>{'action': 'cancel'},
    };
  }

  /// Journals a request to the user (event [request] with [params]), waits for the decision and
  /// journals it (event [resolution], [describe]d). [decided] is a decision the app takes itself:
  /// the user is not asked.
  Future<PermissionDecision> _askUser(
    AgentSlot slot,
    LiveSession live, {
    required String requestId,
    required String what,
    required String request,
    required String resolution,
    required Future<Map<String, Object?>> Function() params,
    required Future<void> withdrawn,
    required PermissionDecision? decided,
    required Map<String, Object?> Function(PermissionDecision decision) describe,
  }) async {
    final waiting = permissions.wait(requestId, sessionId: live.id);
    try {
      await live.store.addDurable(SessionEventOrigin.agent, request, <String, Object?>{
        'requestId': requestId,
        'params': await params(),
      });
    } on Object catch (error) {
      // Fail closed: the agent must not wait forever on a request the user
      // cannot see.
      permissions.resolve(requestId, const PermissionCancelled('could not be saved'));
      _notice(live, 'A $what could not be saved and was declined: $error');
      // Controlled error: stop the turn instead of letting it go on unseen.
      final acpId = live.acpSessionId;
      final connection = slot.connection;
      if (acpId != null && connection != null && connection.isAlive) {
        unawaited(
          connection.agent
              .cancelSession(CancelNotification(sessionId: SessionId(acpId)))
              .catchError((Object _) {}),
        );
      }
      await _failOnce(
        live,
        SessionProblem(SessionProblemKind.transient, 'A $what could not be saved: $error'),
      );
      return waiting;
    }
    if (decided != null) {
      permissions.resolve(requestId, decided, sessionId: live.id);
    } else if (live.status.value == SessionStatus.running) {
      _move(live, SessionStatus.awaitingPermission);
    }
    unawaited(
      withdrawn.then(
        (_) => permissions.resolve(requestId, const PermissionCancelled('withdrawn by the agent')),
      ),
    );
    final decision = await waiting;
    await live.store
        .addDurable(SessionEventOrigin.user, resolution, <String, Object?>{
          'requestId': requestId,
          ...describe(decision),
        })
        .then<void>(
          (_) {},
          onError: (Object error) =>
              _notice(live, 'The answer to a $what could not be saved: $error'),
        );
    if (live.status.value == SessionStatus.awaitingPermission &&
        permissions.pendingFor(live.id).isEmpty) {
      _move(live, SessionStatus.running);
    }
    return decision;
  }

  /// The id of the first option that allows the call once, if any. The app
  /// never picks an "always" option for the user (it can allow a whole
  /// server): without an allow-once option the request asks.
  static String? _allowOption(List<PermissionOption> options) => options
      .where((option) => option.kind == PermissionOptionKind.allowOnce)
      .firstOrNull
      ?.optionId
      .value;

  static RequestPermissionResponse _response(PermissionDecision decision) =>
      RequestPermissionResponse(
        outcome: switch (decision) {
          PermissionSelected(:final optionId) => RequestPermissionOutcomeSelected(
            SelectedPermissionOutcome(optionId: PermissionOptionId(optionId)),
          ),
          PermissionCancelled() ||
          QuestionAnswered() ||
          QuestionSkipped() => const RequestPermissionOutcomeCancelled(),
        },
      );

  // --- Process lifecycle ------------------------------------------------------------------

  /// Retires generation [generation] of [slot]: called when its process
  /// exits, or earlier by [AgentSlotRegistry.connect] when it finds the
  /// connection dead.
  /// Idempotent — a second call for the same generation finds nothing to do.
  Future<void> _onExit(AgentSlot slot, int generation, int? code) async {
    if (slot.generation != generation) return;
    final connection = slot.connection;
    final stderrTail = connection?.stderrTail ?? const <String>[];
    slot.connection = null;
    // The process exited, but the native agent and its MCP servers in the same
    // group may survive it (and hold the pipes open): stop the whole group.
    unawaited(connection?.close().catchError((Object _) {}));
    final sessions = List<LiveSession>.of(slot.byAcpId.values);
    slot
      ..byAcpId.clear()
      ..rawRequests.clear();
    for (final live in sessions) {
      permissions.cancelSession(live.id, 'agent stopped');
      await live.store.flush().catchError((Object _) {});
      // `starting` means the chat is already starting the next generation.
      if (_isTerminal(live) || live.status.value == SessionStatus.starting) continue;
      if (live.status.value == SessionStatus.idle || live.status.value == SessionStatus.forking) {
        _move(live, SessionStatus.cold);
      } else if (live.status.value.isBusy || live.status.value == SessionStatus.needsAuth) {
        await _failOnce(
          live,
          SessionProblem(
            SessionProblemKind.crash,
            code == null
                ? '${slot.definition.displayName} stopped'
                : '${slot.definition.displayName} stopped (exit code $code)',
            details: stderrTail,
          ),
        );
      }
    }
  }

  /// [sessions] were detached from a connection closed on purpose
  /// ([AgentSlotRegistry.closeConnection]): busy ones go to `error` with
  /// [reason], idle ones to `cold`; chats waiting for a login keep waiting.
  Future<void> _onDetached(List<LiveSession> sessions, String reason) async {
    for (final live in sessions) {
      permissions.cancelSession(live.id, reason);
    }
    for (final live in sessions) {
      final status = live.status.value;
      if (_isTerminal(live) || status == SessionStatus.needsAuth) continue;
      if (status == SessionStatus.idle || status == SessionStatus.forking) {
        _move(live, SessionStatus.cold);
      } else if (status.isBusy) {
        await _failOnce(live, SessionProblem(SessionProblemKind.crash, reason));
      }
    }
  }

  /// Stops every turn and agent: cancel → wait ≤ [turnGrace] for turns to end
  /// → stop the process groups. Always call it when the app exits.
  Future<void> dispose({Duration turnGrace = const Duration(seconds: 3)}) async {
    if (_disposing) return;
    // From here on no new chat, prompt, login or agent start is accepted.
    _disposing = true;
    // Files may be half way back, and their journal must learn of it.
    await <Future<void>>[for (final held in _filesHeld) held.done].wait
        .timeout(const Duration(seconds: 10), onTimeout: () => const <void>[]);
    final sessions = await liveSessions;
    for (final live in sessions) {
      if (live.status.value == SessionStatus.running ||
          live.status.value == SessionStatus.awaitingPermission) {
        await cancel(live.id).catchError((Object _) {});
      }
    }
    await Future.wait<void>(<Future<void>>[
      for (final live in sessions)
        if (live.turn case final Future<void> turn) turn,
    ]).timeout(turnGrace, onTimeout: () => <void>[]);
    permissions.cancelAll('app closed');
    await _registry.dispose();
    await auth.dispose();
    for (final live in sessions) {
      live
        ..cancelTimer?.cancel()
        ..status.value = SessionStatus.disposed;
      await live.store.close();
      live.dispose();
    }
    await _notices.close();
    await _statusChanges.close();
  }

  // --- Helpers ----------------------------------------------------------------------------

  /// Moves [live] to [next] as a turn would, without an agent.
  @visibleForTesting
  void debugMove(LiveSession live, SessionStatus next) => _move(live, next);

  void _move(LiveSession live, SessionStatus next) {
    final current = live.status.value;
    if (current == next) return;
    if (!current.canMoveTo(next)) {
      final error = StateError('Session ${live.id}: ${current.name} → ${next.name} is not allowed');
      assert(false, error.message);
      unawaited(
        live.store
            .addDurable(SessionEventOrigin.app, SessionEventKind.system, <String, Object?>{
              'type': 'invalid_transition',
              'from': current.name,
              'to': next.name,
            })
            .then<void>((_) {}, onError: (Object _) {}),
      );
      throw error;
    }
    // It follows from the turn that ended: the next one, a stop or an error makes it stale.
    if (next != SessionStatus.idle && next != SessionStatus.forking) live.suggestion.value = null;
    live.status.value = next;
    if (!_statusChanges.isClosed) {
      _statusChanges.add((sessionId: live.id, from: current, to: next));
    }
    if (!next.isBusy) _registry.scheduleRestartCheck(live.agentId);
  }

  /// Whether a chat of [agentId] is busy for a restart: a busy status or
  /// queued setup work.
  bool _isAgentBusy(String agentId) {
    for (final live in _opened.values) {
      if (live.agentId != agentId || _isTerminal(live)) continue;
      if (live.status.value.isBusy || _lanesInFlight.containsKey(live.id)) return true;
    }
    return false;
  }

  /// Puts a chat of a removed agent in `error` (synchronously) with the
  /// removed problem; nothing can be retried. Idempotent.
  Future<void> _markRemoved(LiveSession live) async {
    if (_isTerminal(live)) return;
    if (live.status.value == SessionStatus.error &&
        live.problem.value?.kind == SessionProblemKind.removed) {
      return;
    }
    permissions.cancelSession(live.id, 'agent removed');
    live
      ..cancelTimer?.cancel()
      ..cancelTimer = null
      ..canForceStop.value = false
      ..canRetryPrompt.value = false;
    await _fail(live, _removedProblem);
  }

  Future<void> _fail(LiveSession live, SessionProblem problem) async {
    live.problem.value = problem;
    if (!_isTerminal(live)) _move(live, SessionStatus.error);
    await live.store
        .addDurable(SessionEventOrigin.app, SessionEventKind.system, <String, Object?>{
          'type': 'error',
          'kind': problem.kind.name,
          'message': problem.message,
        })
        .then<void>((_) {}, onError: (Object error) => _notice(live, problem.message));
  }

  /// [_fail] unless the session already failed or is shut down (one error
  /// event per failure, even when the exit handler got there first).
  Future<void> _failOnce(LiveSession live, SessionProblem problem) async {
    if (_isTerminal(live) || live.status.value == SessionStatus.error) return;
    await _fail(live, problem);
  }

  Future<void> _touchSession(LiveSession live, {required String title}) =>
      _database.transaction(() async {
        final record = await (_database.select(
          _database.sessionsTable,
        )..where((s) => s.id.equals(live.id))).getSingle();
        await (_database.update(_database.sessionsTable)..where((s) => s.id.equals(live.id))).write(
          SessionsTableCompanion(
            updatedAt: Value<DateTime>(DateTime.now()),
            archivedAt: const Value<DateTime?>(null),
            title: record.title.isEmpty
                ? Value<String>(_chatTitle(title))
                : const Value<String>.absent(),
          ),
        );
      });

  static String _chatTitle(String text) => text.characters.take(60).toString();

  static String _agentTitle(String title) =>
      _chatTitle(title.trim().replaceAll(RegExp(r'\s+'), ' ')).trimRight();

  /// Names the chat as the agent does, unless its name is the user's: [SessionsTable.namedAt],
  /// or, in a chat from before that was stored, neither the start of the first message nor an earlier
  /// name of the agent.
  Future<void> _nameChat(LiveSession live, String title) async {
    final name = _agentTitle(title);
    if (name.isEmpty) return;
    final replaceable = <String>{'', ..._automaticTitles(live)};
    await _database.transaction(() async {
      final row = _database.select(_database.sessionsTable)..where((s) => s.id.equals(live.id));
      final record = await row.getSingleOrNull();
      if (record == null ||
          record.namedAt != null ||
          record.title == name ||
          !replaceable.contains(record.title)) {
        return;
      }
      await (_database.update(_database.sessionsTable)..where((s) => s.id.equals(live.id))).write(
        SessionsTableCompanion(title: Value<String>(name)),
      );
    });
  }

  /// Every name the chat got without the user, as its journal tells.
  Iterable<String> _automaticTitles(LiveSession live) sync* {
    var isFirst = true;
    for (final event in live.store.eventsView) {
      if (event.kind == SessionEventKind.prompt && isFirst) {
        isFirst = false;
        if (event.payload['prompt'] case [{'text': final String text}, ...]) yield _chatTitle(text);
      } else if (event.kind == 'session_info_update') {
        final update = _object(_object(event.payload['params'])?['update']);
        if (update?['title'] case final String title) yield _agentTitle(title);
      }
    }
  }

  void _notice(LiveSession live, String message) {
    l.w('AgentHub | session ${live.id}: $message');
    if (!_notices.isClosed) _notices.add(HubNotice(live.id, message));
  }

  bool _isTerminal(LiveSession live) => live.status.value == SessionStatus.disposed;

  void _checkNotDisposed() {
    if (_disposing) throw StateError('AgentHub is disposed');
  }

  static Map<String, Object?> _plain(Object? json) =>
      (jsonDecode(jsonEncode(json)) as Map<Object?, Object?>).cast<String, Object?>();

  static Map<String, Object?>? _object(Object? value) => switch (value) {
    final Map<Object?, Object?> map => map.cast<String, Object?>(),
    _ => null,
  };

  static List<Map<String, Object?>> _objects(Object? value) => switch (value) {
    final List<Object?> list => <Map<String, Object?>>[
      for (final item in list)
        if (item is Map<Object?, Object?>) item.cast<String, Object?>(),
    ],
    _ => const <Map<String, Object?>>[],
  };
}

/// A chat's open: its runtime state, or why it failed.
typedef _Opening = ({LiveSession? live, AsyncError? failure});

import 'dart:async';

import 'package:control/control.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/acp/agent_exceptions.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/chat_queue/queued_chats.dart';
import 'package:flutter_code_agent/chat/data/chat_repository.dart';
import 'package:flutter_code_agent/chat/models/queued_prompt.dart';
import 'package:flutter_code_agent/prompt_sending/data/prompt_sending_repository.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:l/l.dart';

part 'chat_queue_controller.freezed.dart';

/// The messages one chat sends after the agent's current turn.
@freezed
abstract class ChatQueueState with _$ChatQueueState {
  const factory ChatQueueState({
    /// The messages in the order they go.
    @Default(<QueuedPrompt>[]) List<QueuedPrompt> items,

    /// A turn ended with a failure or a stop: nothing goes until the user sends the next one.
    @Default(false) bool paused,

    /// A message is on its way and its turn has not ended: a refused one may still come back.
    @Default(false) bool sending,

    /// The [paused] queue goes on by itself then: a limit of the user's plan is over.
    DateTime? resumesAt,
  }) = _ChatQueueState;
}

/// Statuses of a turn (after its setup): only a turn going from one of these to `idle` ended
/// normally. The setup of a turn reaches `idle` too, just before the turn runs.
const Set<SessionStatus> _turn = <SessionStatus>{
  SessionStatus.running,
  SessionStatus.awaitingPermission,
  SessionStatus.cancelling,
};

/// The message queue of the chat [sessionId] (in memory).
///
/// It follows the chat's status ([follow]): when a turn ends `idle` the first message goes
/// ([IPromptSendingRepository.send]), the next one after that message's turn. A turn that ends
/// with `error`, `needsAuth` or another failure, or one the user stopped ([pauseAfterStop]),
/// pauses the queue until [sendNext], or until a limit of the plan ends ([continueAfter]). It only
/// ever sends into its own chat.
final class ChatQueueController extends StateController<ChatQueueState> {
  ChatQueueController({
    required this.sessionId,
    required this._repository,
    required this._chat,
    this._now = DateTime.now,
    this._lookEvery = const Duration(seconds: 15),
    super.initialState = const ChatQueueState(),
  });

  /// The agent gets this long after the end of a limit: its clock is not ours.
  static const Duration afterLimit = Duration(minutes: 1);

  /// `sessions.id` of the chat.
  final int sessionId;

  final IPromptSendingRepository _repository;
  final IChatRepository _chat;
  final DateTime Function() _now;

  /// How often the clock is looked at while a limit lasts. One timer for the whole time would
  /// stand still while the computer sleeps.
  final Duration _lookEvery;
  Timer? _clock;

  /// The message [continueAfter] put in front.
  QueuedPrompt? _continuation;

  StreamSubscription<SessionStatus>? _statuses;

  /// The chat's live status; `null` until it is followed.
  SessionStatus? _last;

  /// The next status is the first one of the subscription [follow] made.
  bool _firstStatus = false;

  /// The user pressed Stop during the current turn.
  bool _stopped = false;

  /// How the last turn ended; `true` before any was seen.
  bool _lastEndedNormally = true;

  /// Sends whose turn has not ended yet.
  int _inFlight = 0;

  /// Messages on their way into the running turn ([sendNow]). Nothing else goes meanwhile: one that
  /// comes back is before the later ones.
  int _steering = 0;

  /// The place of each message in the order they were queued.
  final Expando<int> _places = Expando<int>();
  int _nextPlace = 0;

  /// Follows the live status of the chat. Following it again (the chat's runtime state was
  /// replaced) stops following the old one; a status that moved in between counts as a change.
  void follow() {
    if (isDisposed) return;
    _statuses?.cancel().ignore();
    _firstStatus = true;
    _statuses = _chat
        .watchStatus(sessionId)
        .listen(
          _onStatus,
          // The chat screen shows a chat that cannot be opened.
          onError: (Object error, StackTrace stackTrace) =>
              l.w('Chat queue | chat $sessionId cannot be followed: $error', stackTrace),
        );
  }

  /// Adds [prompt] at the end. When the turn it waited for is already over, it goes now (or the
  /// queue pauses, when that turn failed).
  void add(QueuedPrompt prompt) {
    if (isDisposed) return;
    _places[prompt] = _nextPlace++;
    setState(state.copyWith(items: <QueuedPrompt>[...state.items, prompt]));
    _goIfTurnIsOver();
  }

  /// Puts [prompt] in front and sends it a minute after [limitEnd], when the agent works again; the
  /// rest of the queue follows it. Only one try: a turn that fails pauses the queue as always.
  void continueAfter(DateTime limitEnd, QueuedPrompt prompt) {
    if (isDisposed) return;
    final others = _withoutContinuation();
    _continuation = prompt;
    // Before every other message, also one that comes back ([sendNow]).
    _places[prompt] = -1;
    setState(
      state.copyWith(
        items: <QueuedPrompt>[prompt, ...others],
        paused: true,
        resumesAt: limitEnd.add(afterLimit),
      ),
    );
  }

  List<QueuedPrompt> _withoutContinuation() => <QueuedPrompt>[
    for (final item in state.items)
      if (!identical(item, _continuation)) item,
  ];

  void _look() {
    final time = state.resumesAt;
    if (time == null || _now().isBefore(time)) return;
    switch (_last) {
      case SessionStatus.idle || SessionStatus.cold || SessionStatus.error:
        sendNext();
      // The turn that runs may do the work: its end decides ([_onStatus]).
      case final status? when status.isBusy:
        break;
      // Nobody can take it (the user has to sign in, the agent did not start): it stays for them.
      case _:
        setState(state.copyWith(resumesAt: null));
    }
  }

  @override
  void setState(ChatQueueState state) {
    // Whatever ends the pause or empties the queue ends the wait too.
    final waits = state.paused && state.items.isNotEmpty;
    super.setState(waits ? state : state.copyWith(resumesAt: null));
    if (state.resumesAt != null && waits) {
      _clock ??= Timer.periodic(_lookEvery, (_) => _look());
    } else {
      _clock?.cancel();
      _clock = null;
    }
  }

  /// Sends the first message when no turn is left to wait for, or pauses when the last one failed.
  void _goIfTurnIsOver() {
    final status = _last;
    if (status == null || status.isBusy || state.paused || state.items.isEmpty) return;
    if (status == SessionStatus.idle && _lastEndedNormally) {
      _sendFirst();
    } else {
      setState(state.copyWith(paused: true));
    }
  }

  /// Puts the message at [index] into the running turn ([IPromptSendingRepository.steer]). One
  /// that no turn took goes back to its place and is sent as usual; one the agent refused goes
  /// back too, and the queue waits for the user.
  void sendNow(int index) {
    if (isDisposed || index < 0 || index >= state.items.length) return;
    final prompt = state.items[index];
    final resumesAt = state.resumesAt;
    _inFlight++;
    _steering++;
    setState(state.copyWith(items: <QueuedPrompt>[...state.items]..removeAt(index), sending: true));
    void putBack({required bool paused}) {
      final place = _places[prompt] ?? 0;
      final later = state.items.indexWhere((item) => (_places[item] ?? 0) > place);
      setState(
        state.copyWith(
          items: <QueuedPrompt>[...state.items]
            ..insert(later < 0 ? state.items.length : later, prompt),
          paused: paused,
          // While it was away the queue may have been empty, which ended the wait.
          resumesAt: state.resumesAt ?? ((_last?.isBusy ?? false) ? resumesAt : null),
        ),
      );
    }

    handle(
      () async {
        final taken = await _repository.steer(
          sessionId,
          prompt.text,
          attachments: prompt.attachments,
        );
        if (!taken) putBack(paused: state.paused);
      },
      done: () async {
        if (--_inFlight == 0) setState(state.copyWith(sending: false));
        if (--_steering == 0) _goIfTurnIsOver();
      },
      error: (error, stackTrace) async => putBack(paused: true),
    );
  }

  /// Removes the message at [index] and returns it (to put it back into the composer); `null`
  /// when there is none.
  QueuedPrompt? edit(int index) {
    if (isDisposed || index < 0 || index >= state.items.length) return null;
    final prompt = state.items[index];
    remove(index);
    return prompt;
  }

  /// Removes the message at [index].
  void remove(int index) {
    if (isDisposed || index < 0 || index >= state.items.length) return;
    final items = <QueuedPrompt>[...state.items];
    final isContinuation = identical(items.removeAt(index), _continuation);
    setState(
      state.copyWith(
        items: items,
        paused: state.paused && items.isNotEmpty,
        resumesAt: isContinuation ? null : state.resumesAt,
      ),
    );
  }

  /// Forgets every message (the chat was deleted).
  void clear() {
    if (isDisposed) return;
    setState(state.copyWith(items: const <QueuedPrompt>[], paused: false));
  }

  /// The user stopped the running turn: its end pauses the queue. Called before the status
  /// moves.
  void pauseAfterStop() {
    if (_last?.isBusy ?? false) _stopped = true;
  }

  /// Resumes the queue: the first message goes now when the chat can take it, else after the
  /// running turn.
  void sendNext() {
    if (isDisposed) return;
    if (state.items.isEmpty) {
      if (state.paused) setState(state.copyWith(paused: false));
      return;
    }
    setState(state.copyWith(paused: false));
    switch (_last) {
      case SessionStatus.idle || SessionStatus.cold || SessionStatus.error:
        _sendFirst();
      case _:
    }
  }

  void _onStatus(SessionStatus current) {
    if (isDisposed) return;
    final previous = _last;
    _last = current;
    // The first status of the first follow is how the chat is now, not a change. After a
    // re-follow it is a change from the last status seen: a turn may have ended in between.
    if (_firstStatus) {
      _firstStatus = false;
      if (previous == null) return;
    }
    if (current == SessionStatus.cancelling) _stopped = true;
    if (previous == null || !previous.isBusy || current.isBusy) return;
    // A setup that reached `idle` is not a turn: the turn it prepared usually runs next, within
    // the same event. A setup with no turn after it (a retry, a new agent session, the setup
    // after a sign-in) leaves the chat idle: then the first message goes. A chat that was copied
    // before it was used in this run is `cold` again.
    if ((current == SessionStatus.idle || current == SessionStatus.cold) &&
        !_turn.contains(previous)) {
      if (state.items.isNotEmpty && !state.paused) Timer.run(_sendIfStillIdle);
      return;
    }
    final stopped = _stopped;
    _stopped = false;
    _lastEndedNormally = current == SessionStatus.idle && !stopped;
    if (state.resumesAt case final time?) {
      if (_lastEndedNormally) {
        // The user went on themselves: there is nothing left to continue.
        final items = _withoutContinuation();
        setState(
          state.copyWith(items: items, paused: state.paused && items.isNotEmpty, resumesAt: null),
        );
      } else if (!_now().isBefore(time)) {
        // The try after the limit was that turn.
        setState(state.copyWith(resumesAt: null));
      }
    }
    if (state.items.isEmpty) return;
    if (!_lastEndedNormally) {
      setState(state.copyWith(paused: true));
    } else if (!state.paused && _steering == 0) {
      _sendFirst();
    }
  }

  void _sendIfStillIdle() {
    if (isDisposed || state.paused || _steering > 0) return;
    if (_last != SessionStatus.idle && _last != SessionStatus.cold) return;
    _sendFirst();
  }

  /// Sends the first message into this chat.
  void _sendFirst() {
    if (state.items.isEmpty) return;
    final prompt = state.items.first;
    _inFlight++;
    setState(state.copyWith(items: state.items.sublist(1), sending: true));
    handle(
      () => _repository.send(sessionId, prompt.text, attachments: prompt.attachments),
      done: () async {
        if (--_inFlight == 0) setState(state.copyWith(sending: false));
      },
      error: (error, stackTrace) async {
        // The chat did not take it (it was busy again, its agent stopped or was removed, or its
        // mode waits for the user's consent): nothing was sent, so it goes back. Any other failure is the chat's
        // own (its status pauses the rest).
        if (error is StateError ||
            error is AgentStoppedException ||
            error is AgentRemovedException ||
            error is BypassNotAllowedException) {
          setState(state.copyWith(items: <QueuedPrompt>[prompt, ...state.items], paused: true));
        } else if (state.items.isNotEmpty) {
          setState(state.copyWith(paused: true));
        }
      },
    );
  }

  @override
  void dispose() {
    _clock?.cancel();
    _statuses?.cancel().ignore();
    _statuses = null;
    super.dispose();
  }
}

/// {@template chat_queue_registry}
/// The message queues of all chats, app-wide.
///
/// A chat on screen holds its queue ([acquire], [release]). A queue that still has messages
/// outlives its chat's widget, so the user can switch to another chat and the messages still go
/// into theirs when its turn ends; it is disposed once it is empty and no chat shows it.
/// {@endtemplate}
final class ChatQueueRegistry implements IQueuedChats {
  /// {@macro chat_queue_registry}
  ChatQueueRegistry({
    required this._create,
    this._onDiscard,
    this._now = DateTime.now,
    this._lookEvery = const Duration(minutes: 1),
  });

  final DateTime Function() _now;

  /// How often a wait of days is looked at: its last hours count.
  final Duration _lookEvery;

  /// The limit of a week is not a reason to keep the computer awake for days.
  static const Duration _longWait = Duration(hours: 6);

  /// Makes the queue of a chat.
  final ChatQueueController Function(int sessionId) _create;

  /// Told of every chat that was deleted, with or without a queue.
  final void Function(int sessionId)? _onDiscard;
  final Map<int, ChatQueueController> _queues = <int, ChatQueueController>{};
  final Map<int, int> _holders = <int, int>{};

  /// The queue of chat [sessionId], created on first use; [release] it when the chat is gone.
  ChatQueueController acquire(int sessionId) {
    _holders.update(sessionId, (count) => count + 1, ifAbsent: () => 1);
    return _queues[sessionId] ??= _create(sessionId)
      ..addListener(() {
        _updateWaiting();
        scheduleMicrotask(() => _disposeIfUnused(sessionId));
      });
  }

  final ValueNotifier<bool> _isWaiting = ValueNotifier<bool>(false);

  /// Runs while a wait of days lasts.
  Timer? _clock;

  @override
  ValueListenable<bool> get isWaiting => _isWaiting;

  void _updateWaiting() {
    final latest = _now().add(_longWait);
    final ends = _queues.values.map((queue) => queue.state.resumesAt).nonNulls;
    _isWaiting.value = ends.any((time) => time.isBefore(latest));
    if (ends.any((time) => !time.isBefore(latest))) {
      _clock ??= Timer.periodic(_lookEvery, (_) => _updateWaiting());
    } else {
      _clock?.cancel();
      _clock = null;
    }
  }

  /// The chat [sessionId] no longer shows its queue.
  void release(int sessionId) {
    final count = (_holders[sessionId] ?? 0) - 1;
    if (count > 0) {
      _holders[sessionId] = count;
      return;
    }
    _holders.remove(sessionId);
    _disposeIfUnused(sessionId);
  }

  void _disposeIfUnused(int sessionId) {
    final queue = _queues[sessionId];
    if (queue == null ||
        queue.isDisposed ||
        _holders.containsKey(sessionId) ||
        queue.state.items.isNotEmpty ||
        // A send in flight may still be refused and put back.
        queue.state.sending) {
      return;
    }
    _queues.remove(sessionId);
    queue.dispose();
  }

  @override
  Set<int> get sessionIds => <int>{
    for (final MapEntry(:key, :value) in _queues.entries)
      if (value.state.items.isNotEmpty) key,
  };

  @override
  void discard(int sessionId) {
    _onDiscard?.call(sessionId);
    final queue = _queues[sessionId];
    if (queue == null) return;
    queue.clear();
    _disposeIfUnused(sessionId);
  }

  @override
  void dispose() {
    for (final queue in _queues.values) {
      if (!queue.isDisposed) queue.dispose();
    }
    _queues.clear();
    _holders.clear();
    _clock?.cancel();
    _clock = null;
    _isWaiting.value = false;
  }
}

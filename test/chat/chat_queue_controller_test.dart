import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/acp/agent_exceptions.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/chat/controller/chat_queue_controller.dart';
import 'package:flutter_code_agent/chat/models/queued_prompt.dart';
import 'package:flutter_code_agent/prompt_sending/data/prompt_sending_repository.dart';
import 'package:flutter_code_agent/prompt_sending/models/prompt_attachment.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/status_chat_repository.dart';

/// One prompt the queue handed to the agent.
typedef _Sent = ({int sessionId, String text, List<PromptAttachment> attachments});

/// Records the prompts; each send completes when the test says (the turn ends), or throws
/// [failWith] once.
final class _RecordingSending implements IPromptSendingRepository {
  final List<_Sent> sent = <_Sent>[];
  Object? failWith;

  /// While set, a send waits for it (the turn runs).
  Completer<void>? hold;

  @override
  Future<void> send(
    int sessionId,
    String text, {
    List<PromptAttachment> attachments = const <PromptAttachment>[],
  }) async {
    sent.add((sessionId: sessionId, text: text, attachments: attachments));
    if (hold case final hold?) await hold.future;
    if (failWith case final error?) {
      failWith = null;
      // A StateError, or an Exception such as BypassNotAllowedException.
      Error.throwWithStackTrace(error, StackTrace.current);
    }
  }

  /// The messages put into the running turn.
  final List<_Sent> steered = <_Sent>[];

  /// Whether the agent takes them.
  bool takes = true;

  /// While set, the agent has not answered yet.
  Completer<void>? holdSteer;

  /// The agent refuses a message.
  Object? failSteer;

  @override
  Future<bool> steer(
    int sessionId,
    String text, {
    List<PromptAttachment> attachments = const <PromptAttachment>[],
  }) async {
    steered.add((sessionId: sessionId, text: text, attachments: attachments));
    if (holdSteer case final hold?) await hold.future;
    if (failSteer case final error?) Error.throwWithStackTrace(error, StackTrace.current);
    return takes;
  }

  @override
  Future<void> repeat(int sessionId) async {}

  @override
  Future<void> stop(int sessionId) async {}

  @override
  Future<void> forceStop(String agentId) async {}
}

const _link = PromptFileLink('/p/lib/main.dart');

QueuedPrompt _prompt(String text, {List<PromptAttachment> resources = const []}) =>
    QueuedPrompt(text: text, resources: resources);

void main() {
  late _RecordingSending sending;
  late ValueNotifier<SessionStatus> status;
  late ChatQueueController queue;

  setUp(() {
    sending = _RecordingSending();
    status = ValueNotifier<SessionStatus>(SessionStatus.running);
    queue = ChatQueueController(
      sessionId: 1,
      repository: sending,
      chat: StatusChatRepository((_) => status),
    )..follow();
  });

  tearDown(() {
    queue.dispose();
    status.dispose();
  });

  /// Lets the queue's sends run.
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  /// One turn of the agent: it starts (the queue's prompt is taken) and ends with [end].
  Future<void> turn({SessionStatus end = SessionStatus.idle}) async {
    status
      ..value = SessionStatus.running
      ..value = end;
    await settle();
  }

  test('a turn ending idle sends the first queued, then the next after its turn', () async {
    queue
      ..add(_prompt('first', resources: const <PromptAttachment>[_link]))
      ..add(_prompt('second'));

    status.value = SessionStatus.idle;
    await settle();

    expect(sending.sent.map((s) => s.text), <String>['first']);
    expect(sending.sent.single.attachments, const <PromptAttachment>[_link]);
    expect(queue.state.items.map((p) => p.text), <String>['second']);

    await turn();

    expect(sending.sent.map((s) => s.text), <String>['first', 'second']);
    expect(queue.state.items, isEmpty);
    expect(queue.state.paused, isFalse);
  });

  test('an awaited permission is part of the turn: its end sends the next', () async {
    queue.add(_prompt('next'));

    status.value = SessionStatus.awaitingPermission;
    await settle();
    expect(sending.sent, isEmpty);

    status.value = SessionStatus.idle;
    await settle();
    expect(sending.sent.map((s) => s.text), <String>['next']);
  });

  group('send now', () {
    setUp(() {
      queue
        ..add(_prompt('first'))
        ..add(_prompt('second', resources: const <PromptAttachment>[_link]))
        ..add(_prompt('third'));
    });

    Iterable<String> texts() => queue.state.items.map((p) => p.text);

    test('puts that message into the running turn; the others still wait', () async {
      queue.sendNow(1);
      await settle();

      expect(sending.steered.single.sessionId, 1);
      expect(sending.steered.single.text, 'second');
      expect(sending.steered.single.attachments, const <PromptAttachment>[_link]);
      expect(sending.sent, isEmpty);
      expect(texts(), <String>['first', 'third']);
      expect(queue.state.sending, isFalse);
    });

    test('a message the agent did not take goes back to its place and waits', () async {
      sending.takes = false;
      queue.sendNow(1);
      await settle();

      expect(texts(), <String>['first', 'second', 'third']);
      expect(queue.state.paused, isFalse);
    });

    test('it goes as usual when the turn ended meanwhile', () async {
      queue
        ..remove(2)
        ..remove(0);
      sending
        ..takes = false
        ..holdSteer = Completer<void>();
      queue.sendNow(0);
      expect(queue.state.sending, isTrue);

      status.value = SessionStatus.idle;
      await settle();
      expect(sending.sent, isEmpty);

      sending.holdSteer!.complete();
      await settle();
      expect(sending.sent.map((s) => s.text), <String>['second']);
      expect(queue.state.items, isEmpty);
    });

    test('it waits for the user when that turn was stopped', () async {
      queue
        ..remove(2)
        ..remove(0);
      sending
        ..takes = false
        ..holdSteer = Completer<void>();
      queue.sendNow(0);
      status
        ..value = SessionStatus.cancelling
        ..value = SessionStatus.idle;
      sending.holdSteer!.complete();
      await settle();

      expect(sending.sent, isEmpty);
      expect(texts(), <String>['second']);
      expect(queue.state.paused, isTrue);
    });

    test('a refused message goes back and the queue waits for the user', () async {
      sending.failSteer = Exception('no images');
      queue.sendNow(1);
      await settle();

      expect(texts(), <String>['first', 'second', 'third']);
      expect(queue.state.paused, isTrue);
      expect(queue.state.sending, isFalse);
    });

    test('nothing overtakes it when the turn ends before the agent answers', () async {
      queue.remove(2);
      sending
        ..takes = false
        ..holdSteer = Completer<void>();
      queue.sendNow(0);
      status.value = SessionStatus.idle;
      await settle();
      expect(sending.sent, isEmpty);

      sending.holdSteer!.complete();
      await settle();
      expect(sending.sent.map((s) => s.text), <String>['first']);
      expect(texts(), <String>['second']);
    });

    test('the others go when it was taken and the turn has ended meanwhile', () async {
      sending.holdSteer = Completer<void>();
      queue.sendNow(0);
      status.value = SessionStatus.idle;
      await settle();
      expect(sending.sent, isEmpty);

      sending.holdSteer!.complete();
      await settle();
      expect(sending.sent.map((s) => s.text), <String>['second']);
      expect(texts(), <String>['third']);
    });

    test('two that were not taken keep their order, also before a later one', () async {
      sending
        ..takes = false
        ..holdSteer = Completer<void>();
      queue
        ..sendNow(0)
        ..sendNow(0)
        ..remove(0)
        ..add(_prompt('fourth'));
      sending.holdSteer!.complete();
      await settle();
      expect(texts(), <String>['first', 'second', 'fourth']);
      expect(queue.state.paused, isFalse);
    });

    test('an index that is gone does nothing', () async {
      queue.sendNow(3);
      await settle();
      expect(sending.steered, isEmpty);
    });
  });

  group('the setup of a turn reaching idle', () {
    test('is not the end of the turn when the turn runs next: sent once, after it', () async {
      status.value = SessionStatus.starting;
      queue.add(_prompt('later'));

      // The setup of the prompt the user sent, and its turn right after it.
      status
        ..value = SessionStatus.creating
        ..value = SessionStatus.idle
        ..value = SessionStatus.running;
      await settle();
      await settle();

      expect(sending.sent, isEmpty);
      expect(queue.state.items, hasLength(1));

      status.value = SessionStatus.idle;
      await settle();
      await settle();
      expect(sending.sent.map((s) => s.text), <String>['later']);
    });

    test('without a turn after it (a retry, a new agent session) sends the first', () async {
      status.value = SessionStatus.starting;
      queue.add(_prompt('later'));

      status
        ..value = SessionStatus.loading
        ..value = SessionStatus.idle;
      expect(sending.sent, isEmpty);
      await settle();
      await settle();

      expect(sending.sent.map((s) => s.text), <String>['later']);
      expect(queue.state.items, isEmpty);
    });

    test('without a turn after it, a refused send goes back paused', () async {
      status.value = SessionStatus.starting;
      queue.add(_prompt('later'));
      sending.failWith = StateError('Cannot send a prompt while the session is running');

      status
        ..value = SessionStatus.loading
        ..value = SessionStatus.idle;
      await settle();
      await settle();

      expect(queue.state.items.map((p) => p.text), <String>['later']);
      expect(queue.state.paused, isTrue);
    });
    test('a send whose agent stopped goes back paused', () async {
      status.value = SessionStatus.starting;
      queue.add(_prompt('later'));
      sending.failWith = const AgentStoppedException();

      status
        ..value = SessionStatus.loading
        ..value = SessionStatus.idle;
      await settle();
      await settle();

      expect(queue.state.items.map((p) => p.text), <String>['later']);
      expect(queue.state.paused, isTrue);
    });
  });

  group('error and needsAuth pause', () {
    for (final failure in <SessionStatus>[SessionStatus.error, SessionStatus.needsAuth]) {
      test(failure.name, () async {
        queue.add(_prompt('next'));

        status.value = failure;
        await settle();

        expect(sending.sent, isEmpty);
        expect(queue.state.paused, isTrue);
        expect(queue.state.items, hasLength(1));

        // It does not continue by itself after the failure, not even after a good turn.
        await turn();
        expect(sending.sent, isEmpty);
        expect(queue.state.paused, isTrue);
      });
    }

    test('a failed setup of the turn pauses too', () async {
      status.value = SessionStatus.starting;
      queue.add(_prompt('next'));

      status.value = SessionStatus.needsAuth;
      await settle();

      expect(queue.state.paused, isTrue);
    });
  });

  test('a user stop pauses', () async {
    queue
      ..add(_prompt('next'))
      ..pauseAfterStop();

    status
      ..value = SessionStatus.cancelling
      ..value = SessionStatus.idle;
    await settle();

    expect(sending.sent, isEmpty);
    expect(queue.state.paused, isTrue);
  });

  test('a stop that ends the turn before it is cancelling still pauses', () async {
    queue
      ..add(_prompt('next'))
      ..pauseAfterStop();

    status.value = SessionStatus.idle;
    await settle();

    expect(sending.sent, isEmpty);
    expect(queue.state.paused, isTrue);
  });

  test('a stop pressed in an earlier turn does not pause the next one', () async {
    queue.pauseAfterStop();
    status
      ..value = SessionStatus.cancelling
      ..value = SessionStatus.idle;
    await settle();

    status.value = SessionStatus.running;
    queue.add(_prompt('next'));
    status.value = SessionStatus.idle;
    await settle();

    expect(sending.sent.map((s) => s.text), <String>['next']);
    expect(queue.state.paused, isFalse);
  });

  test('send next resumes', () async {
    queue
      ..add(_prompt('first'))
      ..add(_prompt('second'));
    status.value = SessionStatus.error;
    await settle();
    expect(queue.state.paused, isTrue);

    queue.sendNext();
    await settle();

    expect(sending.sent.map((s) => s.text), <String>['first']);
    expect(queue.state.paused, isFalse);
    expect(queue.state.items.map((p) => p.text), <String>['second']);

    // Resumed: the next good turn end sends the rest.
    status.value = SessionStatus.starting;
    await turn();
    expect(sending.sent.map((s) => s.text), <String>['first', 'second']);
  });

  test('send next while the agent works only resumes', () async {
    queue
      ..add(_prompt('first'))
      ..pauseAfterStop();
    status
      ..value = SessionStatus.cancelling
      ..value = SessionStatus.idle;
    await settle();
    status.value = SessionStatus.running;

    queue.sendNext();
    await settle();

    expect(sending.sent, isEmpty);
    expect(queue.state.paused, isFalse);

    status.value = SessionStatus.idle;
    await settle();
    expect(sending.sent.map((s) => s.text), <String>['first']);
  });

  test('edit returns the item and removes it', () async {
    queue
      ..add(_prompt('first'))
      ..add(_prompt('second', resources: const <PromptAttachment>[_link]));

    final edited = queue.edit(1);

    expect(edited, _prompt('second', resources: const <PromptAttachment>[_link]));
    expect(queue.state.items.map((p) => p.text), <String>['first']);
    expect(queue.edit(5), isNull);
  });

  test('remove', () async {
    queue
      ..add(_prompt('first'))
      ..add(_prompt('second'))
      ..remove(0);

    expect(queue.state.items.map((p) => p.text), <String>['second']);

    status.value = SessionStatus.idle;
    await settle();
    expect(sending.sent.map((s) => s.text), <String>['second']);
  });

  test('an emptied queue is no longer paused', () async {
    queue.add(_prompt('first'));
    status.value = SessionStatus.error;
    await settle();

    queue.remove(0);

    expect(queue.state.paused, isFalse);
  });

  test('a message queued after the turn already ended is sent at once', () async {
    status.value = SessionStatus.idle;
    await settle();

    queue.add(_prompt('late'));
    await settle();

    expect(sending.sent.map((s) => s.text), <String>['late']);
  });

  test('a message queued after the turn failed waits paused', () async {
    status.value = SessionStatus.error;
    await settle();

    queue.add(_prompt('late'));
    await settle();

    expect(sending.sent, isEmpty);
    expect(queue.state.paused, isTrue);
  });

  test('a prompt the agent refused to take goes back to the front, paused', () async {
    queue
      ..add(_prompt('first'))
      ..add(_prompt('second'));
    sending.failWith = StateError('Cannot send a prompt while the session is running');

    status.value = SessionStatus.idle;
    await settle();

    expect(queue.state.items.map((p) => p.text), <String>['first', 'second']);
    expect(queue.state.paused, isTrue);
  });

  test('a prompt for an agent that was removed goes back to the front, paused', () async {
    sending.failWith = const AgentRemovedException();
    queue.add(_prompt('first'));
    status.value = SessionStatus.idle;
    await settle();
    expect(queue.state.items.map((p) => p.text), <String>['first']);
    expect(queue.state.paused, isTrue);
  });

  test('a prompt whose agent did not start goes back to the front, paused', () async {
    queue
      ..add(_prompt('first'))
      ..add(_prompt('second'));
    sending.failWith = TimeoutException('npx');
    status.value = SessionStatus.idle;
    await settle();
    expect(queue.state.items.map((p) => p.text), <String>['first', 'second']);
    expect(queue.state.paused, isTrue);
  });

  test('a prompt held back by the bypass gate goes back to the front, paused', () async {
    queue
      ..add(_prompt('first'))
      ..add(_prompt('second'));
    sending.failWith = const BypassNotAllowedException();

    status.value = SessionStatus.idle;
    await settle();

    expect(queue.state.items.map((p) => p.text), <String>['first', 'second']);
    expect(queue.state.paused, isTrue);
  });

  test('a turn that ends right at a re-follow still sends the queued message', () async {
    // The chat's status the repository gives; the test swaps it between two follows, so the
    // status moves while no subscription listens (a re-follow of the same chat races the end of
    // its turn, or its runtime state was replaced).
    var current = ValueNotifier<SessionStatus>(SessionStatus.running);
    final first = current;
    final refollowed = ChatQueueController(
      sessionId: 3,
      repository: sending,
      chat: StatusChatRepository((_) => current),
    )..follow();
    addTearDown(() {
      refollowed.dispose();
      first.dispose();
      current.dispose();
    });
    refollowed.add(_prompt('queued'));
    await settle();
    expect(sending.sent, isEmpty);

    // The turn ended exactly as the chat is followed again: its first status is already idle.
    current = ValueNotifier<SessionStatus>(SessionStatus.idle);
    refollowed.follow();
    await settle();

    expect(sending.sent.map((s) => s.text), <String>['queued']);
    expect(refollowed.state.items, isEmpty);
  });

  test('the first status of the first follow is not a change', () async {
    final idle = ValueNotifier<SessionStatus>(SessionStatus.idle);
    final fresh = ChatQueueController(
      sessionId: 4,
      repository: sending,
      chat: StatusChatRepository((_) => idle),
    )..follow();
    addTearDown(() {
      fresh.dispose();
      idle.dispose();
    });
    await settle();

    expect(sending.sent, isEmpty);
    expect(fresh.state.paused, isFalse);
  });

  test('a queue of chat A is never sent into chat B', () async {
    final statusB = ValueNotifier<SessionStatus>(SessionStatus.idle);
    final queueB = ChatQueueController(
      sessionId: 2,
      repository: sending,
      chat: StatusChatRepository((_) => statusB),
    )..follow();
    addTearDown(() {
      queueB.dispose();
      statusB.dispose();
    });
    queue.add(_prompt('for A'));

    // The user works in chat B meanwhile.
    statusB
      ..value = SessionStatus.running
      ..value = SessionStatus.idle;
    await settle();
    expect(sending.sent, isEmpty);

    status.value = SessionStatus.idle;
    await settle();

    expect(sending.sent, hasLength(1));
    expect(sending.sent.single.sessionId, 1);
    expect(sending.sent.single.text, 'for A');
  });

  group('a limit of the plan', () {
    final end = DateTime(2026, 12, 31, 5);
    late DateTime now;
    late ChatQueueController waiting;

    // The clock of the test, looked at often.
    setUp(() {
      now = DateTime(2026, 12, 31, 3);
      status.value = SessionStatus.error;
      waiting = ChatQueueController(
        sessionId: 1,
        repository: sending,
        chat: StatusChatRepository((_) => status),
        now: () => now,
        lookEvery: const Duration(milliseconds: 5),
      )..follow();
      addTearDown(waiting.dispose);
    });

    Future<void> goOnTo(DateTime time) async {
      now = time;
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }

    test('goes on by itself a minute after it ends, once', () async {
      waiting.continueAfter(end, _prompt('go on'));
      expect(waiting.state.items.map((p) => p.text), <String>['go on']);
      expect(waiting.state.paused, isTrue);
      expect(waiting.state.resumesAt, DateTime(2026, 12, 31, 5, 1));

      await goOnTo(DateTime(2026, 12, 31, 5));
      expect(sending.sent, isEmpty);
      await goOnTo(DateTime(2026, 12, 31, 5, 1));
      expect(sending.sent.map((s) => s.text), <String>['go on']);
      expect(waiting.state.resumesAt, isNull);

      // The limit is still there: the user decides again.
      status
        ..value = SessionStatus.running
        ..value = SessionStatus.error;
      await goOnTo(DateTime(2027));
      expect(sending.sent, hasLength(1));
    });

    test('goes before what was queued, which follows it', () async {
      waiting
        ..add(_prompt('later'))
        ..continueAfter(end, _prompt('go on'));
      expect(waiting.state.items.map((p) => p.text), <String>['go on', 'later']);
      await goOnTo(DateTime(2026, 12, 31, 5, 2));
      status
        ..value = SessionStatus.running
        ..value = SessionStatus.idle;
      await settle();
      expect(sending.sent.map((s) => s.text), <String>['go on', 'later']);
    });

    test('asked twice, it waits for the new time with one message', () {
      waiting
        ..continueAfter(end, _prompt('go on'))
        ..continueAfter(end.add(const Duration(hours: 1)), _prompt('go on'));
      expect(waiting.state.items, hasLength(1));
      expect(waiting.state.resumesAt, DateTime(2026, 12, 31, 6, 1));
    });

    test('the user can send it now or drop it', () async {
      waiting
        ..continueAfter(end, _prompt('go on'))
        ..sendNext();
      await settle();
      expect(sending.sent, hasLength(1));
      expect(waiting.state.resumesAt, isNull);

      status.value = SessionStatus.error;
      waiting
        ..continueAfter(end, _prompt('go on'))
        ..remove(0);
      expect(waiting.state, const ChatQueueState());
      waiting
        ..continueAfter(end, _prompt('go on'))
        ..clear();
      expect(waiting.state, const ChatQueueState());
      await goOnTo(DateTime(2027));
      expect(sending.sent, hasLength(1));
    });

    test('a turn of the user that ended well leaves nothing to continue', () async {
      waiting
        ..add(_prompt('later'))
        ..continueAfter(end, _prompt('go on'));
      status
        ..value = SessionStatus.running
        ..value = SessionStatus.idle;
      expect(waiting.state.items.map((p) => p.text), <String>['later']);
      expect(waiting.state.resumesAt, isNull);
      expect(waiting.state.paused, isTrue);
      await goOnTo(DateTime(2027));
      expect(sending.sent, isEmpty);
    });

    test('not after a turn that runs at that time and ends well', () async {
      waiting
        ..add(_prompt('later'))
        ..continueAfter(end, _prompt('go on'));
      status.value = SessionStatus.running;
      await goOnTo(DateTime(2026, 12, 31, 5, 2));
      expect(sending.sent, isEmpty);
      status.value = SessionStatus.idle;
      await goOnTo(DateTime(2026, 12, 31, 5, 3));
      expect(sending.sent, isEmpty);
      expect(waiting.state.items.map((p) => p.text), <String>['later']);
    });

    test('a turn that fails after that time leaves it to the user', () async {
      waiting.continueAfter(end, _prompt('go on'));
      status.value = SessionStatus.running;
      await goOnTo(DateTime(2026, 12, 31, 5, 2));
      status.value = SessionStatus.error;
      await goOnTo(DateTime(2026, 12, 31, 5, 3));
      expect(sending.sent, isEmpty);
      expect((waiting.state.paused, waiting.state.resumesAt), (true, null));
      expect(waiting.state.items, hasLength(1));
    });

    test('the queue works again after a turn of the user ended the wait', () async {
      waiting.continueAfter(end, _prompt('go on'));
      status
        ..value = SessionStatus.running
        ..value = SessionStatus.idle;
      expect(waiting.state, const ChatQueueState());
      status.value = SessionStatus.running;
      waiting.add(_prompt('next'));
      status.value = SessionStatus.idle;
      await settle();
      expect(sending.sent.map((s) => s.text), <String>['next']);
    });

    test('without the message there is nothing to wait for', () async {
      waiting
        ..add(_prompt('later'))
        ..continueAfter(end, _prompt('go on'));
      expect(waiting.edit(0)?.text, 'go on');
      expect(waiting.state.items.map((p) => p.text), <String>['later']);
      expect((waiting.state.paused, waiting.state.resumesAt), (true, null));
      await goOnTo(DateTime(2027));
      expect(sending.sent, isEmpty);
    });

    test('a chat that cannot take it then keeps it for the user', () async {
      waiting.continueAfter(end, _prompt('go on'));
      status.value = SessionStatus.needsAuth;
      await goOnTo(DateTime(2027));
      expect(sending.sent, isEmpty);
      expect((waiting.state.paused, waiting.state.resumesAt), (true, null));
      expect(waiting.state.items, hasLength(1));
    });

    test('a try to put it into the running turn does not end the wait', () async {
      waiting.continueAfter(end, _prompt('go on'));
      status.value = SessionStatus.running;
      sending.takes = false;
      waiting.sendNow(0);
      await settle();
      expect(waiting.state.resumesAt, DateTime(2026, 12, 31, 5, 1));
      status.value = SessionStatus.error;
      await goOnTo(DateTime(2026, 12, 31, 5, 2));
      expect(sending.sent, hasLength(1));
    });
  });

  group('ChatQueueRegistry', () {
    late ChatQueueRegistry registry;
    late Map<int, ValueNotifier<SessionStatus>> statuses;

    setUp(() {
      statuses = <int, ValueNotifier<SessionStatus>>{};
      registry = ChatQueueRegistry(
        create: (sessionId) => ChatQueueController(
          sessionId: sessionId,
          repository: sending,
          chat: StatusChatRepository((sessionId) => statuses[sessionId]!),
        ),
      );
    });

    tearDown(() {
      registry.dispose();
      for (final notifier in statuses.values) {
        notifier.dispose();
      }
    });

    ChatQueueController open(int sessionId) {
      statuses[sessionId] ??= ValueNotifier<SessionStatus>(SessionStatus.running);
      return registry.acquire(sessionId)..follow();
    }

    test('the same chat gets the same queue', () {
      final first = open(1);
      expect(open(1), same(first));
    });

    test('sessionIds lists the chats with queued messages', () {
      open(1).add(_prompt('a'));
      open(2);

      expect(registry.sessionIds, <int>{1});
    });

    test('a queue of chat A is sent into A after the user switched to chat B', () async {
      open(1).add(_prompt('for A'));
      // The user switches: chat A's widget is gone, chat B's is shown.
      registry.release(1);
      open(2);
      await settle();
      expect(registry.sessionIds, <int>{1});

      statuses[2]!.value = SessionStatus.idle;
      statuses[1]!.value = SessionStatus.idle;
      await settle();

      expect(sending.sent.map((s) => (s.sessionId, s.text)), <(int, String)>[(1, 'for A')]);
      expect(registry.sessionIds, isEmpty);
    });

    test('says while a chat waits for a limit that ends within hours', () async {
      final said = <bool>[];
      registry.isWaiting.addListener(() => said.add(registry.isWaiting.value));
      final now = DateTime.now();

      open(1).continueAfter(now.add(const Duration(hours: 4)), _prompt('go on'));
      open(2).continueAfter(now.add(const Duration(days: 3)), _prompt('go on'));
      expect(said, <bool>[true]);
      registry.discard(1);
      expect(said, <bool>[true, false]);
    });

    test('a wait of days counts once its last hours begin', () async {
      final end = DateTime(2027, 1, 3, 17);
      var now = DateTime(2026, 12, 31);
      final long = ChatQueueRegistry(
        now: () => now,
        lookEvery: const Duration(milliseconds: 5),
        create: (sessionId) => ChatQueueController(
          sessionId: sessionId,
          repository: sending,
          chat: StatusChatRepository((_) => status),
          now: () => now,
        ),
      );
      addTearDown(long.dispose);
      long.acquire(1).continueAfter(end, _prompt('go on'));
      expect(long.isWaiting.value, isFalse);
      now = end.subtract(const Duration(hours: 5));
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(long.isWaiting.value, isTrue);
    });

    test('an empty queue nobody shows is disposed; a held one is kept', () async {
      final shown = open(1);
      registry.release(1);
      await settle();
      expect(shown.isDisposed, isTrue);

      final held = open(2)..add(_prompt('a'));
      registry.release(2);
      await settle();
      expect(held.isDisposed, isFalse);
      expect(open(2), same(held));
    });

    test('a queue nobody shows is kept while its send runs, so a refused one comes back', () async {
      final hold = sending.hold = Completer<void>();
      final queue = open(1)..add(_prompt('a'));
      registry.release(1);

      statuses[1]!.value = SessionStatus.idle;
      await settle();
      expect(queue.state.items, isEmpty);
      expect(queue.isDisposed, isFalse);

      sending.failWith = StateError('Cannot send a prompt while the session is running');
      hold.complete();
      await settle();
      await settle();

      expect(queue.isDisposed, isFalse);
      expect(queue.state.items.map((p) => p.text), <String>['a']);
      expect(registry.sessionIds, <int>{1});
    });

    test('discard forgets the messages of a deleted chat', () async {
      final unshown = open(1)..add(_prompt('a'));
      registry.release(1);
      final shown = open(2)..add(_prompt('b'));

      registry
        ..discard(1)
        ..discard(2)
        ..discard(3);
      await settle();

      expect(registry.sessionIds, isEmpty);
      expect(unshown.isDisposed, isTrue);
      // The chat on screen keeps its (now empty) queue until it goes.
      expect(shown.isDisposed, isFalse);
      expect(shown.state.items, isEmpty);
    });

    test('dispose stops every queue', () async {
      final queue = open(1)..add(_prompt('a'));

      registry.dispose();
      statuses[1]!.value = SessionStatus.idle;
      await settle();

      expect(queue.isDisposed, isTrue);
      expect(sending.sent, isEmpty);
      expect(registry.sessionIds, isEmpty);
    });

    test('a queue nobody shows is disposed once it has sent everything', () async {
      final queue = open(1)..add(_prompt('a'));
      registry.release(1);

      statuses[1]!.value = SessionStatus.idle;
      await settle();

      expect(queue.isDisposed, isTrue);
      expect(registry.sessionIds, isEmpty);
    });
  });
}

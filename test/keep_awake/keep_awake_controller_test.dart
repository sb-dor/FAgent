import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/keep_awake/controller/keep_awake_controller.dart';
import 'package:flutter_code_agent/keep_awake/data/keep_awake_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_system_power.dart';

void main() {
  late StreamController<SessionStatusChange> changes;
  late MemorySystemPower power;
  late ValueNotifier<bool> isWaiting;
  late KeepAwakeController controller;

  setUp(() async {
    changes = StreamController<SessionStatusChange>.broadcast(sync: true);
    power = MemorySystemPower();
    isWaiting = ValueNotifier<bool>(false);
    controller = KeepAwakeController(
      repository: KeepAwakeRepositoryImpl(
        statusChanges: changes.stream,
        isWaiting: isWaiting,
        power: power,
      ),
    )..watch();
    await pumpEventQueue();
  });

  tearDown(() async {
    if (!controller.isDisposed) controller.dispose();
    await changes.close();
    isWaiting.dispose();
  });

  Future<void> move(int chat, SessionStatus from, SessionStatus to) async {
    changes.add((sessionId: chat, from: from, to: to));
    await pumpEventQueue();
  }

  test('awake from the first agent that works to the last', () async {
    await move(1, SessionStatus.idle, SessionStatus.running);
    await move(2, SessionStatus.idle, SessionStatus.running);
    await move(1, SessionStatus.running, SessionStatus.idle);
    expect(power.asked, <bool>[true]);
    await move(2, SessionStatus.running, SessionStatus.error);
    expect(power.asked, <bool>[true, false]);
  });

  test('awake while a chat waits to go on by itself', () async {
    isWaiting.value = true;
    await pumpEventQueue();
    expect(power.asked, <bool>[true]);
    // Its time has come: the agent works.
    await move(1, SessionStatus.error, SessionStatus.running);
    isWaiting.value = false;
    await pumpEventQueue();
    expect(power.asked, <bool>[true]);
    controller.setWanted(isWanted: false);
    await pumpEventQueue();
    expect(power.asked, <bool>[true, false]);
  });

  test('an agent that waits for the user keeps nothing awake', () async {
    await move(1, SessionStatus.idle, SessionStatus.running);
    await move(1, SessionStatus.running, SessionStatus.awaitingPermission);
    expect(power.asked, <bool>[true, false]);
    await move(1, SessionStatus.awaitingPermission, SessionStatus.running);
    expect(power.asked, <bool>[true, false, true]);
  });

  test('the switch counts at once, also in the middle of the work', () async {
    controller.setWanted(isWanted: false);
    await move(1, SessionStatus.idle, SessionStatus.running);
    expect(power.asked, isEmpty);
    controller.setWanted(isWanted: true);
    await pumpEventQueue();
    expect(power.asked, <bool>[true]);
    controller.setWanted(isWanted: false);
    await pumpEventQueue();
    expect(power.asked, <bool>[true, false]);
  });

  test('a failure is tried again with the next change', () async {
    power.error = Exception('no caffeinate');
    await move(1, SessionStatus.idle, SessionStatus.running);
    power.error = null;
    await move(2, SessionStatus.idle, SessionStatus.running);
    expect(power.asked, <bool>[true]);
  });

  test('it lets go when it is closed', () async {
    await move(1, SessionStatus.idle, SessionStatus.running);
    controller.dispose();
    await pumpEventQueue();
    expect(power.asked, <bool>[true, false]);
  });
}

import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/acp/live_session.dart';
import 'package:flutter_code_agent/_core/acp/permission_broker.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/chat/widgets/chat_feed.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  late Dependencies dependencies;
  late LiveSession live;
  late int sessionId;

  /// Whether the chat is shown; the workspace hides it the same way.
  late ValueNotifier<bool> shown;

  setUp(() {
    dependencies = testDependencies();
    addTearDown(dependencies.database.close);
    shown = ValueNotifier<bool>(true);
    addTearDown(shown.dispose);
  });

  /// A chat on a stored session (no agent is started) whose agent the test scripts.
  Future<void> pumpChat(WidgetTester tester) async {
    final database = dependencies.database;
    final projectId = (await tester.runAsync(
      () => database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/tmp', name: 'p')),
    ))!;
    sessionId = (await tester.runAsync(
      () => database
          .into(database.sessionsTable)
          .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: 'claude')),
    ))!;
    await tester.pumpWidget(
      testApp(
        dependencies: dependencies,
        ValueListenableBuilder<bool>(
          valueListenable: shown,
          builder: (context, visible, chat) => TickerMode(
            enabled: visible,
            child: Offstage(
              offstage: !visible,
              child: ExcludeFocus(excluding: !visible, child: chat!),
            ),
          ),
          child: ChatConfigWidget(
            sessionId: sessionId,
            project: Project(id: projectId, path: '/tmp', name: 'p', isFlutter: false),
          ),
        ),
      ),
    );
    live = (await tester.runAsync(() => dependencies.agentHub.session(sessionId)))!;
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
  }

  /// The agent streams one more piece of its message, and the app's refold time passes. Nothing is
  /// drawn: that takes a pump.
  Future<void> chunk(WidgetTester tester, String text) async {
    await tester.runAsync(() async {
      live.store.addAgentFrame('agent_message_chunk', <String, Object?>{
        'params': <String, Object?>{
          'update': <String, Object?>{
            'content': <String, Object?>{'type': 'text', 'text': text},
          },
        },
      });
    });
    await tester.binding.delayed(const Duration(milliseconds: 60));
  }

  Future<void> setShown(WidgetTester tester, {required bool value}) async {
    shown.value = value;
    await tester.pump();
  }

  Finder feed() => find.byType(ChatFeed, skipOffstage: false);

  testWidgets('a hidden chat is not built while the agent streams', (tester) async {
    await pumpChat(tester);
    await chunk(tester, 'start\n\n');
    await tester.pump();
    await setShown(tester, value: false);

    var rebuilt = 0;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.widget is ChatFeed) rebuilt++;
    };
    try {
      for (var i = 0; i < 50; i++) {
        await chunk(tester, 'chunk $i\n\n');
        await tester.pump();
      }
    } finally {
      debugOnRebuildDirtyWidget = null;
    }

    expect(rebuilt, 0);
  });

  testWidgets('shown again it has everything at once', (tester) async {
    await pumpChat(tester);
    await setShown(tester, value: false);
    for (var i = 0; i < 50; i++) {
      await chunk(tester, 'chunk $i\n\n');
      await tester.pump();
    }
    expect(find.textContaining('chunk 49', findRichText: true, skipOffstage: false), findsNothing);

    await setShown(tester, value: true);

    expect(find.textContaining('chunk 49', findRichText: true), findsOneWidget);
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: find.byType(ChatFeed), matching: find.byType(Scrollable)).first,
        )
        .position;
    expect(position.maxScrollExtent, greaterThan(0));
    // The list is reversed: its start is the bottom of the feed.
    expect(position.pixels, 0);
  });

  testWidgets('a permission request that came while hidden is there', (tester) async {
    await pumpChat(tester);
    await setShown(tester, value: false);
    const requestId = 'claude#1#9';
    PermissionDecision? decision;
    await tester.runAsync(() async {
      dependencies.agentHub.permissions
          .wait(requestId, sessionId: sessionId)
          .then((d) => decision = d)
          .ignore();
      await live.store.addDurable(
        SessionEventOrigin.agent,
        SessionEventKind.permissionRequest,
        <String, Object?>{
          'requestId': requestId,
          'params': <String, Object?>{
            'toolCall': <String, Object?>{
              'title': 'Run ls',
              'rawInput': <String, Object?>{'command': 'ls'},
            },
            'options': <Map<String, Object?>>[
              <String, Object?>{'optionId': 'once', 'name': 'Once', 'kind': 'allow_once'},
              <String, Object?>{'optionId': 'no', 'name': 'No', 'kind': 'reject_once'},
            ],
          },
        },
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump(const Duration(milliseconds: 100));

    await setShown(tester, value: true);

    expect(find.text('Run this command?'), findsOneWidget);
    await tester.tap(find.byType(TextField));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    expect(decision, isA<PermissionSelected>().having((d) => d.optionId, 'optionId', 'once'));
  });

  testWidgets('a chat first opened while hidden builds when shown', (tester) async {
    shown.value = false;
    await pumpChat(tester);
    await chunk(tester, 'hello');
    await tester.pump();
    expect(feed(), findsNothing);

    await setShown(tester, value: true);

    expect(find.textContaining('hello', findRichText: true), findsOneWidget);
  });
}

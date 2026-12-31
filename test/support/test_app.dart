import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/app_mcp/app_mcp_server.dart';
import 'package:flutter_code_agent/_core/app_mcp/app_mcp_tokens.dart';
import 'package:flutter_code_agent/_core/app_mcp/app_mcp_tool.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/drop_zone/drop_zone.dart';
import 'package:flutter_code_agent/_core/drop_zone/drop_zone_event.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/notifications/system_notifications.dart';
import 'package:flutter_code_agent/_core/power/system_power.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/_core/telemetry/sentry_gateway.dart';
import 'package:flutter_code_agent/_core/utils/url_opener.dart';
import 'package:flutter_code_agent/agent_sessions/models/agent_session_list.dart';
import 'package:flutter_code_agent/agents/data/agent_options_catalog.dart';
import 'package:flutter_code_agent/agents/data/agent_probe.dart';
import 'package:flutter_code_agent/agents/data/agents_repository.dart';
import 'package:flutter_code_agent/app_hands/data/app_hands_repository.dart';
import 'package:flutter_code_agent/app_run/data/app_run_repository.dart';
import 'package:flutter_code_agent/app_run/data/devices_repository.dart';
import 'package:flutter_code_agent/app_run/data/run_config_repository.dart';
import 'package:flutter_code_agent/app_run/data/widget_picker_repository.dart';
import 'package:flutter_code_agent/app_settings/widgets/app_settings_config_widget.dart';
import 'package:flutter_code_agent/branch_push/data/branch_push_repository.dart';
import 'package:flutter_code_agent/change_comments/data/agent_comments_repository.dart';
import 'package:flutter_code_agent/chat/controller/chat_queue_controller.dart';
import 'package:flutter_code_agent/chat/data/chat_repository.dart';
import 'package:flutter_code_agent/chat_draft/data/chat_drafts_repository.dart';
import 'package:flutter_code_agent/chat_export/data/chat_export_repository.dart';
import 'package:flutter_code_agent/chat_fork/data/chat_fork_repository.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/data/code_files_repository.dart';
import 'package:flutter_code_agent/code_view/data/code_view_state_repository.dart';
import 'package:flutter_code_agent/code_view/data/dart_analysis_repository.dart';
import 'package:flutter_code_agent/commit_creation/data/commit_repository.dart';
import 'package:flutter_code_agent/external_editors/data/external_editors_repository.dart';
import 'package:flutter_code_agent/flutter_sdk/data/flutter_sdk_repository.dart';
import 'package:flutter_code_agent/flutter_sdk/data/flutter_sdk_repository_impl.dart';
import 'package:flutter_code_agent/git_changes/data/git_changes_repository.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/mcp_servers/data/mcp_probe.dart';
import 'package:flutter_code_agent/mcp_servers/data/mcp_servers_repository.dart';
import 'package:flutter_code_agent/permission_rules/data/permission_rules_repository.dart';
import 'package:flutter_code_agent/project_copy/data/project_copy_repository.dart';
import 'package:flutter_code_agent/project_copy_deletion/data/project_copy_deletion_repository.dart';
import 'package:flutter_code_agent/project_copy_merge/data/project_copy_merge_repository.dart';
import 'package:flutter_code_agent/project_creation/data/project_creation_repository.dart';
import 'package:flutter_code_agent/project_opening/data/project_opening_repository.dart';
import 'package:flutter_code_agent/project_rules/data/project_rules_repository.dart';
import 'package:flutter_code_agent/project_trust/data/project_trust_repository.dart';
import 'package:flutter_code_agent/prompt_sending/data/prompt_sending_repository.dart';
import 'package:flutter_code_agent/pull_request/data/pull_request_repository.dart';
import 'package:flutter_code_agent/pull_request_status/data/pull_request_status_repository.dart';
import 'package:flutter_code_agent/shell_command/controller/shell_command_registry.dart';
import 'package:flutter_code_agent/shell_command/data/shell_command_repository.dart';
import 'package:flutter_code_agent/side_chat/data/side_chat_repository.dart';
import 'package:flutter_code_agent/skills/data/chat_skills_repository.dart';
import 'package:flutter_code_agent/skills/data/skills_repository.dart';
import 'package:flutter_code_agent/snippets/data/snippets_repository.dart';
import 'package:flutter_code_agent/turn_restore/data/turn_restore_repository.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_project_rules.dart';
import 'flutter_version_runner.dart';
import 'memory_agent_sessions_repository.dart';
import 'memory_agents_repository.dart';
import 'memory_branch_push_repository.dart';
import 'memory_chat_fork_repository.dart';
import 'memory_code_view_state_repository.dart';
import 'memory_commit_repository.dart';
import 'memory_dart_analysis_repository.dart';
import 'memory_devices_repository.dart';
import 'memory_external_editors_repository.dart';
import 'memory_git_changes_repository.dart';
import 'memory_permission_rules_repository.dart';
import 'memory_project_copy_deletion_repository.dart';
import 'memory_project_copy_merge_repository.dart';
import 'memory_project_copy_repository.dart';
import 'memory_project_creation_repository.dart';
import 'memory_project_opening_repository.dart';
import 'memory_project_trust_repository.dart';
import 'memory_pull_request_repository.dart';
import 'memory_pull_request_status_repository.dart';
import 'memory_run_config_repository.dart';
import 'memory_shell_command_repository.dart';
import 'memory_skills_repository.dart';
import 'memory_snippets_repository.dart';
import 'memory_system_notifications.dart';
import 'memory_system_power.dart';
import 'memory_turn_restore_repository.dart';
import 'scripted_app_hands_repository.dart';
import 'scripted_app_run_repository.dart';
import 'scripted_mcp_probe.dart';
import 'scripted_widget_picker_repository.dart';

/// Dependencies backed by an in-memory database; no agent is ever started. A test can pass its own
/// [appRunRepository], [devicesRepository], [widgetPickerRepository],
/// [appHandsRepository] or [runConfigRepository] (a
/// [MemoryRunConfigRepository] by default).
///
/// The run and the devices are a [ScriptedAppRunRepository] and a [MemoryDevicesRepository], both
/// marked as previews, so the Preview badges show unless the test passes real-looking ones.
///
/// The skills repository is an in-memory one with a built-in skill and rule unless the test passes
/// its own [skillsRepository]; it never touches the file system. The agents are an in-memory
/// [MemoryAgentsRepository] (a signed-in Claude and the two preview agents) unless the test passes
/// its own [agentsRepository]. The MCP servers repository runs on the in-memory database unless the
/// test passes its own [mcpServersRepository]. The chat skills repository runs on the in-memory
/// database unless the test passes its own [chatSkillsRepository]. The permission rules are an in-memory
/// [MemoryPermissionRulesRepository] without any rule unless the test passes its own
/// [permissionRulesRepository]. The Flutter SDK repository is the fake one with a `flutter` on
/// `PATH` and no delay unless the test passes its own [flutterSdkRepository]. The project creation
/// repository is a [MemoryProjectCreationRepository] unless the test passes its own
/// [projectCreationRepository]; a created project is added through a
/// [MemoryProjectOpeningRepository] (id 1) and trusted through a [MemoryProjectTrustRepository]
/// unless the test passes its own [projectOpeningRepository] or [projectTrustRepository]. The
/// app's MCP server is a real one that is never started unless the test passes its own
/// [appMcpServer]. The MCP servers repository probes with a [ScriptedMcpProbe]
/// that fails every server unless the test passes its own [mcpProbe]. Nothing is ever dropped on
/// the window unless the test passes its own [dropZone] (`DropZone.fromStream` of a controller).
/// The Code view reads the real file system unless the test passes its own [codeFilesRepository],
/// and remembers its state in a [MemoryCodeViewStateRepository] unless it passes
/// [codeViewStateRepository].
Dependencies testDependencies({
  Duration step = const Duration(milliseconds: 1),
  IAppRunRepository? appRunRepository,
  IDevicesRepository? devicesRepository,
  IWidgetPickerRepository? widgetPickerRepository,
  IAppHandsRepository? appHandsRepository,
  IRunConfigRepository? runConfigRepository,
  ICodeFilesRepository? codeFilesRepository,
  ICodeViewStateRepository? codeViewStateRepository,
  IDartAnalysisRepository Function(String root)? analysisFor,
  ISnippetsRepository? snippetsRepository,
  ISkillsRepository? skillsRepository,
  IChatSkillsRepository? chatSkillsRepository,
  IAgentsRepository? agentsRepository,
  IMcpServersRepository? mcpServersRepository,
  IPermissionRulesRepository? permissionRulesRepository,
  IFlutterSdkRepository? flutterSdkRepository,
  IProjectCreationRepository? projectCreationRepository,
  IProjectOpeningRepository? projectOpeningRepository,
  IProjectTrustRepository? projectTrustRepository,
  IAppMcpServer? appMcpServer,
  IMcpProbe? mcpProbe,
  DropZone? dropZone,
  ISystemNotifications? systemNotifications,
  ISystemPower? systemPower,
  IShellCommandRepository? shellCommandRepository,
  IExternalEditorsRepository? externalEditorsRepository,
  IProjectRulesRepository? projectRulesRepository,
  UrlOpener? openUrl,
  IChatForkRepository? chatForkRepository,
  AgentSessionList agentSessions = const AgentSessionList(),
  ITurnRestoreRepository? turnRestoreRepository,
  IGitChangesRepository? gitChangesRepository,
  ICommitRepository? commitRepository,
  IBranchPushRepository? branchPushRepository,
  IProjectCopyRepository? projectCopyRepository,
  IProjectCopyDeletionRepository? projectCopyDeletionRepository,
  IProjectCopyMergeRepository? projectCopyMergeRepository,
  IPullRequestRepository? pullRequestRepository,
  IPullRequestStatusRepository? pullRequestStatusRepository,
}) {
  final database = AppDatabase(NativeDatabase.memory());
  const environment = ShellEnvironment(<String, String>{'PATH': '/usr/bin:/bin'});
  final appMcpTokens = AppMcpTokens(database: database);
  final appServer =
      appMcpServer ??
      AppMcpServerImpl(
        tokens: appMcpTokens,
        tools: const <AppMcpTool>[],
        instructions: appMcpInstructions,
      );
  final probe = mcpProbe ?? ScriptedMcpProbe();
  final sdkRepository =
      flutterSdkRepository ??
      FlutterSdkRepositoryImpl(
        which: (_) => '/opt/flutter/bin/flutter',
        runProcess: flutterVersionRunner,
        runDoctor: flutterDoctorRunner,
      );
  final hub = AgentHub(database: database, environment: environment);
  final codeFiles = codeFilesRepository ?? CodeFilesRepositoryImpl(environment: environment);
  final codeState = codeViewStateRepository ?? MemoryCodeViewStateRepository();
  final snippets = snippetsRepository ?? MemorySnippetsRepository();
  final commands = shellCommandRepository ?? MemoryShellCommandRepository();
  final shellCommands = ShellCommandRegistry(repository: commands);
  final dependencies = Dependencies()
    ..database = database
    // No DSN and no log database: Settings shows "no crash reporting" and nothing is sent.
    ..sentryGateway = SentryGateway(dsn: '', projectPackages: const <String>{})
    ..dropZone = dropZone ?? DropZone.fromStream(const Stream<DropZoneEvent>.empty())
    ..systemNotifications = systemNotifications ?? MemorySystemNotifications()
    ..systemPower = systemPower ?? MemorySystemPower()
    ..shellCommandRepository = commands
    ..shellCommands = shellCommands
    ..externalEditorsRepository = externalEditorsRepository ?? MemoryExternalEditorsRepository()
    ..shellEnvironment = environment
    // A test never opens the browser: a link it taps goes to the test's own [openUrl].
    ..openUrl = openUrl ?? (_) async {}
    ..agentOptionsCatalog = AgentOptionsCatalogImpl(database: database)
    ..agentHub = hub
    ..chatForkRepository = chatForkRepository ?? MemoryChatForkRepository(database)
    ..agentCommentsRepository = AgentCommentsRepositoryImpl(hub: hub, database: database)
    ..agentSessionsRepository = MemoryAgentSessionsRepository(database, list: agentSessions)
    ..turnRestoreRepository = turnRestoreRepository ?? MemoryTurnRestoreRepository()
    ..gitChangesRepository = gitChangesRepository ?? MemoryGitChangesRepository()
    ..commitRepository = commitRepository ?? MemoryCommitRepository()
    ..branchPushRepository = branchPushRepository ?? MemoryBranchPushRepository()
    ..projectCopyRepository = projectCopyRepository ?? MemoryProjectCopyRepository()
    ..projectCopyDeletionRepository =
        projectCopyDeletionRepository ?? MemoryProjectCopyDeletionRepository(database)
    ..projectCopyMergeRepository = projectCopyMergeRepository ?? MemoryProjectCopyMergeRepository()
    ..pullRequestRepository = pullRequestRepository ?? MemoryPullRequestRepository()
    ..pullRequestStatusRepository =
        pullRequestStatusRepository ?? MemoryPullRequestStatusRepository()
    ..chatQueues = ChatQueueRegistry(
      create: (sessionId) => ChatQueueController(
        sessionId: sessionId,
        repository: PromptSendingRepositoryImpl(hub: hub),
        chat: ChatRepositoryImpl(hub: hub),
      ),
      onDiscard: shellCommands.discard,
    )
    ..chatDraftsRepository = ChatDraftsRepositoryImpl(database: database)
    ..chatExportRepository = ChatExportRepositoryImpl(database: database, hub: hub, home: null)
    ..stopFollowingCustomAgents = () async {}
    ..agentProbe = AgentProbeImpl(environment: environment)
    ..agentsRepository = agentsRepository ?? MemoryAgentsRepository()
    ..devicesRepository = devicesRepository ?? MemoryDevicesRepository(step: step, isPreview: true)
    ..appRunRepository = appRunRepository ?? ScriptedAppRunRepository(step: step, isPreview: true)
    ..widgetPickerRepository = widgetPickerRepository ?? ScriptedWidgetPickerRepository(step: step)
    ..appHandsRepository = appHandsRepository ?? ScriptedAppHandsRepository()
    ..runConfigRepository = runConfigRepository ?? MemoryRunConfigRepository()
    ..codeFilesRepository = codeFiles
    ..codeViewStateRepository = codeState
    ..snippetsRepository = snippets
    ..codeViews = CodeViewRegistry(
      files: codeFiles,
      state: codeState,
      analysisFor: analysisFor ?? (root) => MemoryDartAnalysisRepository(),
      snippets: snippets,
    )
    ..chatSkillsRepository = chatSkillsRepository ?? ChatSkillsRepositoryImpl(database: database)
    ..permissionRulesRepository = permissionRulesRepository ?? MemoryPermissionRulesRepository()
    ..projectCreationRepository = projectCreationRepository ?? MemoryProjectCreationRepository()
    ..projectOpeningRepository = projectOpeningRepository ?? MemoryProjectOpeningRepository()
    ..projectTrustRepository = projectTrustRepository ?? MemoryProjectTrustRepository()
    ..appMcpTokens = appMcpTokens
    ..appMcpServer = appServer
    ..flutterSdkRepository = sdkRepository
    ..mcpProbe = probe
    ..mcpServersRepository =
        mcpServersRepository ??
        McpServersRepositoryImpl(
          database: database,
          appServer: appServer,
          probe: probe,
          flutter: () => sdkRepository.pathFor(null),
        )
    ..skillsRepository =
        skillsRepository ??
        MemorySkillsRepository(
          items: [memorySkill('feature-architecture'), memoryRule('dart-style')],
          texts: {
            'skill:builtin:feature-architecture': '# feature-architecture\n',
            'rule:builtin:dart-style': '# dart-style\n',
          },
        );
  dependencies.sideChatRepository = SideChatRepositoryImpl(
    database: database,
    hub: hub,
    queuedChats: dependencies.chatQueues,
    forks: dependencies.chatForkRepository,
  );
  return dependencies
    // Every project has its rules: no test sees the offer unless it passes its own.
    ..projectRulesRepository = projectRulesRepository ?? FakeProjectRules(allHaveRules: true);
}

/// Wraps [child] in the app's localizations, [theme] (light by default) and [dependencies].
///
/// With [withSettings] the app also has the window settings (`AppSettingsConfigWidget`) that the
/// workspace widgets need. They watch the database, so such a test must end with [disposeTestApp].
///
/// [builder] wraps the app's navigator, so what it adds is an ancestor of every route.
Widget testApp(
  Widget child, {
  Dependencies? dependencies,
  Locale locale = const Locale('en'),
  ThemeData? theme,
  TransitionBuilder? builder,
  bool withSettings = false,
}) {
  final app = MaterialApp(
    theme: theme ?? AppTheme.light(),
    builder: builder,
    locale: locale,
    localizationsDelegates: const <LocalizationsDelegate<Object?>>[
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
      Localization.delegate,
    ],
    supportedLocales: Localization.supportedLocales,
    home: Scaffold(body: child),
  );
  return (dependencies ?? testDependencies()).inject(
    child: withSettings ? AppSettingsConfigWidget(child: app) : app,
  );
}

/// A desktop-sized test view.
void useDesktopView(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(1280, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Unmounts the app so drift's stream subscriptions are cancelled, then lets
/// their zero-length cleanup timers fire (flutter_test fails on timers left
/// after a test). The code views are closed as when the app quits, with the timers that put their
/// analysis to sleep. The in-memory database is simply dropped.
Future<void> disposeTestApp(WidgetTester tester, Dependencies dependencies) async {
  await tester.pumpWidget(const SizedBox.shrink());
  dependencies.codeViews.close().ignore();
  await tester.pump(const Duration(seconds: 1));
}

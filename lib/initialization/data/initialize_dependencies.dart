import 'dart:async';
import 'dart:io' as io;

import 'package:control/control.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/app_mcp/app_mcp_server.dart';
import 'package:flutter_code_agent/_core/app_mcp/app_mcp_tokens.dart';
import 'package:flutter_code_agent/_core/app_mcp/app_mcp_tool.dart';
import 'package:flutter_code_agent/_core/controller/controller_observer.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/drop_zone/drop_zone.dart';
import 'package:flutter_code_agent/_core/flutter_daemon/flutter_executable.dart';
import 'package:flutter_code_agent/_core/git/git_command.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/_core/git/git_worktrees.dart';
import 'package:flutter_code_agent/_core/notifications/system_notifications.dart';
import 'package:flutter_code_agent/_core/power/system_power.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/_core/utils/error_util.dart';
import 'package:flutter_code_agent/_core/utils/url_opener.dart';
import 'package:flutter_code_agent/agent_sessions/data/agent_sessions_repository.dart';
import 'package:flutter_code_agent/agents/data/agent_options_catalog.dart';
import 'package:flutter_code_agent/agents/data/agent_probe.dart';
import 'package:flutter_code_agent/agents/data/agents_repository.dart';
import 'package:flutter_code_agent/app_hands/data/app_call_describer.dart';
import 'package:flutter_code_agent/app_hands/data/app_hands_repository.dart';
import 'package:flutter_code_agent/app_mcp_tools/data/comment_tool.dart';
import 'package:flutter_code_agent/app_mcp_tools/data/hands_tools.dart';
import 'package:flutter_code_agent/app_mcp_tools/data/run_tools.dart';
import 'package:flutter_code_agent/app_mcp_tools/data/skill_tools.dart';
import 'package:flutter_code_agent/app_run/data/app_run_repository.dart';
import 'package:flutter_code_agent/app_run/data/devices_repository.dart';
import 'package:flutter_code_agent/app_run/data/run_config_repository.dart';
import 'package:flutter_code_agent/app_run/data/widget_picker_repository_impl.dart';
import 'package:flutter_code_agent/app_settings/data/app_settings_repository.dart';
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
import 'package:flutter_code_agent/flutter_sdk/data/flutter_sdk_repository_impl.dart';
import 'package:flutter_code_agent/git_changes/data/git_changes_repository.dart';
import 'package:flutter_code_agent/initialization/data/error_log_step.dart';
import 'package:flutter_code_agent/initialization/data/platform_initialization.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/initialization/models/initialization_exception.dart';
import 'package:flutter_code_agent/mcp_servers/data/mcp_probe.dart';
import 'package:flutter_code_agent/mcp_servers/data/mcp_servers_repository.dart';
import 'package:flutter_code_agent/permission_rules/data/permission_rules_repository.dart';
import 'package:flutter_code_agent/project_copy/data/project_copy_repository.dart';
import 'package:flutter_code_agent/project_copy_deletion/data/project_copy_deletion_repository.dart';
import 'package:flutter_code_agent/project_copy_merge/data/project_copy_merge_repository.dart';
import 'package:flutter_code_agent/project_creation/data/project_creation_repository_impl.dart';
import 'package:flutter_code_agent/project_opening/data/project_opening_repository.dart';
import 'package:flutter_code_agent/project_rules/data/project_rules_repository.dart';
import 'package:flutter_code_agent/project_trust/data/project_trust_repository.dart';
import 'package:flutter_code_agent/projects/data/projects_repository.dart';
import 'package:flutter_code_agent/prompt_sending/data/prompt_sending_repository.dart';
import 'package:flutter_code_agent/pull_request/data/pull_request_repository.dart';
import 'package:flutter_code_agent/pull_request_status/data/pull_request_status_repository.dart';
import 'package:flutter_code_agent/session_context/data/session_context_repository.dart';
import 'package:flutter_code_agent/shell_command/controller/shell_command_registry.dart';
import 'package:flutter_code_agent/shell_command/data/shell_command_repository.dart';
import 'package:flutter_code_agent/side_chat/data/side_chat_repository.dart';
import 'package:flutter_code_agent/skills/data/builtin_knowledge.dart';
import 'package:flutter_code_agent/skills/data/chat_skills_repository.dart';
import 'package:flutter_code_agent/skills/data/skills_repository.dart';
import 'package:flutter_code_agent/snippets/data/snippet_licenses.dart';
import 'package:flutter_code_agent/snippets/data/snippets_repository.dart';
import 'package:flutter_code_agent/turn_files/data/git_snapshots.dart';
import 'package:flutter_code_agent/turn_files/data/git_turn_files_observer.dart';
import 'package:flutter_code_agent/turn_files/data/snapshot_cleanup.dart';
import 'package:flutter_code_agent/turn_restore/data/turn_restore_repository.dart';
import 'package:l/l.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Opens one thing at startup.
typedef InitializationStep = FutureOr<void> Function(Dependencies dependencies);

/// Closes what the step of the same name opened.
typedef InitializationCloser = FutureOr<void> Function(Dependencies dependencies);

/// The startup steps, for the test that checks the closers against them.
@visibleForTesting
Map<String, InitializationStep> get initializationStepsForTest => _initializationSteps;

/// The closers, for the test that checks them against the steps.
@visibleForTesting
Map<String, InitializationCloser> get initializationClosersForTest => _initializationClosers;

/// Initializes the app and returns a [Dependencies] object.
///
/// When a step fails, the closers of the steps that finished run in reverse order (one that fails
/// is logged, the rest still run), then an [InitializationException] is thrown. The steps share one
/// [timeout]; a step that runs past it fails the run with a [TimeoutException].
Future<Dependencies> $initializeDependencies({
  void Function(int progress, String message)? onProgress,
  @visibleForTesting Map<String, InitializationStep>? steps,
  @visibleForTesting Map<String, InitializationCloser>? closers,
  Duration timeout = const Duration(minutes: 1),
}) async {
  final stepMap = steps ?? _initializationSteps;
  final closerMap = closers ?? _initializationClosers;
  final dependencies = Dependencies();
  final totalSteps = stepMap.length;
  final finished = <String>[];
  final clock = Stopwatch()..start();
  var currentStep = 0;
  for (final step in stepMap.entries) {
    try {
      currentStep++;
      final percent = (currentStep * 100 ~/ totalSteps).clamp(0, 100);
      onProgress?.call(percent, step.key);
      l.v6('Initialization | $currentStep/$totalSteps ($percent%) | "${step.key}"');
      // A future cannot be cancelled: a step past the deadline keeps running, so its own closer
      // runs when it completes, and the run goes on no further.
      final running = Future<void>.sync(() => step.value(dependencies));
      final remaining = timeout - clock.elapsed;
      try {
        await running.timeout(remaining.isNegative ? Duration.zero : remaining);
      } on TimeoutException {
        final close = closerMap[step.key];
        unawaited(
          running.then<void>((_) async {
            try {
              await close?.call(dependencies);
            } on Object catch (closeError, closeStackTrace) {
              l.w(
                'Initialization | closing late "${step.key}" failed: $closeError',
                closeStackTrace,
              );
            }
          }, onError: (Object _) {}),
        );
        rethrow;
      }
      finished.add(step.key);
    } on Object catch (error, stackTrace) {
      l.e('Initialization failed at step "${step.key}": $error', stackTrace);
      // Before the closers: they close the error log, and a report after that is lost.
      unawaited(ErrorUtil.logError(error, stackTrace, hint: 'STARTUP ERROR', fatal: true));
      await ErrorUtil.settled();
      for (final name in finished.reversed) {
        final close = closerMap[name];
        if (close == null) continue;
        try {
          await close(dependencies);
        } on Object catch (closeError, closeStackTrace) {
          l.w('Initialization | closing "$name" failed: $closeError', closeStackTrace);
        }
      }
      Error.throwWithStackTrace(InitializationException(step.key, error), stackTrace);
    }
  }
  return dependencies;
}

final Map<String, InitializationStep> _initializationSteps = <String, InitializationStep>{
  // First, so every later step and its failure is in the log.
  'Error log': startErrorLog,
  'Platform pre-initialization': (_) => $platformInitialization(),
  'Observer state management': (_) => Controller.observer = const ControllerObserver(),
  'Connect to database': (dependencies) =>
      dependencies.database = AppDatabase.defaults(name: 'app_database'),
  // The native drop view of the window (macos/Runner/DropZone.swift).
  'Listen to file drops': (dependencies) => dependencies.dropZone = DropZone.platform(),
  // Native too (macos/Runner/ChatNotifications.swift); asks for nothing until the first one.
  'Prepare notifications': (dependencies) =>
      dependencies.systemNotifications = SystemNotifications(),
  'Prepare the sleep of the computer': (dependencies) => dependencies.systemPower = SystemPower(),
  'Open links in the browser': (dependencies) => dependencies.openUrl = openUrl,
  'Create external editors repository': (dependencies) =>
      dependencies.externalEditorsRepository = ExternalEditorsRepositoryImpl(
        applicationFolders: <String>[
          if (io.Platform.isMacOS) ...<String>[
            '/Applications',
            if (io.Platform.environment['HOME'] case final home?) p.join(home, 'Applications'),
          ],
        ],
      ),
  'Resolve shell environment': (dependencies) async =>
      dependencies.shellEnvironment = await ShellEnvironment.resolve(),
  'Create shell command repository': (dependencies) {
    final repository = ShellCommandRepositoryImpl(environment: dependencies.shellEnvironment);
    dependencies
      ..shellCommandRepository = repository
      ..shellCommands = ShellCommandRegistry(repository: repository);
  },
  // The devices and the runs are real (`flutter daemon`, `flutter run --machine`); the widget
  // picker talks to the inspector of a debug run over its VM service.
  'Create app run repositories': (dependencies) {
    final database = dependencies.database;
    final environment = dependencies.shellEnvironment;
    Future<String?> projectPath(int projectId) async => (await (database.select(
      database.projectsTable,
    )..where((project) => project.id.equals(projectId))).getSingleOrNull())?.path;
    final runs = AppRunRepositoryImpl(
      projectPath: projectPath,
      flutter: (path) => flutterExecutableFor(path, which: environment.which),
      environment: environment.variables,
    );
    dependencies
      ..devicesRepository = DevicesRepositoryImpl(
        flutter: () => flutterExecutableFor(null, which: environment.which),
        environment: environment.variables,
      )
      ..appRunRepository = runs
      ..widgetPickerRepository = WidgetPickerRepositoryImpl(
        currentRun: runs.currentRun,
        watchRun: runs.watchRun,
        projectRoot: projectPath,
      )
      ..appHandsRepository = AppHandsRepositoryImpl(
        currentRun: runs.currentRun,
        watchRun: runs.watchRun,
      );
  },
  // Remembers the settings every agent reports, for the Settings screen.
  'Create agent options catalog': (dependencies) =>
      dependencies.agentOptionsCatalog = AgentOptionsCatalogImpl(database: dependencies.database),
  // In the app's own folder: the repositories of the user are only read.
  'Prepare turn snapshots': (dependencies) async {
    final snapshots = GitSnapshots(
      git: GitCommand(environment: dependencies.shellEnvironment),
      folder: p.join((await getApplicationSupportDirectory()).path, 'turn_snapshots'),
    );
    final cleanup = SnapshotCleanup(database: dependencies.database, snapshots: snapshots);
    dependencies
      ..gitSnapshots = snapshots
      ..snapshotCleanup = cleanup;
    unawaited(cleanup.start());
  },
  'Create agent hub': (dependencies) => dependencies.agentHub = AgentHub(
    database: dependencies.database,
    environment: dependencies.shellEnvironment,
    agents: <String, AgentDefinition>{
      for (final agent in AgentDefinition.builtins) agent.id: agent,
    },
    observers: <TurnObserver>[
      GitTurnFilesObserver(
        git: GitCommand(environment: dependencies.shellEnvironment),
        snapshots: dependencies.gitSnapshots,
      ),
    ],
    // The permission card says what a tap is on in the words of the app.
    describeAppCall: appCallDescriber(
      hands: dependencies.appHandsRepository,
      projectOf: (sessionId) async {
        final database = dependencies.database;
        final session = await (database.select(
          database.sessionsTable,
        )..where((session) => session.id.equals(sessionId))).getSingleOrNull();
        return session?.projectId;
      },
    ),
    // Read when a chat starts its agent session, after initialization has finished.
    sessionContext: (sessionId, agent, initializeResult) => dependencies.sessionContextRepository
        .forSession(sessionId: sessionId, agent: agent, initializeResult: initializeResult),
    sessionDefaults: (agentId) async =>
        (await AppSettingsRepositoryImpl(
          database: dependencies.database,
        ).watch().first).sessionDefaults[agentId] ??
        const <String, String>{},
    onConfigOptions: (agentId, options) => dependencies.agentOptionsCatalog
        .save(agentId, options)
        .catchError(
          (Object error, StackTrace stackTrace) =>
              l.w('Agent options | could not save the options of $agentId: $error', stackTrace),
        ),
  ),
  // In memory; quitting asks first while a chat still has queued messages.
  'Create chat queues': (dependencies) => dependencies.chatQueues = ChatQueueRegistry(
    create: (sessionId) => ChatQueueController(
      sessionId: sessionId,
      repository: PromptSendingRepositoryImpl(hub: dependencies.agentHub),
      chat: ChatRepositoryImpl(hub: dependencies.agentHub),
    ),
    onDiscard: dependencies.shellCommands.discard,
  ),
  // The built-in and the custom agents; the hub follows the custom ones in the next step.
  'Create agents repository': (dependencies) {
    final probe = AgentProbeImpl(environment: dependencies.shellEnvironment);
    dependencies
      ..agentProbe = probe
      ..agentsRepository = AgentsRepositoryImpl(
        hub: dependencies.agentHub,
        environment: dependencies.shellEnvironment,
        catalog: dependencies.agentOptionsCatalog,
        database: dependencies.database,
        probe: probe,
      );
  },
  // Waits for the first list, so a chat of a custom agent opened at startup finds its agent.
  'Follow custom agents': (dependencies) async {
    final hub = dependencies.agentHub;
    final first = Completer<void>();
    final subscription = dependencies.agentsRepository.watchCustomAgents().listen(
      (custom) {
        hub.setAgents(<AgentDefinition>[...AgentDefinition.builtins, ...custom]);
        if (!first.isCompleted) first.complete();
      },
      onError: (Object error, StackTrace stackTrace) {
        l.w('Custom agents | could not read them: $error', stackTrace);
        if (!first.isCompleted) first.complete();
      },
    );
    dependencies.stopFollowingCustomAgents = subscription.cancel;
    await first.future.timeout(const Duration(seconds: 5), onTimeout: () {});
    // Every agent, the custom ones included, is checked once in the background; Settings → Agents
    // checks again when it opens.
    unawaited(dependencies.agentsRepository.refreshAll());
  },
  'Create skills repository': (dependencies) async =>
      dependencies.skillsRepository = SkillsRepositoryImpl(
        database: dependencies.database,
        builtin: AssetBuiltinKnowledge(bundle: rootBundle),
        userRoot: (await getApplicationSupportDirectory()).path,
      ),
  'Create project rules repository': (dependencies) =>
      dependencies.projectRulesRepository = ProjectRulesRepositoryImpl(
        skills: dependencies.skillsRepository,
        projects: ProjectsRepositoryImpl(
          database: dependencies.database,
          hub: dependencies.agentHub,
          queuedChats: dependencies.chatQueues,
        ),
      ),
  'Create chat skills repository': (dependencies) =>
      dependencies.chatSkillsRepository = ChatSkillsRepositoryImpl(database: dependencies.database),
  'Create run config repository': (dependencies) =>
      dependencies.runConfigRepository = RunConfigRepositoryImpl(database: dependencies.database),
  'Create code view repositories': (dependencies) => dependencies
    ..codeFilesRepository = CodeFilesRepositoryImpl(environment: dependencies.shellEnvironment)
    ..codeViewStateRepository = CodeViewStateRepositoryImpl(database: dependencies.database),
  // Reads nothing yet: the snippets are read by the first `load`.
  'Create snippets repository': (dependencies) async =>
      dependencies.snippetsRepository = SnippetsRepositoryImpl(
        bundle: rootBundle,
        folder: p.join((await getApplicationSupportDirectory()).path, 'snippets'),
      ),
  // Reads nothing: the notices are read when the licences are shown.
  'Register snippet licences': (_) => registerSnippetLicenses(),
  'Create code views': (dependencies) => dependencies.codeViews = CodeViewRegistry(
    files: dependencies.codeFilesRepository,
    state: dependencies.codeViewStateRepository,
    analysisFor: (root) =>
        DartAnalysisRepositoryImpl(root: root, environment: dependencies.shellEnvironment),
    snippets: dependencies.snippetsRepository,
  ),
  'Create chat fork repository': (dependencies) => dependencies.chatForkRepository =
      ChatForkRepositoryImpl(database: dependencies.database, hub: dependencies.agentHub),
  'Create chat export repository': (dependencies) =>
      dependencies.chatExportRepository = ChatExportRepositoryImpl(
        database: dependencies.database,
        hub: dependencies.agentHub,
        home: dependencies.shellEnvironment.variables['HOME'] ?? io.Platform.environment['HOME'],
      ),
  'Create chat drafts repository': (dependencies) =>
      dependencies.chatDraftsRepository = ChatDraftsRepositoryImpl(database: dependencies.database),
  'Create side chat repository': (dependencies) async {
    final repository = dependencies.sideChatRepository = SideChatRepositoryImpl(
      database: dependencies.database,
      hub: dependencies.agentHub,
      queuedChats: dependencies.chatQueues,
      forks: dependencies.chatForkRepository,
    );
    await repository.deleteLeftovers();
  },
  'Create agent sessions repository': (dependencies) => dependencies.agentSessionsRepository =
      AgentSessionsRepositoryImpl(database: dependencies.database, hub: dependencies.agentHub),
  // After the code views: a project with unsaved files is left alone.
  'Create turn restore repository': (dependencies) =>
      dependencies.turnRestoreRepository = TurnRestoreRepositoryImpl(
        database: dependencies.database,
        hub: dependencies.agentHub,
        git: GitCommand(environment: dependencies.shellEnvironment),
        snapshots: dependencies.gitSnapshots,
        unsavedFiles: dependencies.codeViews,
      ),
  // After the code views, like the restore: a commit takes the files as they are on the disk.
  'Create git repositories': (dependencies) {
    final operations = GitOperations(environment: dependencies.shellEnvironment);
    final git = GitCommand(environment: dependencies.shellEnvironment);
    final push = BranchPushRepositoryImpl(operations: operations);
    final home = dependencies.shellEnvironment.variables['HOME'] ?? io.Platform.environment['HOME'];
    final worktrees = GitWorktrees(
      operations: operations,
      folder: p.join(home ?? io.Directory.systemTemp.path, '.flarness', 'copies'),
    );
    dependencies
      ..gitOperations = operations
      ..gitChangesRepository = GitChangesRepositoryImpl(git: git)
      ..projectCopyRepository = ProjectCopyRepositoryImpl(
        database: dependencies.database,
        hub: dependencies.agentHub,
        git: git,
        operations: operations,
        worktrees: worktrees,
        flutter: (path) => flutterExecutableFor(path, which: dependencies.shellEnvironment.which),
        stopApp: dependencies.appRunRepository.stop,
        unsavedFiles: (projectId) => dependencies.codeViews.count(projectId: projectId),
      )
      ..projectCopyDeletionRepository = ProjectCopyDeletionRepositoryImpl(
        database: dependencies.database,
        hub: dependencies.agentHub,
        git: git,
        operations: operations,
        worktrees: worktrees,
        stopApp: dependencies.appRunRepository.stop,
        queuedChats: dependencies.chatQueues,
        runningCommands: () => dependencies.shellCommands.running,
      )
      ..projectCopyMergeRepository = ProjectCopyMergeRepositoryImpl(
        database: dependencies.database,
        hub: dependencies.agentHub,
        git: git,
        operations: operations,
        unsavedFiles: dependencies.codeViews,
      )
      ..branchPushRepository = push
      ..pullRequestRepository = PullRequestRepositoryImpl(
        operations: operations,
        push: push,
        hub: dependencies.agentHub,
      )
      ..pullRequestStatusRepository = PullRequestStatusRepositoryImpl(operations: operations)
      ..commitRepository = CommitRepositoryImpl(
        operations: operations,
        hub: dependencies.agentHub,
        unsavedFiles: dependencies.codeViews,
      );
  },
  // The SDK path, the Flutter version, the fvm version and the doctor report are read from the machine.
  'Create Flutter SDK repository': (dependencies) =>
      dependencies.flutterSdkRepository = FlutterSdkRepositoryImpl(
        which: dependencies.shellEnvironment.which,
        environment: dependencies.shellEnvironment.variables,
      ),
  'Create agent comments repository': (dependencies) => dependencies.agentCommentsRepository =
      AgentCommentsRepositoryImpl(hub: dependencies.agentHub, database: dependencies.database),
  // A server that cannot start leaves the app working without its tools (a hub notice says so).
  'App MCP server': (dependencies) async {
    final database = dependencies.database;
    final runs = dependencies.appRunRepository;
    final builtin = AssetBuiltinKnowledge(bundle: rootBundle);
    final catalog = ChatSkillCatalog(
      skills: dependencies.skillsRepository,
      chatSkills: dependencies.chatSkillsRepository,
    );
    final tokens = AppMcpTokens(database: database);
    final server = AppMcpServerImpl(
      tokens: tokens,
      tools: <AppMcpTool>[
        ListSkillsTool(catalog: catalog),
        LoadSkillTool(catalog: catalog, skills: dependencies.skillsRepository),
        ReadSkillFileTool(catalog: catalog, builtin: builtin),
        AppStatusTool(runs: runs),
        AppLogsTool(runs: runs),
        RuntimeErrorsTool(runs: runs),
        HotReloadTool(runs: runs),
        HotRestartTool(runs: runs),
        ScreenshotTool(
          runs: runs,
          projectRoot: (projectId) async => (await (database.select(
            database.projectsTable,
          )..where((project) => project.id.equals(projectId))).getSingleOrNull())?.path,
        ),
        ...handsTools(hands: dependencies.appHandsRepository, runs: runs),
        CommentOnChangeTool(comments: dependencies.agentCommentsRepository),
      ],
      instructions: appMcpInstructions,
    );
    await server.start();
    dependencies
      ..appMcpTokens = tokens
      ..appMcpServer = server;
  },
  // The status of the servers in Settings: the app's server is read, the others are probed.
  'Create MCP servers repository': (dependencies) {
    final probe = McpProbeImpl(environment: dependencies.shellEnvironment);
    dependencies
      ..mcpProbe = probe
      ..mcpServersRepository = McpServersRepositoryImpl(
        database: dependencies.database,
        appServer: dependencies.appMcpServer,
        probe: probe,
        flutter: () async => flutterExecutableFor(null, which: dependencies.shellEnvironment.which),
      );
  },
  'Create session context repository': (dependencies) =>
      dependencies.sessionContextRepository = SessionContextRepositoryImpl(
        database: dependencies.database,
        appServer: dependencies.appMcpServer,
        tokens: dependencies.appMcpTokens,
        skills: dependencies.skillsRepository,
        chatSkills: dependencies.chatSkillsRepository,
        mcpServers: dependencies.mcpServersRepository,
        environment: dependencies.shellEnvironment,
        promptSuggestions: () async => (await AppSettingsRepositoryImpl(
          database: dependencies.database,
        ).watch().first).promptSuggestions,
      ),
  'Create permission rules repository': (dependencies) =>
      dependencies.permissionRulesRepository = PermissionRulesRepositoryImpl(),
  // After the shell environment and the project rules repository: it runs `flutter` and `git` and
  // writes the rules.
  'Create project creation repository': (dependencies) =>
      dependencies.projectCreationRepository = ProjectCreationRepositoryImpl(
        database: dependencies.database,
        flutter: () async => flutterExecutableFor(null, which: dependencies.shellEnvironment.which),
        environment: dependencies.shellEnvironment,
        writeRules: dependencies.projectRulesRepository.writeBuiltinRules,
        loadAsset: rootBundle.loadString,
        dartVersion: () async => (await dependencies.flutterSdkRepository.sdkFor(null)).dartVersion,
        flutterVersion: () async => (await dependencies.flutterSdkRepository.sdkFor(null)).version,
      ),
  'Create project opening and trust repositories': (dependencies) => dependencies
    ..projectOpeningRepository = ProjectOpeningRepositoryImpl(database: dependencies.database)
    ..projectTrustRepository = ProjectTrustRepositoryImpl(database: dependencies.database),
};

/// What the steps above open, keyed by the exact step name. Steps that open nothing have none.
final Map<String, InitializationCloser> _initializationClosers = <String, InitializationCloser>{
  'Error log': (dependencies) => dependencies.closeErrorLog(),
  'Connect to database': (dependencies) => dependencies.database.close(),
  'Create app run repositories': (dependencies) async {
    await dependencies.widgetPickerRepository.dispose();
    await dependencies.appHandsRepository.dispose();
    await dependencies.appRunRepository.dispose();
    await dependencies.devicesRepository.dispose();
  },
  'Prepare turn snapshots': (dependencies) => dependencies.snapshotCleanup.dispose(),
  'Create git repositories': (dependencies) => dependencies.gitOperations.dispose(),
  'Create agent hub': (dependencies) => dependencies.agentHub.dispose(),
  'Follow custom agents': (dependencies) => dependencies.stopFollowingCustomAgents(),
  'Create agents repository': (dependencies) => dependencies.agentProbe.dispose(),
  'Create snippets repository': (dependencies) => dependencies.snippetsRepository.dispose(),
  'Create code views': (dependencies) => dependencies.codeViews.close(),
  'App MCP server': (dependencies) => dependencies.appMcpServer.close(),
  'Create MCP servers repository': (dependencies) async {
    await dependencies.mcpServersRepository.dispose();
    await dependencies.mcpProbe.dispose();
  },
};

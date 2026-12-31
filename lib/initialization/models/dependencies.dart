import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/app_mcp/app_mcp_server.dart';
import 'package:flutter_code_agent/_core/app_mcp/app_mcp_tokens.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/drop_zone/drop_zone.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/_core/notifications/system_notifications.dart';
import 'package:flutter_code_agent/_core/power/system_power.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/_core/telemetry/telemetry.dart';
import 'package:flutter_code_agent/_core/utils/error_util.dart';
import 'package:flutter_code_agent/_core/utils/url_opener.dart';
import 'package:flutter_code_agent/agent_sessions/data/agent_sessions_repository.dart';
import 'package:flutter_code_agent/agents/data/agent_options_catalog.dart';
import 'package:flutter_code_agent/agents/data/agent_probe.dart';
import 'package:flutter_code_agent/agents/data/agents_repository.dart';
import 'package:flutter_code_agent/app_hands/data/app_hands_repository.dart';
import 'package:flutter_code_agent/app_run/data/app_run_repository.dart';
import 'package:flutter_code_agent/app_run/data/devices_repository.dart';
import 'package:flutter_code_agent/app_run/data/run_config_repository.dart';
import 'package:flutter_code_agent/app_run/data/widget_picker_repository.dart';
import 'package:flutter_code_agent/branch_push/data/branch_push_repository.dart';
import 'package:flutter_code_agent/change_comments/data/agent_comments_repository.dart';
import 'package:flutter_code_agent/chat/controller/chat_queue_controller.dart';
import 'package:flutter_code_agent/chat_draft/data/chat_drafts_repository.dart';
import 'package:flutter_code_agent/chat_export/data/chat_export_repository.dart';
import 'package:flutter_code_agent/chat_fork/data/chat_fork_repository.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/data/code_files_repository.dart';
import 'package:flutter_code_agent/code_view/data/code_view_state_repository.dart';
import 'package:flutter_code_agent/commit_creation/data/commit_repository.dart';
import 'package:flutter_code_agent/external_editors/data/external_editors_repository.dart';
import 'package:flutter_code_agent/flutter_sdk/data/flutter_sdk_repository.dart';
import 'package:flutter_code_agent/git_changes/data/git_changes_repository.dart';
import 'package:flutter_code_agent/initialization/widget/dependencies_scope.dart';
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
import 'package:flutter_code_agent/pull_request/data/pull_request_repository.dart';
import 'package:flutter_code_agent/pull_request_status/data/pull_request_status_repository.dart';
import 'package:flutter_code_agent/session_context/data/session_context_repository.dart';
import 'package:flutter_code_agent/shell_command/controller/shell_command_registry.dart';
import 'package:flutter_code_agent/shell_command/data/shell_command_repository.dart';
import 'package:flutter_code_agent/side_chat/data/side_chat_repository.dart';
import 'package:flutter_code_agent/skills/data/chat_skills_repository.dart';
import 'package:flutter_code_agent/skills/data/skills_repository.dart';
import 'package:flutter_code_agent/snippets/data/snippets_repository.dart';
import 'package:flutter_code_agent/turn_files/data/git_snapshots.dart';
import 'package:flutter_code_agent/turn_files/data/snapshot_cleanup.dart';
import 'package:flutter_code_agent/turn_restore/data/turn_restore_repository.dart';

/// {@template dependencies}
/// Application dependencies.
/// {@endtemplate}
class Dependencies {
  /// {@macro dependencies}
  Dependencies();

  /// The state from the closest instance of this class.
  ///
  /// {@macro dependencies}
  factory Dependencies.of(BuildContext context) => DependenciesScope.of(context);

  /// Injest dependencies to the widgets tree.
  Widget inject({required Widget child, Key? key}) =>
      DependenciesScope(dependencies: this, key: key, child: child);

  /// The error log, the queue and the sender; `null` when `logs.sqlite` could not be opened (the
  /// app then works without the log on disk).
  TelemetryRuntime? telemetryRuntime;

  /// The link to Sentry; sends nothing without a DSN or while the user's switch is off.
  late final SentryGateway sentryGateway;

  /// What closes the error log, in order (the sender and `logs.sqlite`, then the Sentry gateway);
  /// filled by the "Error log" step.
  final List<Future<void> Function()> errorLogClosers = <Future<void> Function()>[];

  Future<void>? _errorLogClosed;

  /// Stops the sender, waits for the started records, disconnects and flushes the log, closes
  /// `logs.sqlite` and the Sentry gateway. Called from the disposal and from the quit path; the
  /// second call waits for the first and does nothing more.
  Future<void> closeErrorLog() => _errorLogClosed ??= () async {
    for (final close in errorLogClosers) {
      try {
        await close();
      } on Object catch (error) {
        // ErrorUtil is being disconnected: the console is all that is left.
        ErrorUtil.hub.console('Closing the error log failed: $error');
      }
    }
  }();

  /// Database
  late final AppDatabase database;

  /// Files dragged over the window; every chat's drop target listens.
  late final DropZone dropZone;

  /// Notifications of the operating system about chats.
  late final ISystemNotifications systemNotifications;

  /// The sleep of the computer.
  late final ISystemPower systemPower;

  /// The other editors of the computer.
  late final IExternalEditorsRepository externalEditorsRepository;

  /// Runs the commands the user starts from a message field.
  late final IShellCommandRepository shellCommandRepository;

  /// The commands of the chats; one that runs outlives its chat's widget.
  late final ShellCommandRegistry shellCommands;

  /// Login-shell environment for every child process (agents, `flutter`, `git`).
  late final ShellEnvironment shellEnvironment;

  /// Opens a web address in the default browser (a link in the UI, such as the community chat).
  late final UrlOpener openUrl;

  /// The settings (model, mode, …) the agents reported, kept between runs.
  late final IAgentOptionsCatalog agentOptionsCatalog;

  /// The snapshots every turn takes of its project, for taking the turn back.
  late final GitSnapshots gitSnapshots;

  /// Deletes the snapshots of deleted chats and old ones.
  late final SnapshotCleanup snapshotCleanup;

  /// Copies chats.
  late final IChatForkRepository chatForkRepository;

  /// Takes chats out of the app.
  late final IChatExportRepository chatExportRepository;

  /// The unsent messages of the chats.
  late final IChatDraftsRepository chatDraftsRepository;

  /// Copies of chats for a side question.
  late final ISideChatRepository sideChatRepository;

  /// What the agents say about the lines of the changes when they review them.
  late final IAgentCommentsRepository agentCommentsRepository;

  /// Finds the sessions agents keep, and makes chats of them.
  late final IAgentSessionsRepository agentSessionsRepository;

  /// Takes back what a chat did to the files of its project.
  late final ITurnRestoreRepository turnRestoreRepository;

  /// Runs the git commands the user starts; ends them when the app closes.
  late final GitOperations gitOperations;

  /// Reads the repositories of the projects.
  late final IGitChangesRepository gitChangesRepository;

  /// Commits the files the user chose.
  late final ICommitRepository commitRepository;

  /// Sends commits to a remote.
  late final IBranchPushRepository branchPushRepository;

  /// Gives chats copies of their projects to work in.
  late final IProjectCopyRepository projectCopyRepository;

  /// Deletes copies with the chats in them.
  late final IProjectCopyDeletionRepository projectCopyDeletionRepository;

  /// Brings the commits of a copy into its project.
  late final IProjectCopyMergeRepository projectCopyMergeRepository;

  /// Opens pull requests.
  late final IPullRequestRepository pullRequestRepository;

  /// Reads how the pull request of a branch goes.
  late final IPullRequestStatusRepository pullRequestStatusRepository;

  /// Agent processes and the runtime state of every chat.
  late final AgentHub agentHub;

  /// Stops feeding the built-in and custom agents into [agentHub]; called before the hub is
  /// disposed.
  late final Future<void> Function() stopFollowingCustomAgents;

  /// The message queues of the chats; a queue with messages outlives its chat's widget.
  late final ChatQueueRegistry chatQueues;

  /// Checks agents with a short ACP handshake; stopped when the app closes.
  late final IAgentProbe agentProbe;

  /// The agents, their state on this machine, and sign-in, sign-out and settings actions.
  late final IAgentsRepository agentsRepository;

  /// The devices the app can run on.
  late final IDevicesRepository devicesRepository;

  /// Runs of the projects' apps (`flutter run`).
  late final IAppRunRepository appRunRepository;

  /// The arguments each project adds to `flutter run`.
  late final IRunConfigRepository runConfigRepository;

  /// The files of the projects for the Code view.
  late final ICodeFilesRepository codeFilesRepository;

  /// The remembered Code view of each project.
  late final ICodeViewStateRepository codeViewStateRepository;

  /// The Code view of every project opened in this run, and the unsaved files app-wide.
  late final CodeViewRegistry codeViews;

  /// The snippets the editor offers: the built-in set and the user's file.
  late final ISnippetsRepository snippetsRepository;

  /// Picks a widget in a running app.
  late final IWidgetPickerRepository widgetPickerRepository;

  /// Sees and touches the running debug app of a project, for the agents.
  late final IAppHandsRepository appHandsRepository;

  /// Skills and rules: the built-in ones, the user's and the projects', and where they are on.
  late final ISkillsRepository skillsRepository;

  /// The built-in rules as files of a project (`docs/rules`, `AGENTS.md`, `CLAUDE.md`).
  late final IProjectRulesRepository projectRulesRepository;

  /// Which skills a single chat turns on or off against its project.
  late final IChatSkillsRepository chatSkillsRepository;

  /// Connects to MCP servers to show their status; stopped when the app closes.
  late final IMcpProbe mcpProbe;

  /// The MCP servers handed to agents: the built-in ones and the user's own.
  late final IMcpServersRepository mcpServersRepository;

  /// The permission rules saved in each project's `.claude/settings.local.json`.
  late final IPermissionRulesRepository permissionRulesRepository;

  /// The Flutter SDK, its version and `flutter doctor`.
  late final IFlutterSdkRepository flutterSdkRepository;

  /// Creates new Flutter projects.
  late final IProjectCreationRepository projectCreationRepository;

  /// Adds a folder to the projects; the creation controller adds a new project with it.
  late final IProjectOpeningRepository projectOpeningRepository;

  /// Whether agents may run a project's settings; the creation controller trusts a new project.
  late final IProjectTrustRepository projectTrustRepository;

  /// The bearer tokens that tie agents' requests to the app's MCP server to their chats.
  late final AppMcpTokens appMcpTokens;

  /// The app's own MCP server for the agents (`flutter_code_agent`).
  late final IAppMcpServer appMcpServer;

  /// The MCP servers, rules and skills every agent session of a chat starts with.
  late final ISessionContextRepository sessionContextRepository;

  @override
  String toString() => 'Dependencies{}';
}

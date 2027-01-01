import 'dart:io' as io;
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/constant/window_constants.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/error_text.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/app_zoom.dart';
import 'package:flutter_code_agent/agent_sessions/widgets/session_continuation_dialog.dart';
import 'package:flutter_code_agent/agents/controller/agents_controller.dart';
import 'package:flutter_code_agent/agents/models/agent_info.dart';
import 'package:flutter_code_agent/app_run/controller/devices_controller.dart';
import 'package:flutter_code_agent/app_run/controller/run_actions_controller.dart';
import 'package:flutter_code_agent/app_run/controller/run_config_controller.dart';
import 'package:flutter_code_agent/app_run/controller/run_controller.dart';
import 'package:flutter_code_agent/app_run/models/app_run_exceptions.dart';
import 'package:flutter_code_agent/app_run/models/device.dart';
import 'package:flutter_code_agent/app_run/models/log_entry.dart';
import 'package:flutter_code_agent/app_run/models/picked_widget.dart';
import 'package:flutter_code_agent/app_run/models/run_start_arguments.dart';
import 'package:flutter_code_agent/app_run/widgets/launch_config_texts.dart';
import 'package:flutter_code_agent/app_run/widgets/run_arguments_dialog.dart';
import 'package:flutter_code_agent/app_settings/controller/app_settings_controller.dart';
import 'package:flutter_code_agent/app_settings/models/app_settings.dart';
import 'package:flutter_code_agent/app_settings/widgets/app_settings_config_widget.dart';
import 'package:flutter_code_agent/change_comments/controller/agent_comments_controller.dart';
import 'package:flutter_code_agent/change_comments/widgets/controllers/change_comments_draft.dart';
import 'package:flutter_code_agent/chat/models/answer_link.dart';
import 'package:flutter_code_agent/chat_export/controller/chat_export_controller.dart';
import 'package:flutter_code_agent/chat_export/data/chat_export_repository.dart';
import 'package:flutter_code_agent/chat_fork/controller/chat_fork_controller.dart';
import 'package:flutter_code_agent/chat_notifications/widgets/chat_notifications_listener.dart';
import 'package:flutter_code_agent/chat_search/widgets/chat_search_dialog.dart';
import 'package:flutter_code_agent/chat_unread/controller/chat_unread_controller.dart';
import 'package:flutter_code_agent/chat_unread/data/chat_unread_repository.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/models/code_view_state.dart';
import 'package:flutter_code_agent/code_view/widgets/code_quick_open.dart';
import 'package:flutter_code_agent/commit_creation/controller/commit_controller.dart';
import 'package:flutter_code_agent/external_editors/controller/external_editors_controller.dart';
import 'package:flutter_code_agent/file_mention/data/project_files_repository.dart';
import 'package:flutter_code_agent/git_changes/controller/git_changes_controller.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/keep_awake/controller/keep_awake_controller.dart';
import 'package:flutter_code_agent/keep_awake/data/keep_awake_repository.dart';
import 'package:flutter_code_agent/project_copy/controller/project_copy_controller.dart';
import 'package:flutter_code_agent/project_copy/models/chat_place.dart';
import 'package:flutter_code_agent/project_copy/models/project_copy_exception.dart';
import 'package:flutter_code_agent/project_copy_deletion/widgets/copy_deletion_dialog.dart';
import 'package:flutter_code_agent/project_creation/controller/project_creation_controller.dart';
import 'package:flutter_code_agent/project_creation/widgets/add_member_dialog.dart';
import 'package:flutter_code_agent/project_creation/widgets/new_project_dialog.dart';
import 'package:flutter_code_agent/project_opening/controller/project_opening_controller.dart';
import 'package:flutter_code_agent/project_opening/data/project_opening_repository.dart';
import 'package:flutter_code_agent/project_rules/controller/project_rules_controller.dart';
import 'package:flutter_code_agent/project_rules/models/project_rule.dart';
import 'package:flutter_code_agent/project_rules/widgets/project_rules_dialog.dart';
import 'package:flutter_code_agent/projects/controller/project_removal_controller.dart';
import 'package:flutter_code_agent/projects/controller/projects_controller.dart';
import 'package:flutter_code_agent/projects/data/projects_repository.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_code_agent/pull_request_status/controller/check_fix_controller.dart';
import 'package:flutter_code_agent/pull_request_status/controller/pull_request_status_controller.dart';
import 'package:flutter_code_agent/session_creation/controller/session_creation_controller.dart';
import 'package:flutter_code_agent/session_creation/data/session_creation_repository.dart';
import 'package:flutter_code_agent/sessions/controller/chat_actions_controller.dart';
import 'package:flutter_code_agent/sessions/controller/sessions_controller.dart';
import 'package:flutter_code_agent/sessions/data/sessions_repository.dart';
import 'package:flutter_code_agent/sessions/models/chat_session.dart';
import 'package:flutter_code_agent/sessions/models/terminal_command.dart';
import 'package:flutter_code_agent/side_chat/controller/side_chat_controller.dart';
import 'package:flutter_code_agent/skills/controller/skill_library_controller.dart';
import 'package:flutter_code_agent/workspace/controller/project_files_controller.dart';
import 'package:flutter_code_agent/workspace/models/workspace_layout.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/pending_chat_draft.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_data_controller.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_git_link.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_pull_request_link.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_run_link.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_sidebar_footer.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_sidebar_order.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Gives the workspace widgets access to [WorkspaceConfigWidgetState].
class WorkspaceConfigInhWidget extends InheritedWidget {
  const WorkspaceConfigInhWidget({super.key, required this.state, required super.child});

  final WorkspaceConfigWidgetState state;

  static WorkspaceConfigWidgetState of(BuildContext context) {
    final widget = context
        .getElementForInheritedWidgetOfExactType<WorkspaceConfigInhWidget>()
        ?.widget;
    assert(widget != null, 'WorkspaceConfigInhWidget was not found in element tree');
    return (widget! as WorkspaceConfigInhWidget).state;
  }

  @override
  bool updateShouldNotify(WorkspaceConfigInhWidget oldWidget) => false;
}

/// {@template workspace_config_widget}
/// Owns the sidebar controllers and the selection, and wires them: an opened
/// project becomes selected, a created chat becomes selected.
/// {@endtemplate}
class WorkspaceConfigWidget extends StatefulWidget {
  /// {@macro workspace_config_widget}
  const WorkspaceConfigWidget({super.key});

  @override
  State<WorkspaceConfigWidget> createState() => WorkspaceConfigWidgetState();
}

class WorkspaceConfigWidgetState extends State<WorkspaceConfigWidget> {
  late final ProjectsController projectsController;
  late final ProjectOpeningController projectOpeningController;

  /// The creation of a new project. It lives as long as the window, so closing the dialog does not
  /// stop a creation.
  late final ProjectCreationController projectCreation;
  late final ProjectRemovalController projectRemovalController;
  late final SessionsController sessionsController;

  /// Renames and deletes chats from the sidebar.
  late final ChatActionsController chatActionsController;

  late final AppLifecycleListener _lifecycle;

  /// Takes a chat out of the app as Markdown.
  late final ChatExportController chatExportController;

  /// Knows which chats have news.
  late final ChatUnreadController chatUnreadController;

  /// Keeps the computer awake while an agent works.
  late final KeepAwakeController keepAwakeController;

  /// Opens projects in the other editors of the computer.
  late final ExternalEditorsController externalEditorsController;

  /// Copies a chat; the copy opens.
  late final ChatForkController chatForkController;

  /// The side questions that are open over their chats.
  late final SideChatController sideChatController;

  /// Offers the app's rules to projects without `docs/rules`.
  late final ProjectRulesController projectRulesController;

  /// The projects known to have no `docs/rules` (the Rules section offers them).
  final ValueNotifier<Set<int>> projectsWithoutRules = ValueNotifier<Set<int>>(const <int>{});

  /// The project whose rules were last checked on selection, so a project is checked once.
  int? _rulesCheckedFor;

  /// A project the user asked to add the rules to (the Rules button): its offer shows even when
  /// it is not the selected one.
  int? _rulesAskedFor;

  /// Whether the rules dialog is open.
  bool _rulesDialogOpen = false;

  /// The agents and where they stand: the sidebar names the agent of a chat after them.
  late final AgentsController agentsController;
  late final SessionCreationController sessionCreationController;
  late final DevicesController devicesController;
  late final RunController runController;
  late final RunActionsController runActionsController;

  /// Saves the run arguments the user edits in the dialog of the device menu.
  late final RunConfigController runConfigController;

  /// The skills of the selected project, for the chats (the 🧩 chip, the `/` menu, the skill lines).
  /// The Skills screen has a library of its own.
  late final SkillLibraryController skillLibraryController;

  /// The files of the selected project for the Code view's ⌘P.
  late final ProjectFilesController projectFilesController;

  final WorkspaceDataController dataController = WorkspaceDataController();

  /// The repository of the selected project, and the commit the user started from Changes.
  late final GitChangesController gitChangesController;
  late final CommitController commitController;

  /// The pull request of the branch, and the request to fix one of its checks.
  late final PullRequestStatusController pullRequestStatusController;
  late final CheckFixController checkFixController;

  /// Makes copies of projects for chats that have not started.
  late final ProjectCopyController projectCopyController;

  /// Ties the repository to the window, and keeps the commits being prepared.
  late final WorkspaceGitLink gitLink;

  /// Keeps the pull request fresh.
  late final WorkspacePullRequestLink pullRequestLink;

  /// What the user said about the changes of every chat and did not send yet.
  final ChangeCommentsDrafts changeComments = ChangeCommentsDrafts();

  /// Brings what the agents say when they review.
  late final AgentCommentsController agentCommentsController;

  /// The run of the selected project and its ties to the selected chat.
  late final WorkspaceRunLink runLink;

  /// The text for the chat that is being created (see [createChat]).
  late final PendingChatDraft _draft = PendingChatDraft(data: dataController);

  /// Whether the run or the devices are made up. Everything that shows it (the Run tab, the title
  /// bar, the `@` menu) says so. The widget picker is never made up: it talks to the app's
  /// inspector.
  late final bool runIsPreview;

  /// Asks the user for a folder; the argument is the text of the confirm button. Tests replace it,
  /// because the native picker cannot be driven from a widget test.
  @visibleForTesting
  Future<String?> Function(String confirmButtonText) pickFolder = (confirmButtonText) =>
      getDirectoryPath(confirmButtonText: confirmButtonText);

  /// Asks where to save a file; `null` when the user cancels. Tests replace it, as [pickFolder].
  @visibleForTesting
  Future<String?> Function(String suggestedName) pickSavePath = (suggestedName) async =>
      (await getSaveLocation(suggestedName: suggestedName))?.path;

  /// Asks for the folder a new project goes into; `null` when the user cancels.
  Future<String?> pickNewProjectParent() =>
      pickFolder(Localization.of(context).newProjectPickFolder);

  /// Whether the New project or Add to project dialog is open.
  bool _newProjectOpen = false;

  /// The window-level settings (panels, theme, language).
  late final AppSettingsController settingsController = AppSettingsConfigInhWidget.of(context)
      .controller;

  @override
  void initState() {
    super.initState();
    final dependencies = Dependencies.of(context);
    final projectsRepository = ProjectsRepositoryImpl(
      database: dependencies.database,
      hub: dependencies.agentHub,
      queuedChats: dependencies.chatQueues,
    );
    projectsController = ProjectsController(repository: projectsRepository)..watch();
    projectRemovalController = ProjectRemovalController(repository: projectsRepository)
      ..addListener(_onProjectRemoved);
    projectOpeningController = ProjectOpeningController(
      repository: ProjectOpeningRepositoryImpl(database: dependencies.database),
    )..addListener(_onProjectOpened);
    projectCreation = ProjectCreationController(
      repository: dependencies.projectCreationRepository,
      projectOpening: dependencies.projectOpeningRepository,
      projectTrust: dependencies.projectTrustRepository,
      projectRules: dependencies.projectRulesRepository,
    )..addListener(_onProjectCreation);
    sessionsController = SessionsController(
      repository: SessionsRepositoryImpl(
        database: dependencies.database,
        hub: dependencies.agentHub,
        queuedChats: dependencies.chatQueues,
      ),
    );
    chatActionsController = ChatActionsController(
      repository: SessionsRepositoryImpl(
        database: dependencies.database,
        hub: dependencies.agentHub,
        queuedChats: dependencies.chatQueues,
      ),
    )..addListener(_onChatAction);
    chatExportController = ChatExportController(repository: dependencies.chatExportRepository)
      ..addListener(_onChatExport);
    _lifecycle = AppLifecycleListener(onStateChange: _followAppState);
    chatUnreadController = ChatUnreadController(
      repository: ChatUnreadRepositoryImpl(
        database: dependencies.database,
        statusChanges: dependencies.agentHub.statusChanges,
        notifications: dependencies.systemNotifications,
      ),
    )..watch();
    externalEditorsController =
        ExternalEditorsController(repository: dependencies.externalEditorsRepository)
          ..addListener(_onExternalEditors)
          ..load();
    keepAwakeController = KeepAwakeController(
      repository: KeepAwakeRepositoryImpl(
        statusChanges: dependencies.agentHub.statusChanges,
        isWaiting: dependencies.chatQueues.isWaiting,
        power: dependencies.systemPower,
      ),
    )..watch();
    chatForkController = ChatForkController(repository: dependencies.chatForkRepository)
      ..addListener(_onChatFork);
    sideChatController = SideChatController(repository: dependencies.sideChatRepository)
      ..addListener(_onSideChat);
    projectRulesController = ProjectRulesController(repository: dependencies.projectRulesRepository)
      ..addListener(_onProjectRules);
    agentsController = AgentsController(repository: dependencies.agentsRepository)..watch();
    sessionCreationController = SessionCreationController(
      repository: SessionCreationRepositoryImpl(database: dependencies.database),
    )..addListener(_onSessionCreated);
    sessionsController.watchAll();
    agentCommentsController =
        AgentCommentsController(repository: dependencies.agentCommentsRepository)
          ..addListener(_onAgentComment)
          ..watch();
    runIsPreview =
        dependencies.appRunRepository.isPreview || dependencies.devicesRepository.isPreview;
    devicesController = DevicesController(repository: dependencies.devicesRepository)..watch();
    runController = RunController(
      repository: dependencies.appRunRepository,
      configRepository: dependencies.runConfigRepository,
    );
    runConfigController = RunConfigController(repository: dependencies.runConfigRepository);
    runActionsController = RunActionsController(
      runRepository: dependencies.appRunRepository,
      pickerRepository: dependencies.widgetPickerRepository,
    )..addListener(_onRunAction);
    runLink = WorkspaceRunLink(
      data: dataController,
      run: runController,
      actions: runActionsController,
      reloadAfterTurn: () => settingsController.settings.reloadAfterTurn,
      selectedDevice: () => selectedDevice,
      isPreview: runIsPreview,
    );
    gitChangesController = GitChangesController(repository: dependencies.gitChangesRepository);
    commitController = CommitController(repository: dependencies.commitRepository);
    projectCopyController = ProjectCopyController(repository: dependencies.projectCopyRepository);
    gitLink = WorkspaceGitLink(
      data: dataController,
      changes: gitChangesController,
      commit: commitController,
      projects: projectsController,
      savedFiles: dependencies.codeViews,
      projectRoot: () => selectedProject?.path,
    );
    pullRequestStatusController = PullRequestStatusController(
      repository: dependencies.pullRequestStatusRepository,
    );
    checkFixController = CheckFixController(repository: dependencies.pullRequestStatusRepository)
      ..addListener(_onCheckFix);
    pullRequestLink = WorkspacePullRequestLink(
      changes: gitChangesController,
      status: pullRequestStatusController,
    );
    skillLibraryController = SkillLibraryController(repository: dependencies.skillsRepository);
    projectFilesController = ProjectFilesController(
      repository: ProjectFilesRepositoryImpl(environment: dependencies.shellEnvironment),
    );
    // First: what follows the selected project then follows the right one.
    sessionsController.addListener(_followMovedChat);
    projectsController
      ..addListener(_followMovedChat)
      ..addListener(_dropRemovedCopies)
      ..addListener(_followCodeWorkspace)
      ..addListener(_followSkills)
      ..addListener(_followRules);
    devicesController.addListener(_chooseDefaultDevice);
    runController.addListener(_chooseDefaultDevice);
    dataController
      ..addListener(_followOpenChat)
      ..addListener(_followMovedChat)
      ..addListener(_followCodeWorkspace)
      ..addListener(_followSelectedProject)
      ..addListener(_followSkills)
      ..addListener(_followRules)
      ..addListener(_draft.onSelectionChanged)
      ..chatHandle.addListener(_draft.onHandleChanged)
      ..chatHandle.addListener(_giveWaitingRequest);
    _followCodeWorkspace();
    _followSelectedProject();
    _followSkills();
    _followRules();
    settingsController
      ..addListener(_followClosingLabels)
      ..addListener(_followKeepAwake);
    _followKeepAwake();
    _followClosingLabels();
    dependencies.codeViews
      ..formatOnSave = (() => settingsController.settings.formatOnSave)
      ..builtinSnippets = () => settingsController.settings.flutterSnippets;
  }

  void _followClosingLabels() => Dependencies.of(context).codeViews.closingLabels.value =
      settingsController.settings.closingLabels;

  void _onAgentComment() {
    if (agentCommentsController.state case AgentComments$CompletedState(:final comment)) {
      changeComments.of(comment.sessionId).addOfAgent(comment.comment);
    }
  }

  /// The log took a while: the request goes only into the chat it was made for.
  void _onCheckFix() {
    if (checkFixController.state case CheckFix$CompletedState(:final sessionId, :final request)) {
      _waitingRequests[sessionId] = request;
      _giveWaitingRequest();
    }
  }

  /// Requests that were written while another chat was open, by the chat they are for.
  final Map<int, String> _waitingRequests = <int, String>{};

  void _giveWaitingRequest() {
    final chat = dataController.chatHandle.value;
    if (_waitingRequests.remove(chat?.sessionId) case final request?) chat!.insertDraft(request);
  }

  @override
  void dispose() {
    settingsController
      ..removeListener(_followClosingLabels)
      ..removeListener(_followKeepAwake);
    runLink.dispose();
    gitLink.dispose();
    pullRequestLink.dispose();
    pullRequestStatusController.dispose();
    checkFixController.dispose();
    agentCommentsController.dispose();
    changeComments.dispose();
    gitChangesController.dispose();
    commitController.dispose();
    projectCopyController.dispose();
    sessionsController.removeListener(_followMovedChat);
    projectsController
      ..removeListener(_followMovedChat)
      ..removeListener(_dropRemovedCopies)
      ..removeListener(_followCodeWorkspace)
      ..removeListener(_followSkills)
      ..removeListener(_followRules);
    dataController
      ..removeListener(_followOpenChat)
      ..removeListener(_followMovedChat)
      ..removeListener(_followCodeWorkspace)
      ..removeListener(_followSelectedProject)
      ..removeListener(_followSkills)
      ..removeListener(_followRules)
      ..removeListener(_draft.onSelectionChanged)
      ..chatHandle.removeListener(_draft.onHandleChanged)
      ..chatHandle.removeListener(_giveWaitingRequest)
      ..dispose();
    devicesController.removeListener(_chooseDefaultDevice);
    runController.removeListener(_chooseDefaultDevice);
    runActionsController
      ..removeListener(_onRunAction)
      ..dispose();
    runController.dispose();
    runConfigController.dispose();
    skillLibraryController.dispose();
    devicesController.dispose();
    projectCreation
      ..removeListener(_onProjectCreation)
      ..dispose();
    projectOpeningController
      ..removeListener(_onProjectOpened)
      ..dispose();
    sessionCreationController
      ..removeListener(_onSessionCreated)
      ..dispose();
    projectRemovalController
      ..removeListener(_onProjectRemoved)
      ..dispose();
    chatActionsController
      ..removeListener(_onChatAction)
      ..dispose();
    _lifecycle.dispose();
    chatUnreadController.dispose();
    keepAwakeController.dispose();
    externalEditorsController
      ..removeListener(_onExternalEditors)
      ..dispose();
    chatExportController
      ..removeListener(_onChatExport)
      ..dispose();
    chatForkController
      ..removeListener(_onChatFork)
      ..dispose();
    sideChatController
      ..removeListener(_onSideChat)
      ..dispose();
    projectRulesController
      ..removeListener(_onProjectRules)
      ..dispose();
    projectsWithoutRules.dispose();
    projectsController.dispose();
    sessionsController.dispose();
    agentsController.dispose();
    super.dispose();
  }

  /// The add of a member that ended (also a failed one: a member whose analyze failed stays) is
  /// read into the Run tab of its project when that project is followed, so a new app is in the
  /// App chip without the Run menu being opened.
  void _onProjectCreation() {
    final state = projectCreation.state;
    final member = switch (state) {
      ProjectCreation$CompletedState(:final member) ||
      ProjectCreation$FailedState(:final member) => member,
      _ => null,
    };
    if (member == null || identical(state, _handledCreation)) return;
    _handledCreation = state;
    if (runController.state.projectId == member.projectId) runController.refreshConfigs().ignore();
  }

  /// The last finished add [_onProjectCreation] dealt with, so one result is not taken twice.
  ProjectCreationState? _handledCreation;

  /// The chats of all projects; empty while they load.
  List<ChatSession> get _chats => switch (sessionsController.state) {
    Sessions$CompletedState(:final sessions) => sessions,
    _ => const <ChatSession>[],
  };

  void _followKeepAwake() =>
      keepAwakeController.setWanted(isWanted: settingsController.settings.keepAwake);

  /// A chat behind the Skills or Settings screen is not looked at.
  void _followAppState(AppLifecycleState state) => chatUnreadController.setInFront(
    isInFront: state == AppLifecycleState.resumed,
    showBadge: settingsController.settings.notifications,
  );

  void _followOpenChat() => chatUnreadController.look(
    dataController.view == WorkspaceView.chat ? dataController.sessionId : null,
  );

  /// The open chat went into a copy of its project, or back: the window goes with it.
  void _followMovedChat() {
    final sessionId = dataController.sessionId;
    if (sessionId == null) return;
    final chat = _chats.where((chat) => chat.id == sessionId).firstOrNull;
    if (chat == null || chat.projectId == dataController.projectId) return;
    if (projectsController.find(chat.projectId) != null) {
      dataController.moveSelection(chat.projectId);
    }
  }

  /// The copies there were at the last change of the projects.
  Set<int> _copies = const <int>{};

  /// The files of a copy that is gone are closed.
  void _dropRemovedCopies() {
    if (projectsController.state case Projects$CompletedState(:final copies)) {
      final ids = <int>{for (final copy in copies) copy.id};
      final codeViews = Dependencies.of(context).codeViews;
      _copies.difference(ids).forEach(codeViews.discard);
      _copies = ids;
    }
  }

  /// Where chat [sessionId] works, whose project or copy is [project].
  ChatPlace placeOf(int sessionId, Project project) {
    final state = projectCopyController.state;
    final note = state.notes[sessionId];
    final isKnown =
        gitChangesController.isFor(project.path) &&
        gitChangesController.state is GitChanges$CompletedState;
    final changes = isKnown ? gitChangesController.changes : null;
    final isGone = project.isCopy && isKnown && changes == null;
    return ChatPlace(
      isCopy: project.isCopy,
      isGone: isGone,
      branch: isKnown && !isGone ? changes?.branch : project.branch,
      work: state.working[sessionId],
      uncommitted: changes?.files.length ?? 0,
      noCopy: switch (changes) {
        _ when !isKnown => null,
        null => NoCopyReason.noGit,
        GitChanges(head: null) => NoCopyReason.noCommit,
        _ => null,
      },
      error: note?.error,
      warning: note?.warning,
    );
  }

  /// Puts chat [sessionId] into a copy of its project, or back into the project.
  void moveChat(int sessionId, {required bool toCopy}) =>
      toCopy ? projectCopyController.make(sessionId) : projectCopyController.leave(sessionId);

  /// Names the branch of [project] by the first [message] of its chat, if it is a copy.
  Future<void> nameBranch(Project project, String message) async {
    if (!project.isCopy) return;
    await projectCopyController.nameBranch(project.id, message);
    if (mounted) gitLink.refresh();
  }

  /// The branch the open copy is on, also when its agent has changed it; `null` in a project.
  String? get copyBranch {
    final project = selectedProject;
    final sessionId = dataController.sessionId;
    return project == null || !project.isCopy || sessionId == null
        ? null
        : placeOf(sessionId, project).branch;
  }

  /// The run and its logs follow the selected project.
  void _followSelectedProject() {
    final id = dataController.projectId;
    if (id != null) runController.watch(id);
  }

  /// The Code view follows the selected project: it is made here, not while building.
  void _followCodeWorkspace() {
    final project = selectedProject;
    final left = _codeWorkspace;
    _codeWorkspace = project == null
        ? null
        : Dependencies.of(context).codeViews
              .workspaceFor(projectId: project.id, root: project.path);
    // The mode first: a project left in Code and selected from Chat must not wake its analysis.
    _carryCodeMode();
    if (!identical(left, _codeWorkspace)) left?.selected = false;
    _codeWorkspace?.selected = true;
  }

  /// The skills follow the selected project. They wait for the project list, since the folder of
  /// the project belongs to its skills; without a project (or with one that is gone) nothing new
  /// is followed.
  void _followSkills() {
    final project = selectedProject;
    if (project != null) {
      skillLibraryController.watch(projectId: project.id, projectRoot: project.path);
    }
  }

  /// The devices known right now; empty while they load or when they cannot be listed.
  List<Device> get _devices => switch (devicesController.state) {
    Devices$CompletedState(:final devices) => devices,
    _ => const <Device>[],
  };

  /// The device chosen for the selected project, if it is in the list.
  Device? get selectedDevice {
    final id = runController.state.selectedDeviceId;
    return id == null ? null : _devices.where((device) => device.id == id).firstOrNull;
  }

  /// The chosen device as it was the last time it was in the list: when it leaves the list it may
  /// be because the emulator behind it has booted, and that is told by its `emulatorId`.
  Device? _lastSelected;

  /// Chooses [deviceId] for the next start; an emulator that is not running yet is booted.
  void chooseDevice(String deviceId) {
    runController.choose(deviceId: deviceId);
    devicesController.launch(deviceId);
  }

  /// Opens the run arguments (flavor, defines, own flags) of the selected project; nothing happens
  /// without one.
  void editRunArguments() {
    final projectId = dataController.projectId;
    if (projectId == null) return;
    RunArgumentsDialog.show(
      context,
      projectId: projectId,
      arguments: runController.state.arguments,
      appFolder: runController.state.appFolder,
      controller: runConfigController,
    );
  }

  /// Opens Settings → Flutter (the Run tab links there when there is no Flutter SDK).
  void openFlutterSettings() => dataController.openView(WorkspaceView.settings, section: 'flutter');

  /// Keeps the chosen device in step with the devices that exist, for the selected project:
  ///
  /// - none chosen: the first running device, so every way to start the app (the Run tab, the title
  ///   bar) sees a device whether or not the Run tab was ever opened;
  /// - the chosen device is gone from the list it was in: if it was an emulator that has booted,
  ///   the running device of the same emulator; otherwise the first running device, or none.
  ///
  /// A device the user chose that is still in the list is never replaced, and neither is one that
  /// was never in the list: a run configuration names its device (`web-server`) whether or not it
  /// is connected, and the Run tab says it is not available instead of switching to another one.
  /// Nothing changes while the devices are not known (loading, or an error).
  void _chooseDefaultDevice() {
    final run = runController.state;
    if (run.projectId == null) return;
    if (devicesController.state is! Devices$CompletedState) return;
    final devices = _devices;
    final chosenId = run.selectedDeviceId;
    final chosen = chosenId == null ? null : devices.where((d) => d.id == chosenId).firstOrNull;
    if (chosen != null) {
      _lastSelected = chosen;
      return;
    }
    final seen = _lastSelected != null && _lastSelected!.id == chosenId;
    if (chosenId != null && !seen) return;

    final booted = seen ? _runningOf(devices, _lastSelected!.emulatorId) : null;
    final next = booted ?? devices.where((d) => d.kind == DeviceKind.running).firstOrNull;
    _lastSelected = null;
    if (next != null) {
      runController.choose(deviceId: next.id);
    } else if (chosenId != null) {
      runController.clearDevice();
    }
  }

  static Device? _runningOf(List<Device> devices, String? emulatorId) => emulatorId == null
      ? null
      : devices
            .where((d) => d.kind == DeviceKind.running && d.emulatorId == emulatorId)
            .firstOrNull;

  /// A screenshot goes into the draft (and the `@` menu) as soon as it is ready. The picked widget
  /// is not an action result: the picker keeps it, per project (see `RunActionsController.pick`).
  void _onRunAction() {
    final state = runActionsController.state;
    if (state case RunActions$ErrorState(:final error)) {
      // A start the app refused (an unsupported configuration, an unreadable `launch.json`, a
      // monorepo without an app) says why; the other failures are in the run's logs.
      if (!identical(state, _handledError) && mounted) {
        final localization = Localization.of(context);
        final message = switch (error) {
          final RunConfigNotStartable refusal => localization.runRefusedText(refusal),
          RunNoAppException() => localization.runNoApps,
          _ => null,
        };
        if (message != null) _showMessage(message);
      }
      _handledError = state;
      return;
    }
    if (state is! RunActions$CompletedState || identical(state, _handledAction)) return;
    _handledAction = state;
    if (state case RunActions$CompletedState(:final screenshot?, :final projectId?)) {
      if (!runLink.addScreenshot(projectId, screenshot) && mounted) {
        _showMessage(Localization.of(context).noChatForScreenshot);
      }
    }
  }

  /// The last finished action that was dealt with, so one result is not taken twice.
  RunActions$CompletedState? _handledAction;

  /// The last failed action that was dealt with.
  RunActions$ErrorState? _handledError;

  /// The selected project, or the copy the open chat works in, with its latest data (trust changes,
  /// renames).
  Project? get selectedProject {
    final id = dataController.projectId;
    return id == null ? null : projectsController.find(id);
  }

  /// The project whose chat or code the window showed last.
  int? _codeProjectId;

  /// Chat, Both or Code follows the user to another project: the new one opens in the mode the last
  /// one was in, whatever it was left in itself.
  void _carryCodeMode() {
    final projectId = dataController.projectId;
    if (projectId == _codeProjectId) return;
    final previous = _codeProjectId == null
        ? null
        : Dependencies.of(context).codeViews.existing(_codeProjectId!);
    _codeProjectId = projectId;
    final mode = previous?.tabs.mode;
    if (mode != null) codeWorkspace?.tabs.setMode(mode);
  }

  /// The sidebar's project name was pressed: its group opens and it is selected; unless only the
  /// code is shown, its newest chat opens, which may work in a copy; one put away stays there.
  void selectProjectFromSidebar(int projectId) {
    if (dataController.collapsedProjects.contains(projectId)) {
      dataController.toggleCollapsed(projectId);
    }
    final selected = dataController.projectId;
    if (selected != null && projectsController.projectOf(selected) == projectId) return;
    dataController.selectProject(projectId);
    if (codeWorkspace?.tabs.mode == CodeViewMode.code) return;
    final newest =
        (_chats
                .where(
                  (chat) =>
                      !chat.isArchived && projectsController.projectOf(chat.projectId) == projectId,
                )
                .toList()
              ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)))
            .firstOrNull;
    if (newest != null) dataController.selectSession(newest.id);
  }

  CodeWorkspace? _codeWorkspace;

  /// The Code view of the selected project; `null` without one.
  CodeWorkspace? get codeWorkspace => _codeWorkspace;

  /// Picks a folder and opens it as a project.
  Future<void> pickAndOpenProject() async {
    final path = await getDirectoryPath(confirmButtonText: Localization.of(context).openProject);
    if (path != null) projectOpeningController.open(path);
  }

  /// Shows the New project dialog; does nothing while it is already open.
  Future<void> openNewProject() async {
    if (_newProjectOpen) return;
    _newProjectOpen = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        // The dialog's route is not below this widget, so it gets the scope handed over.
        builder: (_) => WorkspaceConfigInhWidget(state: this, child: const NewProjectDialog()),
      );
    } finally {
      _newProjectOpen = false;
    }
  }

  /// Shows the Add to project dialog for the monorepo [project]; does nothing while a New project
  /// or Add to project dialog is already open.
  Future<void> openAddMember(Project project) async {
    if (_newProjectOpen) return;
    _newProjectOpen = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        // The dialog's route is not below this widget, so it gets the scope handed over.
        builder: (_) => WorkspaceConfigInhWidget(
          state: this,
          child: AddMemberDialog(project: project),
        ),
      );
    } finally {
      _newProjectOpen = false;
    }
  }

  /// Whether the project at [path] is a monorepo (a failed look counts as no).
  Future<bool> isMonorepo(String path) async {
    try {
      return await projectsController.isMonorepo(path);
    } on Object {
      return false;
    }
  }

  /// Draws everything in the window larger by [steps], smaller when negative.
  void zoomBy(int steps) {
    final limit = AppZoom.limitOf(context);
    settingsController.update(
      (settings) => settings.copyWith(zoom: settings.zoomBy(steps, limit: limit)),
    );
  }

  /// Draws the window in its usual size.
  void resetZoom() => settingsController.update((settings) => settings.copyWith(zoom: 1));

  /// Shows or hides the sidebar and remembers the choice.
  void toggleSidebar() => settingsController.update(
    (current) => current.copyWith(sidebarVisible: !current.sidebarVisible),
  );

  /// Shows or hides the right pane and remembers the choice.
  ///
  /// While the user has not chosen, [layoutFor] decides whether the pane is open, so the first
  /// toggle changes what is seen.
  void toggleRightPane({required double windowWidth}) {
    final visible = layoutFor(windowWidth).rightPaneVisible;
    settingsController.update(
      (current) => current.copyWith(rightPaneVisible: !(current.rightPaneVisible ?? visible)),
    );
  }

  /// The panes a window [windowWidth] wide shows now.
  WorkspaceLayout layoutFor(double windowWidth) {
    final settings = settingsController.settings;
    final tabs = codeWorkspace?.tabs;
    return WorkspaceLayout.of(
      available: windowWidth - (settings.sidebarVisible ? kSidebarWidth + 1 : 0),
      mode: tabs?.mode ?? CodeViewMode.chat,
      explorerWidth: tabs?.explorerWidth ?? 0,
      rightPaneVisible: settings.rightPaneVisible,
      wide: windowWidth >= kWideWindowWidth,
    );
  }

  /// Shows the chat, the code or both; does nothing without a project or on another screen.
  void setCodeMode(CodeViewMode mode) {
    if (dataController.view == WorkspaceView.chat) codeWorkspace?.tabs.setMode(mode);
  }

  /// Remembers the chat's width beside the code.
  void setChatPaneWidth(double width) => settingsController.update(
    (current) => current.copyWith(chatPaneWidth: math.max(width, AppSettings.minChatPaneWidth)),
  );

  /// Remembers the right pane width, kept within the allowed range.
  void setRightPaneWidth(double width) => settingsController.update(
    (current) => current.copyWith(
      rightPaneWidth: width.clamp(AppSettings.minRightPaneWidth, AppSettings.maxRightPaneWidth),
    ),
  );

  /// Shows the edit of [path]: opens the right pane if it is hidden, switches it to the Changes
  /// tab and selects the file there.
  void openChange(String path) {
    if (!layoutFor(MediaQuery.sizeOf(context).width).rightPaneVisible) {
      settingsController.update((current) => current.copyWith(rightPaneVisible: true));
    }
    dataController
      ..selectPaneTab(RightPaneTab.changes)
      ..selectChange(path);
  }

  /// The project a new chat goes to by default: the one of the selected chat, else the selected
  /// project, else the first group of the sidebar, else none. Never a copy.
  int? get newChatProjectId {
    final chats = _chats;
    final sessionId = dataController.sessionId;
    if (sessionId != null) {
      final chat = chats.where((chat) => chat.id == sessionId).firstOrNull;
      if (chat != null) return projectsController.projectOf(chat.projectId);
    }
    final selected = dataController.projectId;
    if (selected != null) return projectsController.projectOf(selected);
    final projects = switch (projectsController.state) {
      Projects$CompletedState(:final projects) => projects,
      _ => const <Project>[],
    };
    return orderProjectsForSidebar(
      projects,
      chats,
      projectOf: projectsController.projectOf,
    ).firstOrNull?.id;
  }

  /// Starts a new chat in [projectId], by default in [newChatProjectId]; does nothing without a
  /// project. The project becomes selected and the window leaves Skills or Settings for the chat
  /// (asking about unsaved work first); the new chat is selected when it is created.
  ///
  /// A [draft] is put into the composer of the new chat once it has opened. It is dropped when the
  /// user opens another chat first, or when the chat cannot be created. The chat is one of
  /// [agentId], by default of the default agent.
  void createChat({int? projectId, String? draft, String? agentId}) {
    final project = projectId ?? newChatProjectId;
    if (project == null) return;
    final agent = agentId ?? _agentForNewChat();
    dataController.whenMayLeave(() {
      dataController.selectProject(project);
      if (dataController.view != WorkspaceView.chat) dataController.backToChat();
      // A creation that is already running ignores this one, so it keeps the draft it was given.
      if (sessionCreationController.state is! SessionCreation$InProgressState) {
        _draft.expect(draft);
      }
      sessionCreationController.create(projectId: project, agentId: agent);
    });
  }

  /// The agent a new chat starts with: the default agent while it is known and can start chats
  /// (one that still has to sign in, or is still being checked, can), else Claude.
  String _agentForNewChat() {
    final defaultId = settingsController.settings.defaultAgentId;
    final agent = agentsController.agents.where((agent) => agent.id == defaultId).firstOrNull;
    return agent != null && agent.canStartChats ? defaultId : AgentDefinition.claude.id;
  }

  /// Opens the project that the New project wizard has just created: it becomes selected and the
  /// window leaves Skills or Settings for the chat view (asking about unsaved work first). With
  /// [openChat] a new chat with the default agent is started there too, as [createChat] does. A
  /// [boardRequest] waits in its composer, and then the chat is one of Claude Code: the roles in
  /// `.claude/agents` and the connection to Notion are its own.
  void openCreatedProject(int projectId, {required bool openChat, String? boardRequest}) {
    if (openChat) {
      createChat(
        projectId: projectId,
        draft: boardRequest,
        agentId: boardRequest == null ? null : AgentDefinition.claude.id,
      );
      return;
    }
    dataController.whenMayLeave(() {
      dataController.selectProject(projectId);
      if (dataController.view != WorkspaceView.chat) dataController.backToChat();
    });
  }

  /// Asks which chat to open, then opens it: its project and the chat become selected and the
  /// window leaves Skills or Settings for the chat.
  Future<void> openChatSearch() async {
    final result = await showChatSearch(context);
    if (result == null || !mounted) return;
    openChat(result.projectId, result.sessionId);
  }

  /// Opens chat [sessionId] of project [projectId]: both become selected and the window leaves
  /// Skills or Settings for the chat (asking about unsaved work first). Where only the code is shown,
  /// the chat comes beside it.
  void openChat(int projectId, int sessionId) => dataController.whenMayLeave(() {
    dataController
      ..selectProject(projectId)
      ..selectSession(sessionId);
    if (dataController.view != WorkspaceView.chat) dataController.backToChat();
    if (codeWorkspace?.tabs.mode == CodeViewMode.code) setCodeMode(CodeViewMode.both);
  });

  /// The chats the sidebar shows, the pinned ones first: an archived one only when asked for, or
  /// while it is open.
  List<ChatSession> get sidebarSessions => pinnedFirst(<ChatSession>[
    for (final chat in _chats)
      if (!chat.isArchived ||
          chat.id == dataController.sessionId ||
          dataController.isArchiveOpen(projectsController.projectOf(chat.projectId)))
        chat,
  ]);

  /// Whether project [projectId] has archived chats, in its copies too.
  bool hasArchive(int projectId) => _chats.any(
    (chat) => chat.isArchived && projectsController.projectOf(chat.projectId) == projectId,
  );

  /// Opens the search in the open chat; the editor has its own while it has the focus.
  void findInChat() {
    if (dataController.view != WorkspaceView.chat) return;
    if (codeWorkspace?.tabs.mode == CodeViewMode.code) return;
    dataController.chatHandle.value?.openFind?.call();
  }

  /// Shows the feeds the next way ([FeedView]) and says which it is.
  void showNextFeedView() {
    if (dataController.view != WorkspaceView.chat || dataController.sessionId == null) return;
    if (codeWorkspace?.tabs.mode == CodeViewMode.code) return;
    final localization = Localization.of(context);
    final view = settingsController.settings.feedView.next;
    settingsController.update((settings) => settings.copyWith(feedView: view));
    // Pressed again and again: the notes must not stand in line.
    ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
    _showMessage(
      localization.feedViewShown(switch (view) {
        FeedView.normal => localization.feedViewNormal,
        FeedView.everything => localization.feedViewEverything,
        FeedView.answers => localization.feedViewAnswers,
      }),
    );
  }

  /// Opens the chat [step] places further in the sidebar (`-1` for the one before).
  void openNeighbourChat(int step) {
    final projects = switch (projectsController.state) {
      Projects$CompletedState(:final projects) => projects,
      _ => const <Project>[],
    };
    final chats = sidebarChats(
      projects,
      sidebarSessions,
      collapsed: dataController.collapsedProjects,
      projectOf: projectsController.projectOf,
    );
    if (neighbourOf(chats, dataController.sessionId, step: step) case final chat?) {
      openChat(chat.projectId, chat.id);
    }
  }

  void _onExternalEditors() {
    if (externalEditorsController.state is ExternalEditors$ErrorState) _showError();
  }

  /// Shows [project]'s folder in Finder.
  Future<void> revealProject(Project project) => revealPath(project.path);

  /// Shows the file or folder at [path] in Finder.
  Future<void> revealPath(String path) async {
    try {
      await projectsController.reveal(path);
    } on Object {
      _showError();
    }
  }

  /// Opens the file at [path] in the default text editor; says so when the file is gone.
  Future<void> openPath(String path) async {
    try {
      await projectsController.openPath(path);
    } on OpenPathRefusedException {
      if (mounted) _showMessage(Localization.of(context).fileMissing);
    } on Object {
      _showError();
    }
  }

  /// Puts the error of the log line [entry] into the open chat's draft (the user sends it), or says
  /// there is no chat.
  void sendRunErrorToAgent(LogEntry entry) {
    if (!runLink.sendError(entry)) _showMessage(Localization.of(context).noChatForError);
  }

  /// Puts the widget picked in the running app into the open chat's draft, or says there is no
  /// chat.
  void addRunWidgetToMessage(PickedWidget picked) {
    if (!runLink.addWidget(picked)) _showMessage(Localization.of(context).noChatForWidget);
  }

  /// Opens [file] from a Run log line: a path relative to the project is resolved against it, and a
  /// file in the project opens in the Code view at [line].
  Future<void> openRunFile(String file, int? line) async {
    final root = selectedProject?.path;
    if (p.isAbsolute(file)) return openInCode(file, line: line);
    if (root != null) return openInCode(p.join(root, file), line: line);
  }

  /// Opens the link [href] of an answer: a page in the browser, a file of the selected project in
  /// the Code view. Says so when it leads to neither.
  Future<void> openAnswerLink(String href) async {
    final openUrl = Dependencies.of(context).openUrl;
    final workspace = codeWorkspace;
    if (workspace == null) return;
    void refuse() {
      if (mounted) _showMessage(Localization.of(context).linkNotOpened);
    }

    try {
      switch (AnswerLink.parse(href, projectRoot: workspace.root)) {
        case WebLink(:final url):
          await openUrl(url);
        case FileLink(:final path, :final line):
          // A link of the file system may lead out of the project.
          if (!await workspace.changes.isInProject(path)) return refuse();
          if (!await workspace.tree.openFolder(path)) return await openInCode(path, line: line);
          if (mounted && identical(codeWorkspace, workspace)) _showCode(workspace);
        case null:
          refuse();
      }
    } on Object {
      _showError();
    }
  }

  /// Whether the dialog of [openFileByName] is open.
  bool _quickOpenShown = false;

  /// Asks for a file of the selected project by name and opens it in the Code view; does nothing
  /// while the code is not on screen or the dialog is already open.
  Future<void> openFileByName() async {
    final workspace = codeWorkspace;
    if (_quickOpenShown || workspace == null || dataController.view != WorkspaceView.chat) return;
    if (!layoutFor(MediaQuery.sizeOf(context).width).codeVisible) return;
    _quickOpenShown = true;
    final String? relative;
    try {
      relative = await showCodeQuickOpen(
        context,
        files: () => projectFilesController.list(workspace.root),
      );
    } finally {
      _quickOpenShown = false;
    }
    if (relative == null) return;
    try {
      await workspace.navigateTo(p.join(workspace.root, relative));
    } on io.PathNotFoundException {
      // Gone since it was listed.
      return;
    }
    _showEditor(workspace);
  }

  /// Opens [path] in the Code view of the selected project at [line] (1-based), revealing it in the
  /// explorer: beside the chat in Both, in place of it in Chat or when there is no room for both. A
  /// path outside the project goes to the default app.
  Future<void> openInCode(String path, {int? line}) async {
    final workspace = codeWorkspace;
    if (workspace == null || !p.isWithin(workspace.root, path)) return openPath(path);
    try {
      await workspace.tabs.open(path, line: line);
    } on io.PathNotFoundException {
      if (mounted) _showMessage(Localization.of(context).fileMissing);
      return;
    }
    workspace.tree.reveal(path);
    _showEditor(workspace);
  }

  void _showCode(CodeWorkspace workspace) {
    if (layoutFor(MediaQuery.sizeOf(context).width).codeVisible) return;
    workspace.tabs.setMode(CodeViewMode.code);
  }

  /// Moves the keyboard to the file just opened in [workspace], showing the code if it is not.
  void _showEditor(CodeWorkspace workspace) {
    // The user may have gone to another project meanwhile.
    if (!mounted || !identical(codeWorkspace, workspace)) return;
    _showCode(workspace);
    // Its editor is on screen after the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(codeWorkspace, workspace)) workspace.focusEditor();
    });
  }

  /// Asks, then forgets [project] with its chats; the folder on disk stays, its copies do not.
  Future<void> removeProject(Project project) async {
    final localization = Localization.of(context);
    final copies = _copiesOf(project);
    for (final folder in <Project>[project, ...copies]) {
      if (!await _saveBeforeRemoving(folder) || !mounted) return;
    }
    if (copies.isNotEmpty) {
      final deleted = await CopyDeletionDialog.show(
        context,
        projectId: project.id,
        question: localization.removeProjectConfirm(project.name),
        action: localization.remove,
        isProject: true,
      );
      if (!deleted || !mounted) return;
      if (copies.any((copy) => copy.id == dataController.projectId)) {
        dataController.selectProject(project.id);
      }
      projectRemovalController.remove(project.id);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.large)),
        content: Text(localization.removeProjectConfirm(project.name)),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(localization.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: context.colors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: Text(localization.remove),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // One may have been finished while the question was open.
    if (_copiesOf(project).isNotEmpty) return removeProject(project);
    projectRemovalController.remove(project.id);
  }

  List<Project> _copiesOf(Project project) => switch (projectsController.state) {
    Projects$CompletedState(:final copies) => <Project>[
      for (final copy in copies)
        if (copy.parentId == project.id) copy,
    ],
    _ => const <Project>[],
  };

  /// Unsaved files of [project] in the Code view ask first: save them, drop them, or keep the
  /// project; `false` to keep it.
  Future<bool> _saveBeforeRemoving(Project project) async {
    final unsaved = Dependencies.of(context).codeViews;
    final count = unsaved.count(projectId: project.id);
    if (count == 0) return true;
    final localization = Localization.of(context);
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.large)),
        title: Text(localization.quitUnsavedTitle),
        content: Text(localization.quitUnsavedBody(count)),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context), child: Text(localization.cancel)),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(localization.codeDontSave),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(localization.save),
          ),
        ],
      ),
    );
    if (answer == null) return false;
    if (answer && !await unsaved.saveAll(projectId: project.id)) {
      if (mounted) _showMessage(localization.quitUnsavedFailed);
      return false;
    }
    return true;
  }

  /// Names chat [sessionId] [title] from the sidebar; an empty name changes nothing.
  void renameChat(int sessionId, String title) => chatActionsController.rename(sessionId, title);

  /// Whether [chat] can be copied: its agent has it and copies chats.
  bool canFork(ChatSession chat) =>
      chat.hasAgentSession &&
      agentsController.agents.any((agent) => agent.id == chat.agentId && agent.canFork);

  /// The project and the chat that were open when the user asked for a fork.
  (int?, int?)? _openAtFork;

  /// Copies [chat] into a new one that goes on from its end, and opens that.
  void forkChat(ChatSession chat) {
    if (chatForkController.isProcessing) return;
    _openAtFork = (dataController.projectId, dataController.sessionId);
    final localization = Localization.of(context);
    chatForkController.fork(
      projectId: chat.projectId,
      sessionId: chat.id,
      title: localization.chatForkTitle(
        chat.title.isEmpty ? localization.untitledChat : chat.title,
      ),
    );
  }

  void _onChatFork() {
    switch (chatForkController.state) {
      case ChatFork$CompletedState(:final projectId, :final sessionId):
        // The copy takes a moment. A user who went on elsewhere, or types, is left there.
        final isWaiting =
            _openAtFork == (dataController.projectId, dataController.sessionId) &&
            !(dataController.chatHandle.value?.hasDraft() ?? false);
        if (isWaiting) {
          openChat(projectId, sessionId);
        } else {
          _offerFork(projectId, sessionId);
        }
      case ChatFork$ErrorState(:final error):
        _showMessage(errorText(Localization.of(context), error));
      default:
        break;
    }
  }

  /// Opens a side question over the open chat, or closes the one that is there. One the user does
  /// not see, because only the code is shown, is shown first.
  void toggleSideChat() {
    final chat = _chats.where((chat) => chat.id == dataController.sessionId).firstOrNull;
    if (chat == null || dataController.view != WorkspaceView.chat) return;
    if (!sideChatController.state.chats.containsKey(chat.id)) return openSideChat(chat);
    if (codeWorkspace?.tabs.mode == CodeViewMode.code) return openChat(chat.projectId, chat.id);
    closeSideChat(chat.id);
  }

  /// Opens [chat] with a side question over it: a copy that knows the chat and that no list shows.
  void openSideChat(ChatSession chat) {
    final localization = Localization.of(context);
    if (!canFork(chat)) return _showMessage(localization.sideChatUnavailable);
    openChat(chat.projectId, chat.id);
    sideChatController.open(
      chat.id,
      title: localization.sideChatTitle(
        chat.title.isEmpty ? localization.untitledChat : chat.title,
      ),
    );
  }

  /// Closes the side question over chat [sessionId]; the caret goes back to the chat.
  void closeSideChat(int sessionId) {
    sideChatController.close(sessionId);
    dataController.chatHandle.value?.focusComposer();
  }

  void _onSideChat() {
    switch (sideChatController.state) {
      case SideChat$KeptState(:final of, :final sessionId):
        final chat = _chats.where((chat) => chat.id == of).firstOrNull;
        if (chat != null) openChat(chat.projectId, sessionId);
      case SideChat$ErrorState(:final error):
        _showMessage(errorText(Localization.of(context), error));
      case SideChat$IdleState() || SideChat$OpeningState():
        break;
    }
  }

  ExportNames _exportNames(ChatSession chat) {
    final localization = Localization.of(context);
    return ExportNames(
      user: localization.chatExportUser,
      agent: agentDisplayName(chat.agentId, agentsController.agents, localization),
      untitled: localization.untitledChat,
    );
  }

  /// Copies [chat] as Markdown.
  void copyChat(ChatSession chat) => chatExportController.copy(chat.id, _exportNames(chat));

  /// Asks where to, and saves [chat] as Markdown.
  Future<void> saveChat(ChatSession chat) async {
    final names = _exportNames(chat);
    final path = await pickSavePath(
      chatExportController.fileName(chat.title.isEmpty ? names.untitled : chat.title),
    );
    if (path != null && mounted) chatExportController.save(chat.id, names, path);
  }

  /// The command that goes on with [chat] in a terminal; `null` when there is none.
  String? terminalCommandOf(ChatSession chat) {
    final project = projectsController.find(chat.projectId);
    if (project == null) return null;
    return terminalCommand(
      agentId: chat.agentId,
      agentSessionId: chat.agentSessionId,
      folder: project.path,
    );
  }

  /// Copies the command that goes on with [chat] in a terminal.
  void copyTerminalCommand(ChatSession chat) {
    final command = terminalCommandOf(chat);
    if (command == null) return;
    _copyText(command, Localization.of(context).chatCommandCopied);
  }

  void _copyText(String text, String done) =>
      Clipboard.setData(ClipboardData(text: text))
          .then<void>((_) => _showMessage(done), onError: (Object _) => _showError());

  void _onChatExport() {
    final localization = Localization.of(context);
    switch (chatExportController.state) {
      case ChatExport$ReadyState(:final markdown):
        _copyText(markdown, localization.chatCopied);
      case ChatExport$SavedState(:final path):
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(localization.chatSaved),
            persist: false,
            action: SnackBarAction(
              label: localization.showInFinder,
              onPressed: () => revealPath(path),
            ),
          ),
        );
      case ChatExport$ErrorState():
        _showError();
      case ChatExport$IdleState() || ChatExport$InProgressState():
        break;
    }
  }

  void _offerFork(int projectId, int sessionId) {
    final localization = Localization.of(context);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(localization.chatForkReady),
        persist: false,
        action: SnackBarAction(
          label: localization.chatForkOpen,
          onPressed: () => openChat(projectId, sessionId),
        ),
      ),
    );
  }

  /// The agents that name the sessions they keep.
  List<AgentInfo> get sessionAgents => <AgentInfo>[
    for (final agent in agentsController.agents)
      if (agent.canListSessions && agent.canStartChats) agent,
  ];

  /// Lets the user pick a session of a terminal for [project] and opens the chat made of it.
  Future<void> continueSession(Project project) async {
    final chat = await SessionContinuationDialog.show(
      context,
      projectId: project.id,
      agents: sessionAgents,
    );
    if (chat != null && mounted) openChat(project.id, chat);
  }

  /// Asks, then deletes the open chat.
  Future<void> deleteOpenChat() async {
    final chat = _chats.where((chat) => chat.id == dataController.sessionId).firstOrNull;
    if (chat != null) await deleteChat(chat);
  }

  /// Asks, then deletes [chat] with its history. The last chat of a copy takes the copy along.
  Future<void> deleteChat(ChatSession chat) async {
    final localization = Localization.of(context);
    final title = chat.title.isEmpty ? localization.untitledChat : chat.title;
    final project = projectsController.find(chat.projectId);
    if (project != null &&
        project.isCopy &&
        !_chats.any((other) => other.projectId == project.id && other.id != chat.id)) {
      if (!await _saveBeforeRemoving(project) || !mounted) return;
      final deleted = await CopyDeletionDialog.show(
        context,
        projectId: project.id,
        question: localization.chatDeleteConfirm(title),
        action: localization.chatDelete,
      );
      if (deleted && mounted && dataController.projectId == project.id) {
        dataController.selectProject(project.settingsId);
      }
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.large)),
        content: Text(localization.chatDeleteConfirm(title)),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(localization.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: context.colors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: Text(localization.chatDelete),
          ),
        ],
      ),
    );
    if (confirmed ?? false) chatActionsController.delete(chat.id);
  }

  void _onChatAction() {
    switch (chatActionsController.state) {
      case ChatActions$DeletedState(:final sessionId) ||
          ChatActions$ArchivedState(:final sessionId):
        // The project stays selected: the chat area shows the pick-a-chat hint.
        if (dataController.sessionId == sessionId) dataController.selectSession(null);
      case ChatActions$BusyState():
        _showMessage(Localization.of(context).chatDeleteBusy);
      case ChatActions$FailedState():
        _showError();
      default:
        break;
    }
  }

  void _onProjectRemoved() {
    switch (projectRemovalController.state) {
      case ProjectRemoval$CompletedState(:final projectId):
        // Its open files go without saving: the user answered before the removal.
        Dependencies.of(context).codeViews.discard(projectId);
        if (dataController.projectId == projectId) dataController.clearSelection();
      case ProjectRemoval$BusyState():
        _showMessage(Localization.of(context).removeProjectBusy);
      case ProjectRemoval$ErrorState():
        _showError();
      default:
        break;
    }
  }

  /// A selected project is checked once for `docs/rules`: without them, it is offered the rules. A
  /// copy has those of its project.
  void _followRules() {
    final project = selectedProject;
    if (project == null || project.isCopy || project.id == _rulesCheckedFor) return;
    _rulesCheckedFor = project.id;
    projectRulesController.check(project);
  }

  /// Checks [project] for `docs/rules` (the Skills screen shows another project than the sidebar).
  void checkProjectRules(Project project) => projectRulesController.check(project);

  /// Offers the rules to [project] because the user asked for it.
  void offerProjectRules(Project project) {
    _rulesAskedFor = project.id;
    projectRulesController.offer(project);
  }

  void _markRules(int projectId, {required bool missing}) {
    final ids = <int>{...projectsWithoutRules.value};
    if (missing ? ids.add(projectId) : ids.remove(projectId)) projectsWithoutRules.value = ids;
  }

  void _onProjectRules() {
    switch (projectRulesController.state) {
      case ProjectRules$OfferState(:final projectId, :final root, :final rules):
        _markRules(projectId, missing: true);
        final asked = _rulesAskedFor == projectId;
        _rulesAskedFor = null;
        // Only for the project in view: an answer never goes to another one.
        if (_rulesDialogOpen || (!asked && selectedProject?.id != projectId)) return;
        _askRules(projectId, root, rules).ignore();
      case ProjectRules$PresentState(:final projectId) ||
          ProjectRules$WrittenState(:final projectId):
        _markRules(projectId, missing: false);
      case ProjectRules$MissingState(:final projectId):
        _markRules(projectId, missing: true);
      case ProjectRules$FailedState(:final error):
        _showMessage(errorText(Localization.of(context), error));
      case ProjectRules$IdleState() || ProjectRules$WritingState():
        break;
    }
  }

  Future<void> _askRules(int projectId, String root, List<ProjectRule> rules) async {
    _rulesDialogOpen = true;
    final List<ProjectRule>? chosen;
    try {
      chosen = await ProjectRulesDialog.show(context, rules);
    } finally {
      _rulesDialogOpen = false;
    }
    if (!mounted) return;
    if (chosen == null) {
      projectRulesController.dismiss(projectId);
    } else {
      projectRulesController.add(projectId, root, chosen);
    }
  }

  void _showError() => _showMessage(Localization.of(context).somethingWentWrong);

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
  }

  void _onProjectOpened() {
    switch (projectOpeningController.state) {
      case ProjectOpening$CompletedState(:final project):
        dataController.selectProject(project.id);
      case ProjectOpening$ErrorState(:final error):
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              Localization.of(context)
                  .openProjectFailed(errorText(Localization.of(context), error)),
            ),
          ),
        );
      default:
        break;
    }
  }

  void _onSessionCreated() {
    switch (sessionCreationController.state) {
      case SessionCreation$CompletedState(:final sessionId):
        _draft.created(sessionId);
        dataController.selectSession(sessionId);
      case SessionCreation$ErrorState():
        _draft.forget();
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) => WorkspaceConfigInhWidget(
    state: this,
    child: ChatNotificationsListener(
      isEnabled: () => settingsController.settings.notifications,
      onOpenChat: openChat,
      child: const WorkspaceWidget(),
    ),
  );
}

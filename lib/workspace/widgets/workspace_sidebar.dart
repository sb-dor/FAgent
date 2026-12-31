import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/utils/global_rect.dart';
import 'package:flutter_code_agent/_core/widget/app_menu.dart';
import 'package:flutter_code_agent/_core/widget/selector_chip.dart';
import 'package:flutter_code_agent/external_editors/models/external_editor.dart';
import 'package:flutter_code_agent/project_creation/widgets/creation_chip.dart';
import 'package:flutter_code_agent/projects/controller/projects_controller.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_code_agent/sessions/models/chat_session.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_data_controller.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_chat_tile.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_project_group.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_sidebar_footer.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_sidebar_order.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_sidebar_row.dart';
import 'package:material_ui/material_ui.dart';

enum _ProjectAction { continueSession, archive, reveal, openIn, settings, addToProject, remove }

enum _ChatAction {
  rename,
  pin,
  unread,
  fork,
  aside,
  copyText,
  saveText,
  copyCommand,
  openIn,
  archive,
  delete,
}

enum _AddProjectAction { openFolder, newFlutter, clone }

/// One line of the scrolling list: a project title, one of its chats, or a hint.
sealed class _ListItem {
  const _ListItem();
}

final class _HeaderItem extends _ListItem {
  const _HeaderItem(this.project, {required this.collapsed, required this.hasNews});

  final Project project;
  final bool collapsed;

  /// One of its chats has news.
  final bool hasNews;
}

final class _ChatItem extends _ListItem {
  const _ChatItem(this.session);

  final ChatSession session;
}

final class _HintItem extends _ListItem {
  const _HintItem();
}

/// {@template workspace_sidebar}
/// New chat and search on top, then the chats of every project grouped by project, then the
/// add-project button, the chip of a new project's creation under it, and the footer.
///
/// Projects are ordered by their most recent chat; projects without chats follow in the order of
/// the project list. A group can be collapsed; that is remembered only while the window lives
/// (in [WorkspaceDataController], so hiding the sidebar does not forget it).
/// {@endtemplate}
class WorkspaceSidebar extends StatefulWidget {
  /// {@macro workspace_sidebar}
  const WorkspaceSidebar({super.key});

  @override
  State<WorkspaceSidebar> createState() => _WorkspaceSidebarState();
}

class _WorkspaceSidebarState extends State<WorkspaceSidebar> {
  late final _scope = WorkspaceConfigInhWidget.of(context);

  /// The chat whose title is being edited in place.
  int? _renaming;

  Future<void> _openChatMenu(ChatSession session, Rect anchor) async {
    final localization = Localization.of(context);
    final action = await showAppMenu<_ChatAction>(
      context: context,
      anchor: anchor,
      width: 270,
      sections: <AppMenuSection<_ChatAction>>[
        AppMenuSection<_ChatAction>(
          items: <AppMenuItem<_ChatAction>>[
            AppMenuItem<_ChatAction>(
              value: _ChatAction.rename,
              title: localization.chatRename,
              icon: Icons.edit_outlined,
            ),
            if (!session.isArchived)
              AppMenuItem<_ChatAction>(
                value: _ChatAction.pin,
                title: session.pinnedAt == null ? localization.chatPin : localization.chatUnpin,
                icon: session.pinnedAt == null ? Icons.push_pin_outlined : Icons.push_pin,
              ),
            AppMenuItem<_ChatAction>(
              value: _ChatAction.unread,
              title: session.isUnread ? localization.chatMarkRead : localization.chatMarkUnread,
              icon: session.isUnread
                  ? Icons.mark_chat_read_outlined
                  : Icons.mark_chat_unread_outlined,
            ),
            if (_scope.canFork(session))
              AppMenuItem<_ChatAction>(
                value: _ChatAction.fork,
                title: localization.chatFork,
                icon: Icons.call_split,
              ),
            if (_scope.canFork(session))
              AppMenuItem<_ChatAction>(
                value: _ChatAction.aside,
                title: localization.sideChat,
                icon: Icons.question_answer_outlined,
              ),
            if (session.hasAgentSession) ...<AppMenuItem<_ChatAction>>[
              AppMenuItem<_ChatAction>(
                value: _ChatAction.copyText,
                title: localization.chatCopyMarkdown,
                icon: Icons.copy_outlined,
              ),
              AppMenuItem<_ChatAction>(
                value: _ChatAction.saveText,
                title: localization.chatSaveMarkdown,
                icon: Icons.save_alt_outlined,
              ),
              if (_scope.terminalCommandOf(session) != null)
                AppMenuItem<_ChatAction>(
                  value: _ChatAction.copyCommand,
                  title: localization.chatCopyCommand,
                  icon: Icons.terminal,
                ),
            ],
            if (_copyOpenInTitle(session) case final title?)
              AppMenuItem<_ChatAction>(
                value: _ChatAction.openIn,
                title: title,
                icon: Icons.open_in_new,
              ),
            AppMenuItem<_ChatAction>(
              value: _ChatAction.archive,
              title: session.isArchived ? localization.chatUnarchive : localization.chatArchive,
              icon: session.isArchived ? Icons.unarchive_outlined : Icons.archive_outlined,
            ),
            AppMenuItem<_ChatAction>(
              value: _ChatAction.delete,
              title: localization.chatDelete,
              icon: Icons.delete_outline,
              tone: AppTone.danger,
            ),
          ],
        ),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case _ChatAction.rename:
        setState(() => _renaming = session.id);
      case _ChatAction.pin:
        _scope.chatActionsController.pin(session.id, isPinned: session.pinnedAt == null);
      case _ChatAction.unread:
        _scope.chatUnreadController.mark(session.id, isUnread: !session.isUnread);
      case _ChatAction.fork:
        _scope.forkChat(session);
      case _ChatAction.aside:
        _scope.openSideChat(session);
      case _ChatAction.copyText:
        _scope.copyChat(session);
      case _ChatAction.saveText:
        _scope.saveChat(session).ignore();
      case _ChatAction.copyCommand:
        _scope.copyTerminalCommand(session);
      case _ChatAction.openIn:
        final copy = _scope.projectsController.find(session.projectId);
        if (copy != null) await _openIn(copy.path, anchor);
      case _ChatAction.archive:
        session.isArchived
            ? _scope.chatActionsController.unarchive(session.id)
            : _scope.chatActionsController.archive(session.id);
      case _ChatAction.delete:
        _scope.deleteChat(session).ignore();
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    // Material, not ColoredBox: the rows paint selection and splashes on it.
    return Material(
      color: context.colors.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            WorkspaceSidebarRow(
              icon: Icons.edit_outlined,
              label: localization.newChat,
              shortcut: '⌘N',
              outlined: true,
              onTap: _scope.createChat,
            ),
            const SizedBox(height: 4),
            WorkspaceSidebarRow(
              icon: Icons.search,
              label: localization.search,
              shortcut: '⌘K',
              muted: true,
              onTap: _scope.openChatSearch,
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListenableBuilder(
                listenable: Listenable.merge(<Listenable>[
                  _scope.projectsController,
                  _scope.sessionsController,
                  _scope.dataController,
                  _scope.agentsController,
                ]),
                builder: _buildList,
              ),
            ),
            const SizedBox(height: 4),
            Builder(
              builder: (rowContext) => WorkspaceSidebarRow(
                icon: Icons.add,
                label: localization.addProject,
                muted: true,
                trailing: Icon(Icons.expand_more, size: 16, color: context.colors.muted),
                onTap: () => _openAddProjectMenu(_rectOf(rowContext)),
              ),
            ),
            CreationChip(
              controller: _scope.projectCreation,
              onOpen: () => _scope.openNewProject().ignore(),
              onHide: _scope.projectCreation.reset,
            ),
            const SizedBox(height: 4),
            Divider(color: context.colors.border),
            const SizedBox(height: 4),
            const WorkspaceSidebarFooter(),
          ],
        ),
      ),
    );
  }

  Widget _buildList(BuildContext context, Widget? _) {
    final localization = Localization.of(context);
    final projectsState = _scope.projectsController.state;
    if (projectsState is Projects$ErrorState) return _Message(localization.somethingWentWrong);
    if (projectsState is! Projects$CompletedState) return const SizedBox.shrink();
    if (projectsState.projects.isEmpty) return _Message(localization.noProjectsYet);

    final items = _items(projectsState.projects, _scope.sidebarSessions);
    final selectedSession = _scope.dataController.sessionId;
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (context, index) => switch (items[index]) {
        _HeaderItem(:final project, :final collapsed, :final hasNews) => WorkspaceProjectHeader(
          key: ValueKey<String>('project-${project.id}'),
          project: project,
          collapsed: collapsed,
          hasNews: hasNews,
          onToggle: () => _scope.dataController.toggleCollapsed(project.id),
          onSelect: () => _scope.selectProjectFromSidebar(project.id),
          onNewChat: () => _scope.createChat(projectId: project.id),
          onMenu: (anchor) => _openProjectMenu(project, anchor),
        ),
        _ChatItem(:final session) => WorkspaceChatTile(
          key: ValueKey<String>('chat-${session.id}'),
          session: session,
          agentName: agentDisplayName(
            session.agentId,
            _scope.agentsController.agents,
            Localization.of(context),
          ),
          isInCopy: _scope.projectsController.find(session.projectId)?.isCopy ?? false,
          selected: session.id == selectedSession,
          status: _scope.sessionsController.statusOf(session.id),
          onTap: () => _scope.dataController
            ..selectProject(session.projectId)
            ..selectSession(session.id),
          onMenu: (anchor) => _openChatMenu(session, anchor),
          renaming: _renaming == session.id,
          onRename: (title) {
            setState(() => _renaming = null);
            _scope.renameChat(session.id, title);
          },
          onCancelRename: () => setState(() => _renaming = null),
        ),
        _HintItem() => const WorkspaceNoChatsHint(),
      },
    );
  }

  List<_ListItem> _items(List<Project> projects, List<ChatSession> sessions) {
    final projectOf = _scope.projectsController.projectOf;
    final chatsOf = <int, List<ChatSession>>{};
    for (final session in sessions) {
      (chatsOf[projectOf(session.projectId)] ??= <ChatSession>[]).add(session);
    }
    final collapsedProjects = _scope.dataController.collapsedProjects;
    return <_ListItem>[
      for (final project in orderProjectsForSidebar(
        projects,
        sessions,
        projectOf: projectOf,
      )) ...<_ListItem>[
        _HeaderItem(
          project,
          collapsed: collapsedProjects.contains(project.id),
          hasNews: chatsOf[project.id]?.any((chat) => chat.isUnread) ?? false,
        ),
        if (!collapsedProjects.contains(project.id))
          if (chatsOf[project.id] case final chats?)
            for (final chat in chats) _ChatItem(chat)
          else
            const _HintItem(),
      ],
    ];
  }

  Rect _rectOf(BuildContext context) {
    final box = context.findRenderObject()! as RenderBox;
    return box.globalRect;
  }

  /// The row that opens [folder] in another editor; `null` when there is none. One editor is named.
  String? _openInTitle(String folder) =>
      switch (_scope.externalEditorsController.editorsFor(folder)) {
        [] => null,
        [final editor] => Localization.of(context).openInEditor(editor.title),
        _ => Localization.of(context).openIn,
      };

  /// The same for the copy of the project [chat] works in: the menu of the project has only the
  /// project itself.
  String? _copyOpenInTitle(ChatSession chat) {
    final project = _scope.projectsController.find(chat.projectId);
    return project == null || !project.isCopy ? null : _openInTitle(project.path);
  }

  Future<void> _openIn(String folder, Rect anchor) async {
    final controller = _scope.externalEditorsController;
    final editors = controller.editorsFor(folder);
    final editor = editors.length < 2
        ? editors.firstOrNull
        : await showAppMenu<ExternalEditor>(
            context: context,
            anchor: anchor,
            width: 220,
            sections: <AppMenuSection<ExternalEditor>>[
              AppMenuSection<ExternalEditor>(
                title: Localization.of(context).openIn,
                items: <AppMenuItem<ExternalEditor>>[
                  for (final editor in editors)
                    AppMenuItem<ExternalEditor>(value: editor, title: editor.title),
                ],
              ),
            ],
          );
    if (editor != null) controller.open(editor, folder);
  }

  Future<void> _openProjectMenu(Project project, Rect anchor) async {
    // For the next time: an editor may have been installed.
    _scope.externalEditorsController.load();
    final monorepo = await _scope.isMonorepo(project.path);
    if (!mounted) return;
    final localization = Localization.of(context);
    final action = await showAppMenu<_ProjectAction>(
      context: context,
      anchor: anchor,
      width: 220,
      sections: <AppMenuSection<_ProjectAction>>[
        AppMenuSection<_ProjectAction>(
          items: <AppMenuItem<_ProjectAction>>[
            if (_scope.sessionAgents.isNotEmpty)
              AppMenuItem<_ProjectAction>(
                value: _ProjectAction.continueSession,
                title: localization.sessionContinue,
                icon: Icons.history,
              ),
            if (_scope.hasArchive(project.id))
              AppMenuItem<_ProjectAction>(
                value: _ProjectAction.archive,
                title: _scope.dataController.isArchiveOpen(project.id)
                    ? localization.archiveHide
                    : localization.archiveShow,
                icon: Icons.archive_outlined,
              ),
            AppMenuItem<_ProjectAction>(
              value: _ProjectAction.reveal,
              title: localization.showInFinder,
              icon: Icons.folder_open_outlined,
            ),
            if (_openInTitle(project.path) case final title?)
              AppMenuItem<_ProjectAction>(
                value: _ProjectAction.openIn,
                title: title,
                icon: Icons.open_in_new,
              ),
            AppMenuItem<_ProjectAction>(
              value: _ProjectAction.settings,
              title: localization.projectSettings,
              icon: Icons.tune,
            ),
            if (monorepo)
              AppMenuItem<_ProjectAction>(
                value: _ProjectAction.addToProject,
                title: localization.addToProject,
                icon: Icons.add_box_outlined,
              ),
            AppMenuItem<_ProjectAction>(
              value: _ProjectAction.remove,
              title: localization.removeProject,
              icon: Icons.delete_outline,
              tone: AppTone.danger,
            ),
          ],
        ),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case _ProjectAction.continueSession:
        _scope.continueSession(project).ignore();
      case _ProjectAction.archive:
        _scope.dataController.toggleArchive(project.id);
      case _ProjectAction.reveal:
        _scope.revealProject(project).ignore();
      case _ProjectAction.openIn:
        await _openIn(project.path, anchor);
      case _ProjectAction.settings:
        _scope.dataController.openView(WorkspaceView.skills);
      case _ProjectAction.addToProject:
        _scope.openAddMember(project).ignore();
      case _ProjectAction.remove:
        _scope.removeProject(project).ignore();
      case null:
        break;
    }
  }

  Future<void> _openAddProjectMenu(Rect anchor) async {
    final localization = Localization.of(context);
    final action = await showAppMenu<_AddProjectAction>(
      context: context,
      anchor: anchor,
      width: 220,
      sections: <AppMenuSection<_AddProjectAction>>[
        AppMenuSection<_AddProjectAction>(
          items: <AppMenuItem<_AddProjectAction>>[
            AppMenuItem<_AddProjectAction>(
              value: _AddProjectAction.openFolder,
              title: localization.openFolder,
              icon: Icons.folder_open_outlined,
            ),
            AppMenuItem<_AddProjectAction>(
              value: _AddProjectAction.newFlutter,
              title: localization.newFlutterProject,
              icon: Icons.flutter_dash,
            ),
            AppMenuItem<_AddProjectAction>(
              value: _AddProjectAction.clone,
              title: localization.cloneFromGit,
              icon: Icons.cloud_download_outlined,
            ),
          ],
        ),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case _AddProjectAction.openFolder:
        _scope.pickAndOpenProject().ignore();
      case _AddProjectAction.newFlutter:
        _scope.openNewProject().ignore();
      case _AddProjectAction.clone:
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(localization.comingLater)));
      case null:
        break;
    }
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodySmall!.copyWith(color: context.colors.muted),
    ),
  );
}

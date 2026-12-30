import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/pane_divider.dart';
import 'package:flutter_code_agent/_core/widget/segmented_control.dart';
import 'package:flutter_code_agent/chat/models/chat_handle.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/models/code_view_state.dart';
import 'package:flutter_code_agent/code_view/widgets/code_view.dart';
import 'package:flutter_code_agent/projects/controller/projects_controller.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_code_agent/side_chat/controller/side_chat_controller.dart';
import 'package:flutter_code_agent/side_chat/widgets/side_chat_panel.dart';
import 'package:flutter_code_agent/skills/controller/skill_library_controller.dart';
import 'package:flutter_code_agent/skills/models/chat_skills.dart';
import 'package:flutter_code_agent/workspace/models/workspace_layout.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:material_ui/material_ui.dart';

/// {@template workspace_chat_area}
/// The middle of the window: the selected chat (or a hint to pick one), the Code view, or both with
/// a divider between them, under the switch that chooses.
///
/// The [layout] says what is shown. The owner rebuilds this widget when the selected project, the
/// settings, the mode or the window's width change; only what depends on that is built again.
/// {@endtemplate}
class WorkspaceChatArea extends StatefulWidget {
  /// {@macro workspace_chat_area}
  const WorkspaceChatArea({required this.layout, super.key});

  /// Which panes are shown and how wide the chat may be.
  final WorkspaceLayout layout;

  @override
  State<WorkspaceChatArea> createState() => _WorkspaceChatAreaState();
}

class _WorkspaceChatAreaState extends State<WorkspaceChatArea> {
  late final _scope = WorkspaceConfigInhWidget.of(context);

  /// Around the chat: tells whether it has the focus, and holds it when there is no composer.
  final FocusNode _chatFocus = FocusNode(debugLabel: 'chat pane', skipTraversal: true);
  final FocusScopeNode _codeFocus = FocusScopeNode(debugLabel: 'code pane');

  /// Chat width of the last drag (unclamped), shown until the stored width catches up.
  double? _dragWidth;
  bool _dragging = false;

  /// The width the chat was last shown at: a hidden chat keeps it, so it is not laid out again.
  double? _shownChatWidth;

  /// What [_chat] and [_code] were built for. While it is the same, a new width (the window, a
  /// drag) only lays them out again.
  ({CodeWorkspace? workspace, bool chat, bool code, bool explorer})? _builtFor;
  late Widget _chat;
  Widget? _code;

  @override
  void initState() {
    super.initState();
    _scope.settingsController.addListener(_onSettingsChanged);
  }

  @override
  void didUpdateWidget(WorkspaceChatArea oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.layout;
    final now = widget.layout;
    // The divider went away, maybe in the middle of a drag, which then has no end.
    if (!now.chatVisible || !now.codeVisible) {
      _dragging = false;
      _dragWidth = null;
    }
    if (before.chatVisible && !now.chatVisible && _losesFocus(_chatFocus)) {
      _afterFrame(_focusCode);
    } else if (before.codeVisible && !now.codeVisible && _losesFocus(_codeFocus)) {
      _afterFrame(_focusChat);
    }
  }

  /// Hot reload: the kept panes are built again.
  @override
  void reassemble() {
    super.reassemble();
    _builtFor = null;
  }

  @override
  void dispose() {
    _scope.settingsController.removeListener(_onSettingsChanged);
    _chatFocus.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  /// Whether hiding [pane] leaves the keyboard without a place: the pane has the focus, or no pane
  /// does (a click on the switch takes it from the field first).
  bool _losesFocus(FocusNode pane) =>
      pane.hasFocus || _chatFocus.ancestors.contains(FocusManager.instance.primaryFocus);

  /// Runs [focus] once the pane it goes to is shown.
  void _afterFrame(VoidCallback focus) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) focus();
  });

  void _focusChat() {
    final chat = _scope.dataController.chatHandle.value;
    chat == null ? _chatFocus.requestFocus() : chat.focusComposer();
  }

  void _focusCode() {
    if (!(_scope.codeWorkspace?.focusEditor() ?? false)) _codeFocus.requestFocus();
  }

  double _chatWidth(double centre) => widget.layout.chatWidth(
    centre: centre,
    stored: _dragWidth ?? _scope.settingsController.settings.chatPaneWidth,
  );

  /// The settings were written (or the write failed): the stored width is the truth again.
  void _onSettingsChanged() {
    if (!_dragging && _dragWidth != null) setState(() => _dragWidth = null);
  }

  void _onDrag(double delta, double centre) => setState(() {
    // A drag starts at the width on screen, which can be less than the stored one.
    _dragWidth = (_dragging ? _dragWidth! : _chatWidth(centre)) + delta;
    _dragging = true;
  });

  void _onDragEnd(double centre) {
    if (!_dragging) return;
    _dragging = false;
    _scope.setChatPaneWidth(_chatWidth(centre));
  }

  /// The skills of [project] once its library is loaded; nothing while another project's library
  /// or none is, so the chip does not show the wrong count. A library that failed to load after it
  /// had loaded keeps the last one.
  ChatSkills _chatSkills(Project project) {
    final controller = _scope.skillLibraryController;
    final loaded = switch (controller.state) {
      SkillLibrary$LoadedState(:final projectId) => projectId == project.id,
      SkillLibrary$FailedState(:final projectId) =>
        projectId == project.id && controller.library.skills.isNotEmpty,
      _ => false,
    };
    return loaded ? ChatSkills.of(controller.library, projectName: project.name) : ChatSkills.empty;
  }

  @override
  Widget build(BuildContext context) {
    final workspace = _scope.codeWorkspace;
    final layout = widget.layout;
    final shown = (
      workspace: workspace,
      chat: layout.chatVisible,
      code: layout.codeVisible,
      explorer: layout.explorerVisible,
    );
    if (shown != _builtFor) {
      _builtFor = shown;
      _chat = _buildChatPane();
      _code = workspace != null && layout.codeVisible ? _buildCode(workspace) : null;
    }
    final localization = Localization.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (workspace != null)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Center(
              child: SegmentedControl<CodeViewMode>(
                key: const ValueKey<String>('code-view-switch'),
                segments: <(CodeViewMode, String)>[
                  (CodeViewMode.chat, localization.codeViewChat),
                  (CodeViewMode.both, localization.codeViewBoth),
                  (CodeViewMode.code, localization.codeViewCode),
                ],
                selected: workspace.tabs.mode,
                onChanged: _scope.setCodeMode,
              ),
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => _buildPanes(constraints.maxWidth),
          ),
        ),
      ],
    );
  }

  /// The chat and the code in the [centre] of the window. The chat stays the first child of the row
  /// whatever is shown, so its draft and scroll come back as they were.
  Widget _buildPanes(double centre) {
    final code = _code;
    final chatVisible = widget.layout.chatVisible;
    final width = chatVisible ? _chatWidth(centre) : _shownChatWidth ?? _chatWidth(centre);
    _shownChatWidth = width;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Hidden, it takes no room.
        Offstage(
          offstage: !chatVisible,
          child: SizedBox(width: width, child: _chat),
        ),
        if (chatVisible && code != null)
          PaneDivider(
            key: const ValueKey<String>('chat-code-divider'),
            onDrag: (delta) => _onDrag(delta, centre),
            onDragEnd: () => _onDragEnd(centre),
          ),
        if (code != null) Expanded(child: code),
      ],
    );
  }

  /// The chat; hidden, it takes no drop or focus.
  Widget _buildChatPane() {
    final visible = widget.layout.chatVisible;
    return TickerMode(
      enabled: visible,
      child: ExcludeFocus(
        excluding: !visible,
        child: Focus(
          focusNode: _chatFocus,
          child: ListenableBuilder(
            listenable: Listenable.merge(<Listenable>[
              _scope.projectsController,
              _scope.dataController,
            ]),
            builder: (context, _) => _buildChat(context),
          ),
        ),
      ),
    );
  }

  Widget _buildCode(CodeWorkspace workspace) => CodeView(
    key: ValueKey<int>(workspace.projectId),
    workspace: workspace,
    showExplorer: widget.layout.explorerVisible,
    explorerMaxWidth: () => widget.layout.explorerMaxWidth,
    // Beside the chat the code appears without taking the keyboard from it.
    autofocus: !widget.layout.chatVisible,
    focusNode: _codeFocus,
    onOpenExternally: (path) => _scope.openPath(path).ignore(),
    onReveal: (path) => _scope.revealPath(path).ignore(),
  );

  Widget _buildChat(BuildContext context) {
    final project = _scope.selectedProject;
    final sessionId = _scope.dataController.sessionId;
    if (project == null || sessionId == null) {
      // Without any project the way forward is to open one; with projects, to pick or start a chat.
      final hasProjects = switch (_scope.projectsController.state) {
        Projects$CompletedState(:final projects) => projects.isNotEmpty,
        _ => false,
      };
      return _Hint(
        text: hasProjects
            ? Localization.of(context).selectChat
            : Localization.of(context).chatPlaceholder,
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _buildOpenChat(project, sessionId),
        ListenableBuilder(
          listenable: _scope.sideChatController,
          builder: (context, _) => _buildSideChat(project, sessionId),
        ),
      ],
    );
  }

  /// The side question over chat [sessionId], if there is one.
  Widget _buildSideChat(Project project, int sessionId) {
    final state = _scope.sideChatController.state;
    final sideId = state.chats[sessionId];
    if (sideId == null && !(state is SideChat$OpeningState && state.of == sessionId)) {
      return const SizedBox.shrink();
    }
    return SideChatPanel(
      onKeep: () => _scope.sideChatController.keep(sessionId),
      onClose: () => _scope.closeSideChat(sessionId),
      chat: sideId == null
          ? null
          : ChatConfigWidget(
              key: ValueKey<int>(sideId),
              sessionId: sideId,
              project: project,
              onHandle: (handle) => _onSideHandle(sideId, handle),
              onOpenChange: _scope.openChange,
              onOpenLink: (href) => _scope.openAnswerLink(href).ignore(),
              runContext: _scope.runLink.mentions,
            ),
    );
  }

  /// The side chat that has had the caret.
  int? _focusedSide;

  void _onSideHandle(int sideId, ChatHandle handle) {
    if (_focusedSide == sideId) return;
    _focusedSide = sideId;
    handle.focusComposer();
  }

  Widget _buildOpenChat(Project project, int sessionId) {
    return ListenableBuilder(
      // The devices too: what `/run` can do changes when the chosen emulator has booted without the
      // run changing.
      listenable: Listenable.merge(<Listenable>[
        _scope.runController,
        _scope.devicesController,
        _scope.runLink,
        _scope.skillLibraryController,
        _scope.gitChangesController,
        _scope.projectCopyController,
      ]),
      builder: (context, _) => ChatConfigWidget(
        key: ValueKey<int>(sessionId),
        sessionId: sessionId,
        project: project,
        onHandle: _scope.dataController.publishChatHandle,
        onOpenChange: _scope.openChange,
        onOpenLink: (href) => _scope.openAnswerLink(href).ignore(),
        runContext: _scope.runLink.mentions,
        onAppCommand: _scope.runLink.runCommand,
        chatSkills: _chatSkills(project),
        onOpenSkills: _scope.dataController.openSkills,
        place: _scope.placeOf(sessionId, project),
        onPlaceChanged: (copy) => _scope.moveChat(sessionId, toCopy: copy),
        onPlaceNoteClosed: () => _scope.projectCopyController.dismiss(sessionId),
        onDelete: () => _scope.deleteOpenChat().ignore(),
        beforeFirstMessage: (message) => _scope.nameBranch(project, message),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Text(text, style: theme.textTheme.bodyLarge?.copyWith(color: context.colors.muted)),
    );
  }
}

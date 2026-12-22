import 'package:flutter_code_agent/_core/constant/window_constants.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_data_controller.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_chat_area.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_right_pane.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_settings_page.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_shortcuts.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_sidebar.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_skills_page.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_title_bar.dart';
import 'package:material_ui/material_ui.dart';

/// {@template workspace_widget}
/// Main window layout: the title bar over [sidebar | chat and code | right pane], or over the
/// Skills or Settings screen.
/// {@endtemplate}
class WorkspaceWidget extends StatefulWidget {
  /// {@macro workspace_widget}
  const WorkspaceWidget({super.key});

  @override
  State<WorkspaceWidget> createState() => _WorkspaceWidgetState();
}

class _WorkspaceWidgetState extends State<WorkspaceWidget> {
  late final _scope = WorkspaceConfigInhWidget.of(context);

  /// The chat layout stays mounted under Skills and Settings, so the composer draft, scroll
  /// position and the like survive a visit there; it is hidden, silent and cannot take focus.
  @override
  Widget build(BuildContext context) => WorkspaceShortcuts(
    // The whole Scaffold, so that Tab reaches a snack bar's close button too.
    child: Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          _scope.dataController,
          _scope.projectsController,
          _scope.settingsController,
        ]),
        builder: (context, _) {
          final view = _scope.dataController.view;
          final chat = view == WorkspaceView.chat;
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Offstage(
                offstage: !chat,
                child: TickerMode(
                  enabled: chat,
                  child: ExcludeFocus(excluding: !chat, child: _buildChat(context)),
                ),
              ),
              switch (view) {
                WorkspaceView.chat => const SizedBox.shrink(),
                WorkspaceView.skills => const WorkspaceSkillsPage(),
                WorkspaceView.settings => const WorkspaceSettingsPage(),
              },
            ],
          );
        },
      ),
    ),
  );

  Widget _buildChat(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      const WorkspaceTitleBar(),
      Expanded(
        // The mode and the explorer's width decide what fits.
        child: ListenableBuilder(
          listenable: Listenable.merge(<Listenable?>[_scope.codeWorkspace?.tabs]),
          builder: (context, _) => LayoutBuilder(
            builder: (context, constraints) {
              final layout = _scope.layoutFor(constraints.maxWidth);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (_scope.settingsController.settings.sidebarVisible) ...<Widget>[
                    const SizedBox(width: kSidebarWidth, child: WorkspaceSidebar()),
                    VerticalDivider(width: 1, color: context.colors.border),
                  ],
                  Expanded(child: WorkspaceChatArea(layout: layout)),
                  if (layout.rightPaneVisible) WorkspaceRightPane(layout: layout),
                ],
              );
            },
          ),
        ),
      ),
    ],
  );
}

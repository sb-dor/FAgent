import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/pane_tabs.dart';
import 'package:flutter_code_agent/app_run/widgets/run_tab.dart';
import 'package:flutter_code_agent/changes_pane/controller/changed_files_notifier.dart';
import 'package:flutter_code_agent/changes_pane/models/changed_file.dart';
import 'package:flutter_code_agent/changes_pane/widgets/changes_tab.dart';
import 'package:flutter_code_agent/chat/models/chat_handle.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/plan_pane/widgets/plan_tab.dart';
import 'package:flutter_code_agent/workspace/models/workspace_layout.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_data_controller.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:material_ui/material_ui.dart';

/// {@template workspace_right_pane}
/// The right pane: Changes, Run and Plan tabs. Its left edge is a handle that resizes the pane.
///
/// The width follows the drag live, as far as the [layout] lets it, and is stored when the drag
/// ends.
/// {@endtemplate}
class WorkspaceRightPane extends StatefulWidget {
  /// {@macro workspace_right_pane}
  const WorkspaceRightPane({required this.layout, super.key});

  /// Limits what is shown and dragged to the room there is; the stored width stays as it is.
  final WorkspaceLayout layout;

  @override
  State<WorkspaceRightPane> createState() => _WorkspaceRightPaneState();
}

class _WorkspaceRightPaneState extends State<WorkspaceRightPane> {
  late final _scope = WorkspaceConfigInhWidget.of(context);

  /// Width of the last drag (unclamped), shown until the stored width catches up.
  double? _dragWidth;
  bool _dragging = false;

  double _width() => widget.layout.rightPaneWidth(
    stored: _dragWidth ?? _scope.settingsController.settings.rightPaneWidth,
  );

  @override
  void initState() {
    super.initState();
    _scope.settingsController.addListener(_onSettingsChanged);
  }

  @override
  void dispose() {
    _scope.settingsController.removeListener(_onSettingsChanged);
    super.dispose();
  }

  /// The settings were written (or the write failed): the stored width is the truth again.
  void _onSettingsChanged() {
    if (!_dragging && _dragWidth != null) setState(() => _dragWidth = null);
  }

  void _onDragUpdate(DragUpdateDetails details) => setState(() {
    // A drag starts at the width on screen, which can be less than the stored one.
    _dragWidth = (_dragging ? _dragWidth! : _width()) - details.delta.dx;
    _dragging = true;
  });

  void _onDragEnd() {
    if (!_dragging) return;
    _dragging = false;
    _scope.setRightPaneWidth(_width());
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ListenableBuilder(
      listenable: _scope.settingsController,
      builder: (context, child) => SizedBox(width: _width(), child: child),
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surfaceAlt,
                border: Border(left: BorderSide(color: colors.border)),
              ),
              child: const _RightPaneContent(),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 4,
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeColumn,
              child: GestureDetector(
                key: const ValueKey<String>('right-pane-resize-handle'),
                behavior: HitTestBehavior.opaque,
                onHorizontalDragUpdate: _onDragUpdate,
                onHorizontalDragEnd: (_) => _onDragEnd(),
                onHorizontalDragCancel: _onDragEnd,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The tabs and the chosen one. Constant, so a new width or layout of the pane only lays it out
/// again.
class _RightPaneContent extends StatefulWidget {
  const _RightPaneContent();

  @override
  State<_RightPaneContent> createState() => _RightPaneContentState();
}

class _RightPaneContentState extends State<_RightPaneContent> {
  late final _scope = WorkspaceConfigInhWidget.of(context);

  /// The files the open chat changed: one result for the tab and its counter.
  late final ChangedFilesNotifier _changes = ChangedFilesNotifier(
    handle: _scope.dataController.chatHandle,
    projectRoot: () => _scope.selectedProject?.path ?? '',
    rootChanges: Listenable.merge(<Listenable>[_scope.projectsController, _scope.dataController]),
  );

  @override
  void dispose() {
    _changes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    return ListenableBuilder(
      // The projects too: the Run tab needs the selected one's folder.
      listenable: Listenable.merge(<Listenable>[_scope.dataController, _scope.projectsController]),
      builder: (context, _) {
        final tab = _scope.dataController.paneTab;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ListenableBuilder(
              listenable: _scope.runController,
              builder: (context, _) => ValueListenableBuilder<List<ChangedFile>>(
                valueListenable: _changes,
                builder: (context, files, _) => PaneTabs<RightPaneTab>(
                  tabs: <PaneTab<RightPaneTab>>[
                    PaneTab<RightPaneTab>(
                      id: RightPaneTab.changes,
                      label: localization.paneChanges,
                      count: files.isEmpty ? null : files.length,
                    ),
                    PaneTab<RightPaneTab>(
                      id: RightPaneTab.run,
                      label: localization.paneRun,
                      errors: _scope.runController.state.errorCount,
                    ),
                    PaneTab<RightPaneTab>(id: RightPaneTab.plan, label: localization.panePlan),
                  ],
                  selected: tab,
                  onSelected: _scope.dataController.selectPaneTab,
                ),
              ),
            ),
            Expanded(
              child: switch (tab) {
                RightPaneTab.changes => ChangesTab(files: _changes),
                RightPaneTab.plan => ValueListenableBuilder<ChatHandle?>(
                  valueListenable: _scope.dataController.chatHandle,
                  builder: (context, handle, _) =>
                      PlanTab(items: handle?.view.items ?? const <ChatItem>[]),
                ),
                RightPaneTab.run => RunTab(
                  key: ValueKey<int?>(_scope.dataController.projectId),
                  projectId: _scope.dataController.projectId,
                  projectRoot: _scope.selectedProject?.path,
                  isPreview: _scope.runIsPreview,
                  devices: _scope.devicesController,
                  run: _scope.runController,
                  actions: _scope.runActionsController,
                  runConfig: _scope.runConfigController,
                  onSendError: _scope.sendRunErrorToAgent,
                  onAddWidget: _scope.addRunWidgetToMessage,
                  onOpenFile: (path, line) => _scope.openRunFile(path, line).ignore(),
                  onOpenFlutterSettings: _scope.openFlutterSettings,
                ),
              },
            ),
          ],
        );
      },
    );
  }
}

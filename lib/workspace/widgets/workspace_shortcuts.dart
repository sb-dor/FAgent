import 'package:flutter/services.dart';
import 'package:flutter_code_agent/code_view/models/code_view_state.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_data_controller.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:material_ui/material_ui.dart';

/// {@template workspace_shortcuts}
/// Window shortcuts: ⌘N starts a chat, ⌘K searches the chats, ⌘F finds in the open one, ⌃Tab and ⇧⌃Tab open the next and the
/// previous one of the sidebar, ⌘1, ⌘2 and ⌘3 show the chat, both or the code, ⌘P opens a file by name while the code is shown, ⌘\ toggles the sidebar, ⌘J the right
/// pane, ⌘; opens or closes a side question over the chat, ⌘, opens Settings and ⌘/ its list of keys, ⇧⌘M and ⇧⌘I open the menus of the mode and the
/// model of the chat, ⌘+ and ⌘− change the size of the window's contents and ⌘0 brings the usual one back, ⌘R hot reloads and ⇧⌘R hot restarts the running app (they do nothing
/// while it is not running), and Esc leaves Skills or Settings for the chat.
///
/// They are bound above the whole window, so they work while a text field has focus. Esc is bound
/// only on those screens, so the chat keeps it. A menu or dialog handles Esc before it gets here.
/// {@endtemplate}
class WorkspaceShortcuts extends StatelessWidget {
  /// {@macro workspace_shortcuts}
  const WorkspaceShortcuts({required this.child, super.key});

  /// The window.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = WorkspaceConfigInhWidget.of(context);
    return ListenableBuilder(
      listenable: scope.dataController,
      builder: (context, _) => CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.keyN, meta: true): scope.createChat,
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true): scope.openChatSearch,
          const SingleActivator(LogicalKeyboardKey.keyF, meta: true): scope.findInChat,
          const SingleActivator(LogicalKeyboardKey.keyO, control: true): scope.showNextFeedView,
          const SingleActivator(LogicalKeyboardKey.tab, control: true): () =>
              scope.openNeighbourChat(1),
          const SingleActivator(LogicalKeyboardKey.tab, control: true, shift: true): () =>
              scope.openNeighbourChat(-1),
          const SingleActivator(LogicalKeyboardKey.digit1, meta: true): () =>
              scope.setCodeMode(CodeViewMode.chat),
          const SingleActivator(LogicalKeyboardKey.digit2, meta: true): () =>
              scope.setCodeMode(CodeViewMode.both),
          const SingleActivator(LogicalKeyboardKey.digit3, meta: true): () =>
              scope.setCodeMode(CodeViewMode.code),
          const SingleActivator(LogicalKeyboardKey.keyP, meta: true): scope.openFileByName,
          const SingleActivator(LogicalKeyboardKey.backslash, meta: true): scope.toggleSidebar,
          const SingleActivator(LogicalKeyboardKey.keyJ, meta: true): () =>
              scope.toggleRightPane(windowWidth: MediaQuery.sizeOf(context).width),
          const SingleActivator(LogicalKeyboardKey.keyR, meta: true): scope.runLink.reload,
          const SingleActivator(LogicalKeyboardKey.keyR, meta: true, shift: true):
              scope.runLink.restart,
          const SingleActivator(LogicalKeyboardKey.comma, meta: true): () =>
              scope.dataController.openView(WorkspaceView.settings),
          const SingleActivator(LogicalKeyboardKey.slash, meta: true): () =>
              scope.dataController.openView(WorkspaceView.settings, section: 'shortcuts'),
          const SingleActivator(LogicalKeyboardKey.keyM, meta: true, shift: true): () =>
              scope.dataController.chatHandle.value?.openModeMenu?.call(),
          const SingleActivator(LogicalKeyboardKey.keyI, meta: true, shift: true): () =>
              scope.dataController.chatHandle.value?.openModelMenu?.call(),
          const SingleActivator(LogicalKeyboardKey.semicolon, meta: true): scope.toggleSideChat,
          // With and without ⇧: + is above = on most keyboards.
          const SingleActivator(LogicalKeyboardKey.equal, meta: true): () => scope.zoomBy(1),
          const SingleActivator(LogicalKeyboardKey.equal, meta: true, shift: true): () =>
              scope.zoomBy(1),
          const SingleActivator(LogicalKeyboardKey.add, meta: true): () => scope.zoomBy(1),
          const SingleActivator(LogicalKeyboardKey.add, meta: true, shift: true): () =>
              scope.zoomBy(1),
          const SingleActivator(LogicalKeyboardKey.numpadAdd, meta: true): () => scope.zoomBy(1),
          const SingleActivator(LogicalKeyboardKey.minus, meta: true): () => scope.zoomBy(-1),
          const SingleActivator(LogicalKeyboardKey.numpadSubtract, meta: true): () =>
              scope.zoomBy(-1),
          const SingleActivator(LogicalKeyboardKey.digit0, meta: true): scope.resetZoom,
          const SingleActivator(LogicalKeyboardKey.numpad0, meta: true): scope.resetZoom,
          if (scope.dataController.view != WorkspaceView.chat)
            const SingleActivator(LogicalKeyboardKey.escape): scope.dataController.backToChat,
        },
        // Something in the window must hold focus, or key events never reach the bindings above. A
        // scope, because a field that loses its focus to a click hands it to the nearest one.
        child: FocusScope(autofocus: true, skipTraversal: true, child: child),
      ),
    );
  }
}

import 'package:control/control.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/acp/session_problem.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/localization/error_text.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/agents/controller/agents_controller.dart';
import 'package:flutter_code_agent/agents/models/agent_info.dart';
import 'package:flutter_code_agent/app_settings/controller/app_settings_controller.dart';
import 'package:flutter_code_agent/app_settings/widgets/app_settings_config_widget.dart';
import 'package:flutter_code_agent/chat/controller/chat_controller.dart';
import 'package:flutter_code_agent/chat/controller/chat_login_methods_controller.dart';
import 'package:flutter_code_agent/chat/controller/chat_queue_controller.dart';
import 'package:flutter_code_agent/chat/controller/chat_recovery_controller.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/chat_view.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/chat/widgets/chat_feed.dart';
import 'package:flutter_code_agent/chat/widgets/chat_find_bar.dart';
import 'package:flutter_code_agent/chat/widgets/chat_problem_banner.dart';
import 'package:flutter_code_agent/chat/widgets/chat_queue_view.dart';
import 'package:flutter_code_agent/chat/widgets/chat_status_line.dart';
import 'package:flutter_code_agent/chat/widgets/chat_unsaved_files_bar.dart';
import 'package:flutter_code_agent/chat/widgets/chat_usage_meter.dart';
import 'package:flutter_code_agent/chat_draft/models/chat_draft.dart';
import 'package:flutter_code_agent/chat_draft/widgets/aside_bar.dart';
import 'package:flutter_code_agent/file_mention/controller/file_mention_controller.dart';
import 'package:flutter_code_agent/project_copy/models/chat_place.dart';
import 'package:flutter_code_agent/project_copy/widgets/project_copy_chip.dart';
import 'package:flutter_code_agent/project_copy/widgets/project_copy_gone.dart';
import 'package:flutter_code_agent/project_copy/widgets/project_copy_note.dart';
import 'package:flutter_code_agent/prompt_sending/models/composer_file.dart';
import 'package:flutter_code_agent/prompt_sending/models/composer_image.dart';
import 'package:flutter_code_agent/prompt_sending/models/run_mentions.dart';
import 'package:flutter_code_agent/prompt_sending/widgets/prompt_composer.dart';
import 'package:flutter_code_agent/session_config/models/config_option.dart';
import 'package:flutter_code_agent/session_config/widgets/bypass_gate_banner.dart';
import 'package:flutter_code_agent/session_config/widgets/composer_toolbar.dart';
import 'package:flutter_code_agent/shell_command/controller/shell_command_controller.dart';
import 'package:flutter_code_agent/shell_command/widgets/shell_command_bar.dart';
import 'package:flutter_code_agent/skills/controller/chat_skills_controller.dart';
import 'package:flutter_code_agent/skills/models/chat_skills.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_sidebar_footer.dart';
import 'package:material_ui/material_ui.dart';

/// {@template chat_screen}
/// Feed, problem banner, status line and composer of one chat.
///
/// While tickers are disabled (the chat is hidden) a new chat state builds nothing; what was built
/// last stays, and the chat catches up when it is shown.
/// {@endtemplate}
class ChatScreen extends StatefulWidget {
  /// {@macro chat_screen}
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late final _scope = ChatConfigInhWidget.of(context);

  /// What the chat state was last built into.
  Widget? _built;

  /// Enter or Esc for the latest waiting request: a permission is answered with its `allow_once`
  /// or `reject_once` option, a question accepted or skipped; `null` when there is nothing to
  /// answer.
  VoidCallback? _answerPending(ChatItem? pending, {required bool accept}) {
    switch (pending) {
      case final PermissionItem item:
        final option = accept ? item.acceptOption : item.rejectOption;
        return option == null
            ? null
            : () => _scope.answerPermission(item.requestId, option.optionId);
      case final QuestionItem item:
        return () => accept ? _scope.acceptQuestion(item) : _scope.skipQuestion(item);
      case _:
        return null;
    }
  }

  /// Whether the chat takes a prompt now.
  static bool _canSend(ChatView view) =>
      !view.bypassBlocked &&
      // A removed agent cannot take a message: it would be lost.
      view.problem?.kind != SessionProblemKind.removed &&
      switch (view.status) {
        SessionStatus.cold || SessionStatus.idle || SessionStatus.error => true,
        _ => false,
      };

  /// `null` where the window's settings are not around (tests of the chat alone).
  late final AppSettingsController? _settings = AppSettingsConfigInhWidget.maybeOf(context)
      ?.controller;

  @override
  Widget build(BuildContext context) {
    final shown = TickerMode.valuesOf(context).enabled;
    // Here too, not only in the window: a side chat finds in itself.
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _scope.openFind,
      },
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: StateConsumer<ChatController, ChatState>(
          controller: _scope.chatController,
          // The same instance again: its subtree is neither built nor laid out.
          builder: (context, state, _) =>
              shown ? _built = _buildChat(context, state) : _built ??= _buildChat(context, state),
        ),
      ),
    );
  }

  /// ⌥↑ and ⌥↓ go to the messages of the user. In a message that is being written they move the
  /// caret, as in any text.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => -1,
      LogicalKeyboardKey.arrowDown => 1,
      _ => 0,
    };
    final keyboard = HardwareKeyboard.instance;
    if (step == 0 ||
        event is KeyUpEvent ||
        !keyboard.isAltPressed ||
        keyboard.isShiftPressed ||
        keyboard.isMetaPressed ||
        keyboard.isControlPressed ||
        _isWriting) {
      return KeyEventResult.ignored;
    }
    _scope.feed.currentState?.goToPrompt(step);
    return KeyEventResult.handled;
  }

  /// Whether the keys belong to a text: the message once it has one, any other field always.
  bool get _isWriting {
    if (_scope.composerFocus.hasFocus) return _scope.textController.text.isNotEmpty;
    final field = FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<EditableText>();
    return field != null && !field.readOnly;
  }

  Widget _buildChat(BuildContext context, ChatState state) => switch (state) {
    Chat$CompletedState(:final view) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ListenableBuilder(
          listenable: _scope.findController,
          builder: (context, _) => _scope.findController.isOpen
              ? ChatFindBar(
                  controller: _scope.findController,
                  focusNode: _scope.findFocus,
                  onClose: _scope.closeFind,
                )
              : const SizedBox.shrink(),
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: Listenable.merge(<Listenable>[_scope.chatSkills, _scope.findController]),
            builder: (context, _) => ChatFeed(
              key: _scope.feed,
              items: view.items,
              onAnswerPermission: _scope.answerPermission,
              onRejectAndSay: _scope.rejectAndSay,
              projectRoot: _scope.projectRoot,
              onOpenChange: _scope.onOpenChange,
              onOpenLink: _scope.onOpenLink,
              skills: _scope.chatSkills.value,
              marked: _scope.findController.current,
              jump: _scope.findController.jumps,
              onOpenSkill: _scope.canOpenSkills ? (id) => _scope.openSkills(itemId: id) : null,
              keyboardRequestId: switch (view.pendingRequest) {
                PermissionItem(:final requestId) || QuestionItem(:final requestId) => requestId,
                _ => null,
              },
              questionActions: _scope.questionActions,
              onRestore: _scope.restoreFiles,
              canRestore: !view.status.isBusy,
            ),
          ),
        ),
        // Rebuilt when the agent's check finds its sign-in methods.
        StateConsumer<ChatLoginMethodsController, Map<String, List<AgentLoginMethod>>>(
          controller: _scope.loginMethodsController,
          builder: (context, methods, _) =>
              StateConsumer<ChatRecoveryController, ChatRecoveryState>(
                controller: _scope.recoveryController,
                builder: (context, recovery, _) =>
                    StateConsumer<ChatQueueController, ChatQueueState>(
                      controller: _scope.queueController,
                      builder: (context, queue, _) => ChatProblemBanner(
                        view: view,
                        busy: recovery is ChatRecovery$InProgressState,
                        loginFailed: recovery is ChatRecovery$ErrorState,
                        loginOutput: switch (recovery) {
                          ChatRecovery$InProgressState(:final output) => output,
                          ChatRecovery$ErrorState(:final output) => output,
                          _ => const <String>[],
                        },
                        loginMethods: methods[view.agentId] ?? const <AgentLoginMethod>[],
                        onRetry: _scope.retry,
                        onStartNewAgentSession: _scope.startNewAgentSession,
                        onForceStop: () => _scope.forceStop(view.agentId),
                        onLogin: (method) => _scope.login(view.agentId, method),
                        onCancelLogin:
                            recovery is ChatRecovery$InProgressState && recovery.cancellable
                            ? () => _scope.cancelLogin(view.agentId)
                            : null,
                        onRepeatPrompt: _scope.repeatPrompt,
                        onContinueAfterLimit: queue.resumesAt == null
                            ? _scope.continueAfterLimit
                            : null,
                      ),
                    ),
              ),
        ),
        ChatStatusLine(
          status: view.status,
          preparing: view.preparingTurn,
          asksQuestion: view.pendingQuestion != null,
        ),
        if (view.bypassBlocked) BypassGateBanner(onAllow: _scope.allowBypass),
        StateConsumer<ChatQueueController, ChatQueueState>(
          controller: _scope.queueController,
          builder: (context, queue, _) => ChatQueueView(
            items: queue.items,
            paused: queue.paused,
            resumesAt: queue.resumesAt,
            onEdit: _scope.editQueued,
            onRemove: _scope.removeQueued,
            // While the agent works "Send next" resumes the queue for the end of the turn.
            onSendNext: _canSend(view) || view.status.isBusy ? _scope.sendNextQueued : null,
            onSendNow: view.takesMessageNow ? _scope.sendQueuedNow : null,
          ),
        ),
        StateConsumer<ShellCommandController, ShellCommandState>(
          controller: _scope.commandController,
          builder: (context, state, _) => switch (state) {
            ShellCommand$InProgressState(:final command) => ShellCommandBar(
              command: command,
              onStop: _scope.commandController.stop,
            ),
            _ => const SizedBox.shrink(),
          },
        ),
        ValueListenableBuilder<int>(
          valueListenable: _scope.unsavedGate.held,
          builder: (context, held, _) => held == 0
              ? const SizedBox.shrink()
              : ChatUnsavedFilesBar(
                  count: held,
                  onSaveAll: () => _scope.unsavedGate.saveAll().ignore(),
                  onSendAnyway: () => _scope.unsavedGate.sendAnyway().ignore(),
                ),
        ),
        ValueListenableBuilder<ChatPlace?>(
          valueListenable: _scope.place,
          builder: (context, place, _) => place == null
              ? const SizedBox.shrink()
              : place.isGone
              ? ProjectCopyGone(onDelete: () => _scope.widget.onDelete?.call())
              : ProjectCopyNote(
                  place: place,
                  onDismiss: () => _scope.widget.onPlaceNoteClosed?.call(),
                ),
        ),
        ValueListenableBuilder<ChatDraft?>(
          valueListenable: _scope.aside,
          builder: (context, aside, _) => aside == null
              ? const SizedBox.shrink()
              : AsideBar(draft: aside, onBringBack: _scope.swapAside),
        ),
        // The switch in Settings hides the suggestion of an open chat at once.
        ListenableBuilder(
          listenable: Listenable.merge(<Listenable?>[
            _settings,
            _scope.place,
            _scope.promptHistoryController,
          ]),
          builder: (context, _) => _scope.place.value?.isGone ?? false
              ? const SizedBox.shrink()
              : StateConsumer<FileMentionController, FileMentionState>(
                  controller: _scope.fileMentionController,
                  builder: (context, _, _) => ValueListenableBuilder<RunMentions?>(
                    valueListenable: _scope.runContext,
                    builder: (context, runContext, _) => ValueListenableBuilder<ChatSkills>(
                      valueListenable: _scope.chatSkills,
                      builder: (context, chatSkills, _) =>
                          StateConsumer<ChatSkillsController, ChatSkillsState>(
                            controller: _scope.chatSkillsController,
                            builder: (context, chatSkillsState, _) =>
                                ValueListenableBuilder<List<ComposerImage>>(
                                  valueListenable: _scope.images,
                                  builder: (context, images, _) =>
                                      ValueListenableBuilder<List<ComposerFile>>(
                                        valueListenable: _scope.files,
                                        builder: (context, files, _) => PromptComposer(
                                          images: images,
                                          onRemoveImage: _scope.removeImage,
                                          files: files,
                                          onRemoveFile: _scope.removeFile,
                                          onPasteImage: _scope.pasteImage,
                                          runContext: runContext,
                                          onAppCommand: _scope.widget.onAppCommand,
                                          // The `/` menu offers the skills this chat has on.
                                          chatSkills: chatSkills.forChat(
                                            _scope.chatSkillsController.states,
                                          ),
                                          controller: _scope.textController,
                                          focusNode: _scope.composerFocus,
                                          canSend:
                                              _canSend(view) && _scope.place.value?.work == null,
                                          canStop:
                                              view.status == SessionStatus.running ||
                                              view.status == SessionStatus.awaitingPermission,
                                          stopping: view.status == SessionStatus.cancelling,
                                          busy: view.status.isBusy,
                                          suggestion: _settings?.settings.promptSuggestions ?? true
                                              ? view.suggestion
                                              : null,
                                          history: () => view.sentTexts,
                                          onQueue: _scope.queue,
                                          onSend: _scope.send,
                                          onCommand: _scope.runCommand,
                                          onStop: _scope.stop,
                                          mentionFiles: _scope.fileMentionController.files,
                                          onMentionStart: _scope.refreshFiles,
                                          earlierMessages: _scope.promptHistoryController.messages,
                                          onSearchEarlier: _scope.loadPromptHistory,
                                          isSearching: _scope.isSearchingEarlier,
                                          onPutAside: _scope.swapAside,
                                          commands: view.commands,
                                          onAcceptPending: _answerPending(
                                            view.pendingRequest,
                                            accept: true,
                                          ),
                                          onRejectPending: _answerPending(
                                            view.pendingRequest,
                                            accept: false,
                                          ),
                                          onPendingKey: switch (view.pendingQuestion) {
                                            final QuestionItem item => (
                                              event,
                                            ) => _scope.questionKey(item, event),
                                            _ => null,
                                          },
                                          onCycleMode:
                                              view.canChangeConfig &&
                                                  permissionModeOf(view.configOptions) != null
                                              ? _scope.cycleMode
                                              : null,
                                          trailing: ChatUsageMeter(usage: view.usage),
                                          toolbar: <Widget>[
                                            // Rebuilt when an agent's check changes its status.
                                            StateConsumer<AgentsController, AgentsState>(
                                              controller: _scope.agentsController,
                                              builder: (context, _, _) => ComposerToolbar(
                                                modeChipKey: _scope.modeChip,
                                                modelChipKey: _scope.modelChip,
                                                agentName: agentDisplayName(
                                                  view.agentId,
                                                  _scope.agentsController.agents,
                                                  Localization.of(context),
                                                ),
                                                agentId: view.agentId,
                                                agents: _scope.agentsController.agents,
                                                onAgentSelected: _scope.setAgent,
                                                agentLocked: !view.agentChangeable,
                                                place: switch (_scope.place.value) {
                                                  null => null,
                                                  final place => ProjectCopyChip(
                                                    place: place,
                                                    // A queued message links to files of the folder
                                                    // it was written in.
                                                    locked:
                                                        !view.agentChangeable ||
                                                        _scope
                                                            .queueController
                                                            .state
                                                            .items
                                                            .isNotEmpty,
                                                    onChanged: (copy) =>
                                                        _scope.widget.onPlaceChanged?.call(copy),
                                                  ),
                                                },
                                                options: view.configOptions,
                                                enabled: view.canChangeConfig,
                                                onChanged: _scope.setConfig,
                                                onAttach: _scope.attachFile,
                                                onMakeDefault: _scope.makeDefault,
                                                chatSkills: chatSkills,
                                                chatSkillStates: _scope.chatSkillsController.states,
                                                onToggleChatSkill: _scope.setChatSkill,
                                                onOpenSkillLibrary: _scope.canOpenSkills
                                                    ? _scope.openSkills
                                                    : null,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                ),
                          ),
                    ),
                  ),
                ),
        ),
      ],
    ),
    Chat$ErrorState(:final error) => Center(
      child: Text(errorText(Localization.of(context), error)),
    ),
    _ => const Center(child: CircularProgressIndicator()),
  };
}

import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:flutter_code_agent/_core/localization/error_text.dart';
import 'package:flutter_code_agent/_core/localization/generated/generated_localization.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/selector_chip.dart';
import 'package:flutter_code_agent/agents/controller/agents_controller.dart';
import 'package:flutter_code_agent/agents/models/agent_info.dart';
import 'package:flutter_code_agent/app_settings/controller/app_settings_controller.dart';
import 'package:flutter_code_agent/app_settings/data/app_settings_repository.dart';
import 'package:flutter_code_agent/app_settings/models/app_settings.dart';
import 'package:flutter_code_agent/app_settings/widgets/app_settings_config_widget.dart';
import 'package:flutter_code_agent/chat/controller/chat_controller.dart';
import 'package:flutter_code_agent/chat/controller/chat_login_methods_controller.dart';
import 'package:flutter_code_agent/chat/controller/chat_queue_controller.dart';
import 'package:flutter_code_agent/chat/controller/chat_recovery_controller.dart';
import 'package:flutter_code_agent/chat/controller/unsaved_files_gate.dart';
import 'package:flutter_code_agent/chat/data/chat_repository.dart';
import 'package:flutter_code_agent/chat/models/chat_handle.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/chat_view.dart';
import 'package:flutter_code_agent/chat/models/drop_classification.dart';
import 'package:flutter_code_agent/chat/models/feed_grouping.dart';
import 'package:flutter_code_agent/chat/models/queued_prompt.dart';
import 'package:flutter_code_agent/chat/widgets/chat_drop_target.dart';
import 'package:flutter_code_agent/chat/widgets/chat_feed.dart';
import 'package:flutter_code_agent/chat/widgets/chat_screen.dart';
import 'package:flutter_code_agent/chat/widgets/controllers/chat_find_data_controller.dart';
import 'package:flutter_code_agent/chat_draft/controller/chat_draft_controller.dart';
import 'package:flutter_code_agent/chat_draft/models/chat_draft.dart';
import 'package:flutter_code_agent/file_mention/controller/file_mention_controller.dart';
import 'package:flutter_code_agent/file_mention/data/project_files_repository.dart';
import 'package:flutter_code_agent/file_mention/models/file_mention.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/permission_request/controller/permission_answer_controller.dart';
import 'package:flutter_code_agent/permission_request/data/permission_answer_repository.dart';
import 'package:flutter_code_agent/project_copy/models/chat_place.dart';
import 'package:flutter_code_agent/project_trust/widgets/project_trust_dialog.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_code_agent/prompt_history/controller/prompt_history_controller.dart';
import 'package:flutter_code_agent/prompt_history/data/prompt_history_repository.dart';
import 'package:flutter_code_agent/prompt_sending/controller/prompt_sending_controller.dart';
import 'package:flutter_code_agent/prompt_sending/data/prompt_sending_repository.dart';
import 'package:flutter_code_agent/prompt_sending/models/composer_file.dart';
import 'package:flutter_code_agent/prompt_sending/models/composer_image.dart';
import 'package:flutter_code_agent/prompt_sending/models/prompt_attachment.dart';
import 'package:flutter_code_agent/prompt_sending/models/run_mentions.dart';
import 'package:flutter_code_agent/prompt_sending/models/skill_prompt.dart';
import 'package:flutter_code_agent/question_request/controller/question_answer_controller.dart';
import 'package:flutter_code_agent/question_request/data/question_answer_repository.dart';
import 'package:flutter_code_agent/question_request/widgets/controllers/question_draft.dart';
import 'package:flutter_code_agent/question_request/widgets/question_card.dart';
import 'package:flutter_code_agent/session_config/controller/session_config_controller.dart';
import 'package:flutter_code_agent/session_config/data/session_config_repository.dart';
import 'package:flutter_code_agent/session_config/models/config_option.dart';
import 'package:flutter_code_agent/session_config/models/config_roles.dart';
import 'package:flutter_code_agent/sessions/controller/session_agent_controller.dart';
import 'package:flutter_code_agent/sessions/data/sessions_repository.dart';
import 'package:flutter_code_agent/shell_command/controller/shell_command_controller.dart';
import 'package:flutter_code_agent/shell_command/controller/shell_command_registry.dart';
import 'package:flutter_code_agent/shell_command/models/shell_command.dart';
import 'package:flutter_code_agent/skills/controller/chat_skill_actions_controller.dart';
import 'package:flutter_code_agent/skills/controller/chat_skills_controller.dart';
import 'package:flutter_code_agent/skills/controller/skill_text_controller.dart';
import 'package:flutter_code_agent/skills/models/chat_skills.dart';
import 'package:flutter_code_agent/skills/models/knowledge_item.dart';
import 'package:flutter_code_agent/turn_restore/widgets/turn_restore_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:path/path.dart' as p;

/// Gives the chat widgets access to [ChatConfigWidgetState].
class ChatConfigInhWidget extends InheritedWidget {
  const ChatConfigInhWidget({super.key, required this.state, required super.child});

  final ChatConfigWidgetState state;

  static ChatConfigWidgetState of(BuildContext context) {
    final widget = context.getElementForInheritedWidgetOfExactType<ChatConfigInhWidget>()?.widget;
    assert(widget != null, 'ChatConfigInhWidget was not found in element tree');
    return (widget! as ChatConfigInhWidget).state;
  }

  @override
  bool updateShouldNotify(ChatConfigInhWidget oldWidget) => false;
}

/// Lets the user pick a file, starting in [initialDirectory]; `null` when they cancel.
typedef FilePicker = Future<String?> Function(String initialDirectory);

Future<String?> _pickWithDialog(String initialDirectory) async =>
    (await openFile(initialDirectory: initialDirectory))?.path;

/// Reads the image on the clipboard; `null` when it holds none (or holds text, which the field
/// pastes).
typedef ClipboardImageReader = Future<Uint8List?> Function();

Future<Uint8List?> _readPasteboardImage() async {
  // Copied text can come with a picture of itself (a PDF or TIFF of the selection): text wins.
  if (await Clipboard.hasStrings()) return null;
  return Pasteboard.image;
}

/// {@template chat_config_widget}
/// One chat: owns its controllers and the composer text.
/// {@endtemplate}
class ChatConfigWidget extends StatefulWidget {
  /// {@macro chat_config_widget}
  const ChatConfigWidget({
    required this.sessionId,
    required this.project,
    this.pickFile = _pickWithDialog,
    this.readClipboardImage = _readPasteboardImage,
    this.onHandle,
    this.onOpenChange,
    this.onOpenLink,
    this.runContext,
    this.onAppCommand,
    this.chatSkills = ChatSkills.empty,
    this.onOpenSkills,
    this.place,
    this.onPlaceChanged,
    this.onPlaceNoteClosed,
    this.onDelete,
    this.beforeFirstMessage,
    super.key,
  });

  /// `sessions.id`.
  final int sessionId;

  /// The chat's project (kept current by the workspace).
  final Project project;

  /// Opens the file dialog for the attach button.
  final FilePicker pickFile;

  /// Reads an image from the clipboard for ⌘V.
  final ClipboardImageReader readClipboardImage;

  /// Called with a [ChatHandle] for every new view of the chat, after the frame (never during
  /// build).
  final ValueChanged<ChatHandle>? onHandle;

  /// Called with the absolute, normalized path of the file when the user clicks an edit row in the feed;
  /// `null` leaves the row as a plain expander.
  final ValueChanged<String>? onOpenChange;

  /// Called with the address of a clicked link in an answer; `null` leaves links as text.
  final ValueChanged<String>? onOpenLink;

  /// What the running app offers the `@` menu of the composer; `null` offers nothing. May change
  /// while the chat is open.
  final RunMentions? runContext;

  /// An app command (`run`, `reload`, `restart`, `screenshot`) was chosen in the `/` menu of the
  /// composer; `null` leaves the commands as text.
  final ValueChanged<String>? onAppCommand;

  /// The skills of the chat's project for the 🧩 chip, the `/` menu and the skill lines of the
  /// feed. May change while the chat is open.
  final ChatSkills chatSkills;

  /// Shows the skill library: on the skill [itemId] when given, for the chat's project. `null`
  /// hides the 🧩 chip and leaves the skill lines of the feed plain.
  final void Function({String? itemId, int? projectId})? onOpenSkills;

  /// Where the chat works; `null` hides its chip. May change while the chat is open, and so may
  /// [project] with it, as long as the chat has not started.
  final ChatPlace? place;

  /// The user chose the copy (`true`) or the project (`false`) in the chip of the [place].
  final ValueChanged<bool>? onPlaceChanged;

  /// The user closed the note about the [place].
  final VoidCallback? onPlaceNoteClosed;

  /// The user wants to delete the chat, whose copy is gone.
  final VoidCallback? onDelete;

  /// Runs before the first message of the chat goes to the agent, with its text.
  final Future<void> Function(String message)? beforeFirstMessage;

  @override
  State<ChatConfigWidget> createState() => ChatConfigWidgetState();
}

class ChatConfigWidgetState extends State<ChatConfigWidget> {
  late final ChatController chatController;
  late final AgentsController agentsController;
  late final SessionAgentController sessionAgentController;
  late final ChatRecoveryController recoveryController;
  late final ChatLoginMethodsController loginMethodsController;
  late final PromptSendingController promptController;

  /// Runs the commands of the message field.
  late final ShellCommandController commandController;
  late final ShellCommandRegistry _commands;
  late final PermissionAnswerController permissionController;
  late final QuestionAnswerController questionController;
  late final SessionConfigController configController;
  late final FileMentionController fileMentionController;
  late final PromptHistoryController promptHistoryController;
  late final ChatSkillsController chatSkillsController;
  late final ChatSkillActionsController chatSkillActionsController;
  late final SkillTextController skillTextController;

  /// Keeps what stands in the composer for the next time the chat is open.
  late final ChatDraftController _draftController;

  /// The chat's message queue; it outlives this widget while it holds messages.
  late final ChatQueueController queueController;
  late final ChatQueueRegistry _queues;
  final TextEditingController textController = TextEditingController();
  final FocusNode composerFocus = FocusNode();

  /// `null` where the window's settings are not around (tests of the chat alone).
  late final AppSettingsController? _settings = AppSettingsConfigInhWidget.maybeOf(context)
      ?.controller;

  /// The search in the feed (⌘F).
  late final ChatFindDataController findController = ChatFindDataController(
    entries: () => groupFeed(
      _view?.items ?? const <ChatItem>[],
      view: _settings?.settings.feedView ?? FeedView.normal,
    ),
    projectRoot: () => projectRoot,
  );
  final FocusNode findFocus = FocusNode();

  /// The chips whose menus the window's shortcuts open.
  final GlobalKey<ChatFeedState> feed = GlobalKey<ChatFeedState>();
  final GlobalKey<SelectorChipState<String>> modeChip = GlobalKey<SelectorChipState<String>>();
  final GlobalKey<SelectorChipState<String>> modelChip = GlobalKey<SelectorChipState<String>>();

  /// The answers being made to open questions, by request id; they outlive their cards, which the
  /// feed drops when they are scrolled away.
  final Map<String, QuestionDraft> _questionDrafts = <String, QuestionDraft>{};

  /// What the question cards of the feed need.
  late final QuestionActions questionActions = QuestionActions(
    draftOf: questionDraft,
    onAccept: (item, field) => acceptQuestion(item, from: field.key),
    onAnswer: answerQuestion,
    onSkip: skipQuestion,
    onPicked: composerFocus.requestFocus,
  );

  /// Holds a message back while the project has files unsaved in the Code view.
  late final UnsavedFilesGate unsavedGate;

  /// The images that go with the next message (dropped or pasted), as chips of the composer.
  final ValueNotifier<List<ComposerImage>> images = ValueNotifier<List<ComposerImage>>(
    const <ComposerImage>[],
  );

  /// The files and folders from outside the project that go with the next message, as cards of
  /// the composer.
  final ValueNotifier<List<ComposerFile>> files = ValueNotifier<List<ComposerFile>>(
    const <ComposerFile>[],
  );

  /// What the user put aside with ⌃S; it comes back once another message has gone.
  final ValueNotifier<ChatDraft?> aside = ValueNotifier<ChatDraft?>(null);

  /// The field holds the words ⌃R looks for, not a message.
  final ValueNotifier<bool> isSearchingEarlier = ValueNotifier<bool>(false);

  /// [ChatConfigWidget.runContext], as something the composer can listen to.
  late final ValueNotifier<RunMentions?> runContext = ValueNotifier<RunMentions?>(
    widget.runContext,
  );

  /// [ChatConfigWidget.chatSkills], as something the composer can listen to. Equal skills do not
  /// notify, so a library that emits the same content again rebuilds nothing.
  late final ValueNotifier<ChatSkills> chatSkills = ValueNotifier<ChatSkills>(widget.chatSkills);

  /// [ChatConfigWidget.place], as something the composer can listen to.
  late final ValueNotifier<ChatPlace?> place = ValueNotifier<ChatPlace?>(widget.place);
  ChatView? _publishedView;
  bool _publishScheduled = false;

  int get sessionId => widget.sessionId;

  @override
  void initState() {
    super.initState();
    final dependencies = Dependencies.of(context);
    final hub = dependencies.agentHub;
    _queues = dependencies.chatQueues;
    queueController = _queues.acquire(sessionId);
    unsavedGate = UnsavedFilesGate(
      files: dependencies.codeViews,
      projectId: () => widget.project.id,
    );
    chatController = ChatController(repository: ChatRepositoryImpl(hub: hub));
    chatController
      ..addListener(_schedulePublish)
      ..addListener(_forgetClosedQuestions)
      ..addListener(findController.refresh)
      ..open(sessionId);
    // Another view of the feed has other rows.
    _settings?.addListener(findController.refresh);
    queueController.follow();
    agentsController = AgentsController(repository: dependencies.agentsRepository)..watch();
    sessionAgentController = SessionAgentController(
      repository: SessionsRepositoryImpl(
        database: dependencies.database,
        hub: hub,
        queuedChats: dependencies.chatQueues,
      ),
    )..addListener(_onAgentChanged);
    recoveryController = ChatRecoveryController(
      chat: ChatRepositoryImpl(hub: hub),
      agents: dependencies.agentsRepository,
    );
    loginMethodsController = ChatLoginMethodsController(repository: dependencies.agentsRepository)
      ..watch();
    promptController = PromptSendingController(repository: PromptSendingRepositoryImpl(hub: hub))
      ..addListener(_onPromptState);
    _commands = dependencies.shellCommands;
    commandController = _commands.acquire(sessionId)..addListener(_takeCommandResult);
    // Not within the change itself: the field is still busy with it.
    void takeLater() => scheduleMicrotask(_takeCommandResult);
    textController.addListener(takeLater);
    isSearchingEarlier.addListener(takeLater);
    permissionController = PermissionAnswerController(
      repository: PermissionAnswerRepositoryImpl(hub: hub),
    );
    questionController = QuestionAnswerController(
      repository: QuestionAnswerRepositoryImpl(hub: hub),
    );
    configController = SessionConfigController(
      repository: SessionConfigRepositoryImpl(hub: hub),
      settings: AppSettingsRepositoryImpl(database: dependencies.database),
    );
    promptHistoryController = PromptHistoryController(
      repository: PromptHistoryRepositoryImpl(database: dependencies.database),
    );
    fileMentionController = FileMentionController(
      repository: ProjectFilesRepositoryImpl(environment: dependencies.shellEnvironment),
    );
    chatSkillsController = ChatSkillsController(repository: dependencies.chatSkillsRepository);
    // Only the 🧩 chip shows the choices, so a chat without the chip does not watch them.
    if (canOpenSkills) chatSkillsController.watch(sessionId);
    chatSkillActionsController = ChatSkillActionsController(
      repository: dependencies.chatSkillsRepository,
    );
    skillTextController = SkillTextController(repository: dependencies.skillsRepository);
    _draftController =
        ChatDraftController(repository: dependencies.chatDraftsRepository, sessionId: sessionId)
          ..addListener(_onDraftLoaded)
          ..load();
  }

  @override
  void dispose() {
    _settings?.removeListener(findController.refresh);
    _draftController
      ..removeListener(_onDraftLoaded)
      ..dispose();
    chatController
      ..removeListener(_schedulePublish)
      ..removeListener(_forgetClosedQuestions)
      ..removeListener(findController.refresh)
      ..dispose();
    // The queue keeps sending into this chat while it holds messages.
    _queues.release(sessionId);
    recoveryController.dispose();
    agentsController.dispose();
    sessionAgentController
      ..removeListener(_onAgentChanged)
      ..dispose();
    loginMethodsController.dispose();
    promptController
      ..removeListener(_onPromptState)
      ..dispose();
    commandController.removeListener(_takeCommandResult);
    // A command that runs goes on.
    _commands.release(sessionId);
    permissionController.dispose();
    questionController.dispose();
    for (final draft in _questionDrafts.values) {
      draft.dispose();
    }
    configController.dispose();
    fileMentionController.dispose();
    promptHistoryController.dispose();
    chatSkillsController.dispose();
    chatSkillActionsController.dispose();
    skillTextController.dispose();
    unsavedGate.dispose();
    textController.dispose();
    composerFocus.dispose();
    findController.dispose();
    findFocus.dispose();
    images.dispose();
    files.dispose();
    aside.dispose();
    isSearchingEarlier.dispose();
    _returnTimer?.cancel();
    runContext.dispose();
    chatSkills.dispose();
    place.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ChatConfigWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    runContext.value = widget.runContext;
    chatSkills.value = widget.chatSkills;
    place.value = widget.place;
    if (oldWidget.project.path != widget.project.path) refreshFiles();
    if (canOpenSkills) chatSkillsController.watch(sessionId);
  }

  /// The draft of the last time goes into the composer, unless the user was faster; from now on its
  /// changes are kept.
  void _onDraftLoaded() {
    if (_draftController.state case ChatDraft$LoadedState(:final draft)) {
      if (textController.text.isEmpty) {
        textController.value = TextEditingValue(
          text: draft.text,
          selection: TextSelection.collapsed(offset: draft.text.length),
        );
      }
      if (images.value.isEmpty) images.value = draft.images;
      if (files.value.isEmpty) files.value = draft.files;
      aside.value = draft.aside;
      Listenable.merge(<Listenable>[textController, images, files, aside]).addListener(_keepDraft);
      _keepDraft();
      _takeCommandResult();
    }
  }

  void _keepDraft() => _draftController.save(
    ChatDraft(
      text: textController.text,
      images: images.value,
      files: files.value,
      aside: aside.value,
    ),
  );

  /// Puts what stands in the field aside and what was put aside into the field.
  void swapAside() {
    if (_sending || _queueing || _draftController.state is! ChatDraft$LoadedState) return;
    final current = ChatDraft(text: textController.text, images: images.value, files: files.value);
    final back = aside.value ?? ChatDraft.empty;
    if (current.isEmpty && back.isEmpty) return;
    textController.value = TextEditingValue(
      text: back.text,
      selection: TextSelection.collapsed(offset: back.text.length),
    );
    images.value = back.images;
    files.value = back.files;
    aside.value = current.isEmpty ? null : current;
    composerFocus.requestFocus();
  }

  bool get _isFieldEmpty =>
      textController.text.isEmpty && images.value.isEmpty && files.value.isEmpty;

  /// A message has gone, or was refused and still stands in the field.
  void _bringAsideBack() {
    if (!mounted || aside.value == null || !_isFieldEmpty) return;
    swapAside();
    _returned = textController.text;
    _returnTimer?.cancel();
    _returnTimer = Timer(const Duration(milliseconds: 800), () => _returned = null);
  }

  /// The text that came back by itself a moment ago. A second Enter was meant for the message
  /// before it: it must not send this one, or run it as a command.
  String? _returned;
  Timer? _returnTimer;

  bool get _hasJustReturned => _returned != null && _returned == textController.text;

  /// The chat's agent was changed: the hub forgot the chat's runtime state, so it is loaded again;
  /// a refused change is told to the user.
  void _onAgentChanged() {
    switch (sessionAgentController.state) {
      case SessionAgent$CompletedState(:final sessionId) when sessionId == this.sessionId:
        chatController.open(sessionId, keepView: true);
        queueController.follow();
      case SessionAgent$ErrorState(:final error):
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              Localization.of(context)
                  .agentActionFailed(errorText(Localization.of(context), error)),
            ),
          ),
        );
      case _:
    }
  }

  /// Makes [agentId] run this chat; only possible before the first message.
  void setAgent(String agentId) => sessionAgentController.set(sessionId, agentId);

  /// Whether the skill library can be shown from the chat.
  bool get canOpenSkills => widget.onOpenSkills != null;

  /// Shows the skill library for the chat's project, on the skill [itemId] when given.
  void openSkills({String? itemId}) =>
      widget.onOpenSkills?.call(itemId: itemId, projectId: widget.project.settingsId);

  /// Lets the user bring the files back to before [item]: the changed files of a turn, or an
  /// earlier restore.
  void restoreFiles(ChatItem item) => TurnRestoreDialog.show(
    context,
    sessionId: sessionId,
    seq: item.seq,
    isUndo: item is RestoredFilesItem,
  ).ignore();

  /// Turns [skill] on or off for this chat only.
  void setChatSkill(ChatSkill skill, {required bool enabled}) => chatSkillActionsController.set(
    sessionId,
    skill.id,
    enabled: enabled,
    projectEnabled: skill.enabled,
  );

  /// Hands the latest view to [ChatConfigWidget.onHandle] once the frame is done; several views
  /// in one frame publish only the last.
  void _schedulePublish() {
    if (_publishScheduled || widget.onHandle == null) return;
    _publishScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _publishScheduled = false;
      final view = _view;
      final onHandle = widget.onHandle;
      if (!mounted || view == null || onHandle == null || identical(view, _publishedView)) return;
      _publishedView = view;
      onHandle(
        ChatHandle(
          sessionId: sessionId,
          view: view,
          insertDraft: insertDraft,
          focusComposer: composerFocus.requestFocus,
          hasDraft: () =>
              mounted &&
              (textController.text.trim().isNotEmpty ||
                  images.value.isNotEmpty ||
                  files.value.isNotEmpty),
          openModeMenu: () => modeChip.currentState?.open().ignore(),
          openFind: openFind,
          openModelMenu: () => modelChip.currentState?.open().ignore(),
        ),
      );
    });
  }

  /// Opens the search in the feed; an open one gets the caret back.
  void openFind() {
    findController.open();
    findFocus.requestFocus();
  }

  /// Closes the search; the caret goes to the composer.
  void closeFind() {
    findController.close();
    composerFocus.requestFocus();
  }

  /// Appends [text] to the composer, after a blank line when it already holds something, puts
  /// the caret at the end and focuses the composer.
  void insertDraft(String text) {
    if (!mounted) return;
    final existing = textController.text;
    final combined = existing.isEmpty ? asPlainMessage(text) : '$existing\n\n$text';
    textController.value = TextEditingValue(
      text: combined,
      selection: TextSelection.collapsed(offset: combined.length),
    );
    composerFocus.requestFocus();
  }

  /// Tells the owner that the user opened the edit of [path]; `null` when nobody listens.
  ValueChanged<String>? get onOpenChange => widget.onOpenChange;

  /// Opens a link of an answer; `null` when nobody listens.
  ValueChanged<String>? get onOpenLink => widget.onOpenLink;

  /// Refreshes the file list (the agent may have added files).
  void refreshFiles() => fileMentionController.load(widget.project.path);

  /// Reads the messages ⌃R looks through.
  void loadPromptHistory() => promptHistoryController.load(widget.project.id);

  /// The links to the files [text] mentions: project files, and the screenshots the run offers
  /// (they live in `.dart_tool`, outside the file list). Only files that are still inside the
  /// project count.
  Future<List<PromptAttachment>> resourcesFor(String text) async {
    final known = <String>{...fileMentionController.files, ...?runContext.value?.attachable};
    final mentioned = await fileMentionController.insideProject(
      widget.project.path,
      mentionedFiles(text, known),
    );
    return projectFileLinks(widget.project.path, mentioned);
  }

  /// The skills this chat works with: the ones on for its project, minus the ones the chat turned
  /// off.
  ChatSkills get skillsOfChat => chatSkills.value.forChat(chatSkillsController.states);

  /// What goes to the agent for the composer [text]: the text and the attachments beside it.
  ///
  /// A leading `/<name>` of a built-in or user skill that is on for the chat sends the rest of the
  /// text (or `Use the <name> skill.`) with `SKILL.md` embedded: the agent does not find those
  /// skills on disk. The project's own skills (`.claude/skills`) and every other text go as typed,
  /// as does a command whose `SKILL.md` cannot be read. Links to the mentioned files follow
  /// ([resourcesFor]). The composer's [files] and [images] are not in it.
  Future<({String text, List<PromptAttachment> attachments})> promptFor(String text) async {
    final attachments = await resourcesFor(text);
    final command = leadingCommand(text);
    final skill = command == null ? null : skillsOfChat.runnable(command.name);
    if (command == null || skill == null || skill.source == SkillSource.project) {
      return (text: text, attachments: attachments);
    }
    final String markdown;
    try {
      markdown = await skillTextController.read(skill.id, projectRoot: projectRoot);
    } on Object {
      return (text: text, attachments: attachments);
    }
    return (
      text: skillPromptText(skill.name, command.rest),
      attachments: <PromptAttachment>[PromptSkill(skill.name, markdown), ...attachments],
    );
  }

  /// Takes the message [typed] out of the composer, with its images and cards; what the user added
  /// while it was prepared stays. `null` when the chat is gone by then.
  Future<QueuedPrompt?> _takeMessage(String typed) async {
    isSearchingEarlier.value = false;
    final attached = images.value;
    final cards = files.value;
    // The images and cards are kept as such; their blocks are built when the message goes.
    final prompt = await promptFor(typed);
    if (!mounted) return null;
    final text = textController.text;
    final at = text.indexOf(typed);
    final rest = at < 0 ? text : text.replaceRange(at, at + typed.length, '').trim();
    textController.value = TextEditingValue(
      text: rest,
      selection: TextSelection.collapsed(offset: rest.length),
    );
    _clearImages(attached);
    _clearFiles(cards);
    return QueuedPrompt(
      text: prompt.text,
      resources: prompt.attachments,
      draft: prompt.text == typed ? null : typed,
      images: attached,
      files: cards,
    );
  }

  /// Takes [sent] out of [files]; one added while the message was prepared stays.
  void _clearFiles(List<ComposerFile> sent) {
    if (sent.isEmpty) return;
    files.value = <ComposerFile>[
      for (final file in files.value)
        if (!sent.contains(file)) file,
    ];
  }

  /// Adds [file] as a card; one already there is not added twice.
  void _addFile(ComposerFile file) {
    if (files.value.contains(file)) return;
    files.value = <ComposerFile>[...files.value, file];
  }

  /// Takes the card [file] out (its ✕).
  void removeFile(ComposerFile file) => files.value = <ComposerFile>[
    for (final kept in files.value)
      if (kept != file) kept,
  ];

  /// Takes [sent] out of [images]; one added while the message was prepared stays.
  void _clearImages(List<ComposerImage> sent) {
    if (sent.isEmpty) return;
    images.value = <ComposerImage>[
      for (final image in images.value)
        if (!sent.contains(image)) image,
    ];
  }

  /// The images cannot go to the chat's agent: says so and returns `true`.
  bool _refuseImagesForAgent() {
    if (images.value.isEmpty || _agentAcceptsImages) return false;
    _tell(Localization.of(context).imagesNotAccepted);
    return true;
  }

  /// Whether the chat is on its way into a copy of the project or out of it: a message would go to
  /// the wrong folder.
  bool get _isMoving => place.value?.work != null;

  /// Sends the composer text ([promptFor]); the first prompt in a folder asks for trust.
  Future<void> send() async {
    final text = textController.text.trim();
    // Images or cards alone are a message too.
    if ((text.isEmpty && images.value.isEmpty && files.value.isEmpty) ||
        _isMoving ||
        _sending ||
        _hasJustReturned ||
        _refuseImagesForAgent()) {
      return;
    }
    // The one before is still on its way, which the chat may not show yet: this one would be lost.
    if (promptController.isProcessing) return queue();
    if (unsavedGate.hold(send)) return;
    _sending = true;
    try {
      if (!widget.project.isTrusted) {
        final trusted = await ProjectTrustDialog.show(context, widget.project);
        if (!trusted || !mounted) return;
      }
      await _beforeFirstMessage(text);
      if (!mounted) return;
      final sent = await _takeMessage(text);
      if (sent == null) return;
      _sent = sent;
      promptController.send(sessionId, sent.text, attachments: sent.attachments);
      // The user wants to see what comes of it.
      feed.currentState?.goToEnd();
    } finally {
      _sending = false;
      _bringAsideBack();
      _takeCommandResult();
    }
  }

  /// [send] is preparing a message.
  bool _sending = false;

  Future<void> _beforeFirstMessage(String text) async {
    if (_view?.agentChangeable ?? false) await widget.beforeFirstMessage?.call(text);
  }

  /// Runs [command] of the user in the folder of the chat; while another one runs it waits in the
  /// field.
  void runCommand(String command) {
    if (_isMoving || _hasJustReturned || commandController.state is ShellCommand$InProgressState) {
      return;
    }
    textController.clear();
    // The result of the one before may have waited for this one to leave the field.
    _takeCommandResult();
    commandController.run(command, folder: widget.project.path);
  }

  /// What a command printed goes above the text that was written meanwhile. It waits while the
  /// field is about to be cleared for a message or holds the words of a search, and while the next command stands there: under an
  /// output it would be a message.
  void _takeCommandResult() {
    if (!mounted ||
        _sending ||
        _queueing ||
        isSearchingEarlier.value ||
        _draftController.state is! ChatDraft$LoadedState ||
        commandController.state is ShellCommand$InProgressState ||
        commandController.state is ShellCommand$InitialState ||
        shellCommandOf(textController.text) != null) {
      return;
    }
    switch (commandController.take()) {
      case ShellCommand$CompletedState(:final result):
        final block = '${result.forMessage()}\n\n';
        final value = textController.value;
        final at = value.selection.isValid
            ? value.selection
            : const TextSelection.collapsed(offset: 0);
        textController.value = TextEditingValue(
          text: '$block${value.text}',
          selection: TextSelection(
            baseOffset: at.baseOffset + block.length,
            extentOffset: at.extentOffset + block.length,
          ),
        );
      case ShellCommand$ErrorState(:final command, :final error):
        if (textController.text.isEmpty) {
          textController.value = TextEditingValue(
            text: '!$command',
            selection: TextSelection.collapsed(offset: command.length + 1),
          );
        }
        final localization = Localization.of(context);
        _tell(localization.shellCommandNotStarted(errorText(localization, error)));
      case _:
    }
  }

  /// The message [send] gave to the agent, until its turn is over.
  QueuedPrompt? _sent;

  /// A message the agent never got (it did not start, it needs the user to sign in) comes back: into
  /// the field, or in front of the queue when the field is taken.
  void _onPromptState() {
    final state = promptController.state;
    final sent = _sent;
    if (state is PromptSending$InProgressState || sent == null) return;
    _sent = null;
    // The banner that asks for the consent sends it.
    if (state is! PromptSending$ErrorState || state.error is BypassNotAllowedException) return;
    if (_isFieldEmpty) {
      _putIntoField(sent);
    } else {
      queueController.giveBack(sent);
    }
  }

  void _putIntoField(QueuedPrompt prompt) {
    if (prompt.typed.isNotEmpty) insertDraft(prompt.typed);
    files.value = prompt.files;
    images.value = prompt.images;
  }

  /// Queues the composer text ([promptFor], as it is now) to go after the running turn; the
  /// first prompt in a folder asks for trust.
  Future<void> queue() async {
    final draft = textController.text.trim();
    // A second ⌘↵ while the first is being prepared would queue the same text again.
    if ((draft.isEmpty && images.value.isEmpty && files.value.isEmpty) ||
        _isMoving ||
        _queueing ||
        _hasJustReturned ||
        _refuseImagesForAgent()) {
      return;
    }
    if (unsavedGate.hold(queue)) return;
    _queueing = true;
    try {
      if (!widget.project.isTrusted) {
        final trusted = await ProjectTrustDialog.show(context, widget.project);
        if (!trusted || !mounted) return;
      }
      await _beforeFirstMessage(draft);
      if (!mounted) return;
      final message = await _takeMessage(draft);
      if (message != null) queueController.add(message);
    } finally {
      _queueing = false;
      _bringAsideBack();
      _takeCommandResult();
    }
  }

  /// [queue] is preparing a message.
  bool _queueing = false;

  /// Takes the queued message at [index] out of the queue and back into the composer, its images
  /// back into the chips. What stands in the composer is put aside; when something is aside
  /// already, the message stays in the queue.
  void editQueued(int index) {
    // A message on its way clears the field.
    if (_sending || _queueing || _draftController.state is! ChatDraft$LoadedState) return;
    if (!_isFieldEmpty) {
      if (aside.value != null) return _tell(Localization.of(context).queueEditNoPlace);
      swapAside();
    }
    final prompt = queueController.edit(index);
    if (prompt != null) _putIntoField(prompt);
  }

  void removeQueued(int index) => queueController.remove(index);

  /// The agent goes on where the limit of the plan stopped it, once that ends.
  void continueAfterLimit() {
    final end = _view?.problem?.limitEndsAt;
    if (end == null) return;
    queueController.continueAfter(
      end,
      QueuedPrompt(
        text: Localization.of(context).limitContinuePrompt,
        resources: const <PromptAttachment>[],
      ),
    );
  }

  void sendNextQueued() => queueController.sendNext();

  /// Puts the queued message at [index] into the running turn.
  void sendQueuedNow(int index) => queueController.sendNow(index);

  /// Stops the turn; its end pauses the queue.
  void stop() {
    queueController.pauseAfterStop();
    promptController.stop(sessionId).ignore();
  }

  void forceStop(String agentId) => promptController.forceStop(agentId).ignore();

  void repeatPrompt() => promptController.repeat(sessionId);

  void answerPermission(String requestId, String optionId) =>
      permissionController.answer(sessionId: sessionId, requestId: requestId, optionId: optionId);

  /// Declines [item] with its `reject_once` option (never a standing `reject_always`) and moves
  /// the caret to the composer, so the user can tell the agent what to do instead.
  void rejectAndSay(PermissionItem item) {
    final reject = item.rejectOption;
    if (reject == null) return;
    answerPermission(item.requestId, reject.optionId);
    composerFocus.requestFocus();
  }

  /// The answer being made to [item].
  QuestionDraft questionDraft(QuestionItem item) =>
      _questionDrafts[item.requestId] ??= QuestionDraft(item.form);

  /// Lets go of the answers to questions that are closed: one can hold a secret.
  void _forgetClosedQuestions() {
    if (_questionDrafts.isEmpty) return;
    final open = <String>{
      for (final item in _view?.items ?? const <ChatItem>[])
        if (item is QuestionItem && item.state == QuestionState.pending) item.requestId,
    };
    // Not disposed: until the next frame the card is still there and may be clicked.
    _questionDrafts.removeWhere((requestId, _) => !open.contains(requestId));
  }

  /// Enter on [item], in the text of its field [from] or outside of the card: goes to its next
  /// question, after the last one sends the answer.
  void acceptQuestion(QuestionItem item, {String? from}) {
    switch (questionDraft(item).advance(from: from)) {
      case QuestionStep.ready:
        answerQuestion(item);
      case QuestionStep.moved when from != null:
        // The keys pick from the empty composer, in the latest request only. Elsewhere the next
        // Enter would send the user's draft or answer another request.
        if (textController.text.isEmpty && _view?.pendingQuestion?.requestId == item.requestId) {
          composerFocus.requestFocus();
        } else {
          FocusManager.instance.primaryFocus?.unfocus();
        }
      case QuestionStep.moved || QuestionStep.incomplete:
        break;
    }
  }

  /// Sends the answer to [item] as it is now.
  void answerQuestion(QuestionItem item) {
    final draft = questionDraft(item);
    if (!draft.canAnswer) return;
    questionController.answer(
      sessionId: sessionId,
      requestId: item.requestId,
      content: draft.content,
    );
    composerFocus.requestFocus();
  }

  /// Declines [item]: the agent goes on without an answer.
  void skipQuestion(QuestionItem item) =>
      questionController.answer(sessionId: sessionId, requestId: item.requestId, content: null);

  /// A key pressed in the empty composer while [item] waits: ↑ ↓ and the digits pick an option,
  /// Space toggles one of several. Returns whether the key was used.
  bool questionKey(QuestionItem item, KeyEvent event) {
    final draft = questionDraft(item);
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) return draft.move(1);
    if (key == LogicalKeyboardKey.arrowUp) return draft.move(-1);
    final digit = int.tryParse(key.keyLabel.replaceFirst('Numpad ', ''));
    // A held key toggles once. It got here because its first press was used: an unused one would
    // have put its character into the field.
    if (event is KeyRepeatEvent) return digit != null || key == LogicalKeyboardKey.space;
    if (key == LogicalKeyboardKey.space) return draft.toggleHighlighted();
    return digit != null && draft.pickNumber(digit);
  }

  /// Folder of the chat's project.
  String get projectRoot => widget.project.path;

  void retry() => recoveryController.retry(sessionId);

  void setConfig(String configId, Object value) => configController.set(sessionId, configId, value);

  ChatView? get _view => switch (chatController.state) {
    Chat$CompletedState(:final view) => view,
    _ => null,
  };

  /// Switches to the next permission mode (Shift+Tab); never to `bypassPermissions`.
  void cycleMode() {
    final view = _view;
    if (view == null || !view.canChangeConfig) return;
    final mode = permissionModeOf(view.configOptions);
    final next = mode == null ? null : nextCycleMode(mode);
    if (mode != null && next != null) setConfig(mode.id, next);
  }

  /// Stores the chat's model, effort and mode as the start of new chats of its agent.
  void makeDefault() {
    final view = _view;
    if (view != null) configController.saveDefaults(view.agentId, defaultsOf(view.configOptions));
  }

  /// Lets the user pick a file and inserts `@path` at the caret. Only files inside the project
  /// can be mentioned.
  Future<void> attachFile() async {
    final root = widget.project.path;
    final picked = await widget.pickFile(root);
    if (picked == null || !mounted) return;
    final relative = p.relative(picked, from: root);
    final inside = await fileMentionController.insideProject(root, <String>[relative]);
    if (!mounted) return;
    if (inside.isEmpty) {
      _tell(Localization.of(context).attachOutsideProject);
      return;
    }
    _insertAtCaret('@${inside.single}');
    // The file list decides at send time which mentions become attachments.
    refreshFiles();
    composerFocus.requestFocus();
  }

  /// Puts [inserted] at the caret (in place of the selection), with a space before and after it
  /// unless one is already there, and moves the caret behind it and the space after it.
  void _insertAtCaret(String inserted) {
    final text = textController.text;
    final selection = textController.selection;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;
    final space = RegExp(r'\s');
    final before = start > 0 && !space.hasMatch(text[start - 1]) ? ' ' : '';
    final spaceFollows = end < text.length && space.hasMatch(text[end]);
    final piece = '$before$inserted${spaceFollows ? '' : ' '}';
    textController.value = TextEditingValue(
      text: text.replaceRange(start, end, piece),
      // The caret goes past the space that was already there, as past the one added.
      selection: TextSelection.collapsed(offset: start + piece.length + (spaceFollows ? 1 : 0)),
    );
  }

  /// Files and folders dropped on the chat: project ones become `@mentions` and outside ones
  /// their absolute path, at the caret in drop order; images become chips.
  Future<void> drop(List<String> paths) async {
    final dropped = classifyDrop(paths, projectRoot: projectRoot);
    final texts = <String>[for (final path in dropped) ?path.text];
    if (texts.isNotEmpty) _insertAtCaret(texts.join(' '));
    if (dropped.any((path) => path is DropMention)) refreshFiles();
    for (final path in dropped) {
      if (path case DropAbsolute(:final path, :final folder)) {
        _addFile(ComposerFile(path: path, folder: folder));
      }
    }
    composerFocus.requestFocus();
    await _attachImageFiles(<String>[
      for (final path in dropped)
        if (path is DropImage) path.path,
    ]);
  }

  /// Adds the image files at [paths] as chips; the first refusal is told in one line.
  Future<void> _attachImageFiles(List<String> paths) async {
    if (paths.isEmpty) return;
    final localization = Localization.of(context);
    String? refusal;
    for (final path in paths) {
      final name = p.basename(path);
      String? reason;
      try {
        final file = File(path);
        reason = _imageRefusal(localization, name, await file.length());
        if (reason == null) {
          final image = await ComposerImage.of(
            name: name,
            mimeType: composerImageType(path)!,
            bytes: await file.readAsBytes(),
          );
          if (!mounted) return;
          reason = _addImage(localization, image);
        }
        // A missing file, or one the engine cannot decode.
      } on Exception {
        reason = localization.imageUnreadable(name);
      }
      refusal ??= reason;
    }
    if (refusal != null && mounted) _tell(refusal);
  }

  /// ⌘V in the composer: the clipboard's image, if it holds one, becomes a chip.
  Future<void> pasteImage() async {
    final Uint8List? bytes;
    try {
      bytes = await widget.readClipboardImage();
    } on Object {
      return;
    }
    if (bytes == null || !mounted) return;
    const name = 'clipboard.png';
    final localization = Localization.of(context);
    // Checked before the thumbnail is made: a refused image is not decoded.
    var refusal = _imageRefusal(localization, name, bytes.length);
    if (refusal == null) {
      try {
        final image = await ComposerImage.of(name: name, mimeType: 'image/png', bytes: bytes);
        if (!mounted) return;
        refusal = _addImage(localization, image);
      } on Exception {
        refusal = localization.imageUnreadable(name);
      }
    }
    if (refusal != null && mounted) _tell(refusal);
  }

  /// Takes the chip of the image at [index] away.
  void removeImage(int index) {
    final list = images.value;
    if (index < 0 || index >= list.length) return;
    images.value = <ComposerImage>[...list]..removeAt(index);
  }

  /// The chat's agent takes images; an agent the app knows nothing about is not held back.
  bool get _agentAcceptsImages {
    final agentId = _view?.agentId;
    return agentsController.agents
            .where((agent) => agent.id == agentId)
            .firstOrNull
            ?.acceptsImages ??
        true;
  }

  /// Why an image of [size] bytes cannot be added now; `null` when it can.
  String? _imageRefusal(GeneratedLocalization localization, String name, int size) {
    if (!_agentAcceptsImages) return localization.imagesNotAccepted;
    if (images.value.length >= kMaxComposerImages) {
      return localization.imageLimit(kMaxComposerImages);
    }
    if (size > kMaxComposerImageBytes) {
      return localization.imageTooLarge(name, kMaxComposerImageBytes ~/ (1024 * 1024));
    }
    return null;
  }

  /// Adds [image] unless [_imageRefusal] says no; returns the refusal.
  String? _addImage(GeneratedLocalization localization, ComposerImage image) {
    final refusal = _imageRefusal(localization, image.name, image.bytes.length);
    if (refusal == null) images.value = <ComposerImage>[...images.value, image];
    return refusal;
  }

  /// One line at the bottom of the window.
  void _tell(String message) =>
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));

  /// Allows bypass for this chat and sends the prompt that was held back.
  Future<void> allowBypass() async {
    await configController.acknowledgeBypass(sessionId);
    if (chatController.state case Chat$CompletedState(:final view) when view.canRetryPrompt) {
      repeatPrompt();
    }
  }

  /// Signs [agentId] in with [methodId]; a browser or key sign-in can be cancelled.
  void login(String agentId, String methodId) {
    final method = loginMethodsController
        .methodsOf(agentId)
        .where((m) => m.id == methodId)
        .firstOrNull;
    recoveryController.login(
      agentId,
      methodId,
      cancellable: method != null && method.kind != AgentLoginKind.terminal,
    );
  }

  /// Stops the running browser or key sign-in of [agentId].
  void cancelLogin(String agentId) => recoveryController.cancelLogin(agentId);

  /// Destructive; asks first.
  Future<void> startNewAgentSession() async {
    final localization = Localization.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(localization.startNewAgentSession),
        content: Text(localization.startNewAgentSessionConfirm),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(localization.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(localization.continueAction),
          ),
        ],
      ),
    );
    if (confirmed ?? false) recoveryController.startNewAgentSession(sessionId);
  }

  @override
  Widget build(BuildContext context) => ChatConfigInhWidget(
    state: this,
    child: ChatDropTarget(
      events: Dependencies.of(context).dropZone,
      onDropped: drop,
      child: const ChatScreen(),
    ),
  );
}

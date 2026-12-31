import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/app_markdown.dart';
import 'package:flutter_code_agent/_core/widget/copy_on_hover.dart';
import 'package:flutter_code_agent/chat/models/answer_link.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/mention_spans.dart';
import 'package:flutter_code_agent/chat/widgets/expandable_row.dart';
import 'package:flutter_code_agent/chat/widgets/plan_card.dart';
import 'package:flutter_code_agent/chat/widgets/tool_call_card.dart';
import 'package:flutter_code_agent/chat/widgets/turn_end_line.dart';
import 'package:flutter_code_agent/permission_request/widgets/permission_card.dart';
import 'package:flutter_code_agent/prompt_sending/models/composer_file.dart';
import 'package:flutter_code_agent/prompt_sending/widgets/file_chips.dart';
import 'package:flutter_code_agent/prompt_sending/widgets/image_chips.dart';
import 'package:flutter_code_agent/question_request/widgets/question_card.dart';
import 'package:flutter_code_agent/skills/models/chat_skills.dart';
import 'package:flutter_code_agent/turn_files/widgets/turn_files_card.dart';
import 'package:flutter_code_agent/turn_restore/widgets/restored_files_card.dart';
import 'package:material_ui/material_ui.dart';

/// {@template chat_item_view}
/// Renders one feed item.
/// {@endtemplate}
class ChatItemView extends StatelessWidget {
  /// {@macro chat_item_view}
  const ChatItemView({
    required this.item,
    required this.onAnswerPermission,
    this.onRejectAndSay,
    this.projectRoot,
    this.onOpenChange,
    this.onOpenLink,
    this.skills = ChatSkills.empty,
    this.onOpenSkill,
    this.expanded = false,
    this.keyboardTarget = false,
    this.questionActions,
    this.onRestore,
    this.canRestore = false,
    super.key,
  });

  /// The item.
  final ChatItem item;

  /// Answers a permission card.
  final void Function(String requestId, String optionId) onAnswerPermission;

  /// Declines a permission card and lets the user say why; `null` hides the button.
  final void Function(PermissionItem item)? onRejectAndSay;

  /// The chat's project folder; tool paths inside it are shown relative to it.
  final String? projectRoot;

  /// Called with the file's path when the user clicks an edit row; `null` keeps edit rows plain.
  final ValueChanged<String>? onOpenChange;

  /// Called with the address of a clicked link in an answer; `null` leaves links as text.
  final ValueChanged<String>? onOpenLink;

  /// The skills of the chat's project, for the line of a loaded skill.
  final ChatSkills skills;

  /// Called with the id of a skill when the user clicks the line of a loaded skill; `null` keeps
  /// the line plain.
  final ValueChanged<String>? onOpenSkill;

  /// Whether thoughts and the output of tools start open.
  final bool expanded;

  /// This permission or question card is the one the keys answer (shows the key hints).
  final bool keyboardTarget;

  /// Answers a question card; `null` leaves it without buttons.
  final QuestionActions? questionActions;

  /// Brings the files back to before [item], a [TurnFilesItem] or a [RestoredFilesItem]; `null`
  /// hides the buttons.
  final ValueChanged<ChatItem>? onRestore;

  /// Whether files can be restored now: the agent of the chat does not work.
  final bool canRestore;

  static bool _endsWithCode(String text) {
    final end = text.trimRight();
    return end.endsWith('```') || end.endsWith('~~~');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localization = Localization.of(context);
    final colors = context.colors;
    final muted = theme.textTheme.bodySmall?.copyWith(color: colors.muted);
    return switch (item) {
      UserMessageItem(:final text, :final resources, :final images) => Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border.all(color: colors.border),
              borderRadius: BorderRadius.circular(AppRadius.large),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  // A message of images only has no text.
                  if (text.isNotEmpty)
                    SelectableText.rich(
                      TextSpan(
                        children: mentionSpans(
                          text,
                          resources,
                          pill: AppText.mono(
                            context,
                            size: 13,
                          ).copyWith(color: colors.accent, backgroundColor: colors.accentSoft),
                        ),
                      ),
                    ),
                  if (attachedFiles(text, resources) case final files
                      when files.isNotEmpty) ...<Widget>[
                    if (text.isNotEmpty) const SizedBox(height: 8),
                    FileChips(files: files),
                  ],
                  if (images.isNotEmpty) ...<Widget>[
                    if (text.isNotEmpty || attachedFiles(text, resources).isNotEmpty)
                      const SizedBox(height: 8),
                    _MessageImages(images: images),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
      AgentMessageItem(:final text) => CopyOnHover(
        text: text,
        // Most last lines are short; a block of code has a button of its own there.
        alignment: Alignment.bottomRight,
        child: Padding(
          padding: EdgeInsets.only(bottom: _endsWithCode(text) ? 30 : 0),
          child: AppMarkdown(
            data: text,
            selectable: true,
            copyableCode: true,
            onOpenLink: onOpenLink,
            isLinkInCode: isFilePath,
          ),
        ),
      ),
      AgentThoughtItem(:final text, :final duration) => ExpandableRow(
        initiallyExpanded: expanded,
        bordered: false,
        header: Row(
          children: <Widget>[
            Icon(Icons.psychology_outlined, size: 16, color: colors.muted),
            const SizedBox(width: 8),
            Text(
              duration != null && duration.inSeconds >= 1
                  ? localization.thinkingFor(duration.inSeconds)
                  : localization.thinking,
              style: muted,
            ),
          ],
        ),
        body: text.isEmpty ? null : SelectableText(text, style: muted),
      ),
      final ToolCallItem call => ToolCallCard(
        call: call,
        projectRoot: projectRoot,
        onOpenChange: onOpenChange,
        skills: skills,
        onOpenSkill: onOpenSkill,
        initiallyExpanded: expanded,
      ),
      PlanItem(:final entries) => PlanCard(entries: entries),
      final PermissionItem permission => PermissionCard(
        item: permission,
        keyboardTarget: keyboardTarget,
        onAnswer: (optionId) => onAnswerPermission(permission.requestId, optionId),
        onRejectAndSay: onRejectAndSay == null ? null : () => onRejectAndSay!(permission),
      ),
      final QuestionItem question => QuestionCard(
        item: question,
        actions: questionActions,
        keyboardTarget: keyboardTarget,
      ),
      TurnFilesItem(:final files, canRestore: final hasSnapshots) => TurnFilesCard(
        files: files,
        showRestore: hasSnapshots && onRestore != null,
        onRestore: canRestore ? () => onRestore?.call(item) : null,
      ),
      final RestoredFilesItem restored => RestoredFilesCard(
        item: restored,
        showUndo: restored.canUndo && onRestore != null,
        onUndo: canRestore ? () => onRestore?.call(item) : null,
      ),
      TurnEndItem(:final stopReason, :final usage) => TurnEndLine(
        stopReason: stopReason,
        usage: usage,
      ),
      SystemItem(:final type, :final message) => Row(
        children: <Widget>[
          Icon(
            type == 'error' ? Icons.error_outline : Icons.info_outline,
            size: 16,
            color: type == 'error' ? colors.danger : colors.muted,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(
              type == 'context_lost' ? localization.contextLost : message ?? type,
              style: muted,
            ),
          ),
        ],
      ),
      UnknownItem(:final kind) => Text(localization.unknownEvent(kind), style: muted),
    };
  }
}

/// The thumbnails of a user message's images ([MessageImage.bytes] decodes each once).
class _MessageImages extends StatelessWidget {
  const _MessageImages({required this.images});

  final List<MessageImage> images;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: <Widget>[for (final image in images) ImageThumbnail(bytes: image.bytes)],
  );
}

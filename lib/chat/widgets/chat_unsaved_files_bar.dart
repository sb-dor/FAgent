import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/composer_note.dart';
import 'package:material_ui/material_ui.dart';

/// {@template chat_unsaved_files_bar}
/// Above the composer while a message waits because the project has unsaved files: save them
/// all and send, or send as it is.
/// {@endtemplate}
class ChatUnsavedFilesBar extends StatelessWidget {
  /// {@macro chat_unsaved_files_bar}
  const ChatUnsavedFilesBar({
    required this.count,
    required this.onSaveAll,
    required this.onSendAnyway,
    super.key,
  });

  /// Unsaved files of the project.
  final int count;

  /// Saves them, then sends.
  final VoidCallback onSaveAll;

  /// Sends without saving.
  final VoidCallback onSendAnyway;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final localization = Localization.of(context);
    return ComposerNote(
      isWarning: true,
      children: <Widget>[
        Icon(Icons.save_outlined, size: 16, color: colors.warn),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            localization.chatUnsavedFiles(count),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.text),
          ),
        ),
        TextButton(onPressed: onSendAnyway, child: Text(localization.chatSendAnyway)),
        FilledButton(onPressed: onSaveAll, child: Text(localization.saveAll)),
      ],
    );
  }
}

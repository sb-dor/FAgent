import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/turn_files/widgets/files_card.dart';
import 'package:flutter_code_agent/turn_restore/widgets/restore_kind_label.dart';
import 'package:material_ui/material_ui.dart';

/// {@template restored_files_card}
/// The files the user took back, collapsed to a count, with "Undo".
/// {@endtemplate}
class RestoredFilesCard extends StatelessWidget {
  /// {@macro restored_files_card}
  const RestoredFilesCard({required this.item, this.showUndo = false, this.onUndo, super.key});

  /// The restore.
  final RestoredFilesItem item;

  /// Whether the card has "Undo".
  final bool showUndo;

  /// Takes the restore back; `null` disables the button.
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    return FilesCard(
      icon: Icons.settings_backup_restore,
      title: localization.restoredFiles(item.files.length),
      warning: item.failed.isEmpty ? null : localization.restoreFailed(item.failed.length),
      actionLabel: showUndo ? localization.undo : null,
      onAction: onUndo,
      rows: <FilesCardRow>[
        for (final file in item.files)
          (label: restoreKindLabel(localization, file.kind), text: file.path, color: null),
        for (final MapEntry(key: path, value: reason) in item.failed.entries)
          (
            label: localization.restoreNotRestored,
            text: '$path — $reason',
            color: context.colors.danger,
          ),
      ],
    );
  }
}

import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/turn_files/models/file_change_kind.dart';
import 'package:flutter_code_agent/turn_files/widgets/file_change_label.dart';
import 'package:flutter_code_agent/turn_files/widgets/files_card.dart';
import 'package:material_ui/material_ui.dart';

/// {@template turn_files_card}
/// Files the turn changed (from `git status` before and after it), collapsed
/// to a count, with "Restore files to before this message".
/// {@endtemplate}
class TurnFilesCard extends StatelessWidget {
  /// {@macro turn_files_card}
  const TurnFilesCard({required this.files, this.showRestore = false, this.onRestore, super.key});

  /// Changed files.
  final List<TurnFile> files;

  /// Whether the card has the button: the turn left its snapshots.
  final bool showRestore;

  /// Takes the turn back; `null` disables the button.
  final VoidCallback? onRestore;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    return FilesCard(
      icon: Icons.difference_outlined,
      title: localization.filesChanged(files.length),
      actionLabel: showRestore ? localization.restoreFiles : null,
      onAction: onRestore,
      rows: <FilesCardRow>[
        for (final file in files)
          (
            label: fileChangeLabel(localization, fileChangeKind(file.status)),
            text: file.path,
            color: null,
          ),
      ],
    );
  }
}

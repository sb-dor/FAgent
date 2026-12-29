import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/app_menu.dart';
import 'package:flutter_code_agent/_core/widget/selector_chip.dart';
import 'package:flutter_code_agent/project_copy/models/chat_place.dart';
import 'package:flutter_code_agent/project_copy/models/project_copy_exception.dart';
import 'package:material_ui/material_ui.dart';

/// {@template project_copy_chip}
/// The chip that says where a chat works. Before the first message its menu puts the chat into a
/// copy of the project or back; after it the chip only shows the branch.
/// {@endtemplate}
class ProjectCopyChip extends StatelessWidget {
  /// {@macro project_copy_chip}
  const ProjectCopyChip({
    required this.place,
    required this.locked,
    required this.onChanged,
    super.key,
  });

  /// Where the chat works.
  final ChatPlace place;

  /// The chat has started: its place cannot change any more.
  final bool locked;

  /// The user chose the copy (`true`) or the project (`false`).
  final ValueChanged<bool> onChanged;

  static const IconData _projectIcon = Icons.folder_outlined;
  static const IconData _copyIcon = Icons.call_split;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final icon = place.isCopy ? _copyIcon : _projectIcon;
    if (place.work case final work?) {
      return SelectorChip<bool>(
        label: switch (work) {
          CopyWork.making => localization.copyPlaceMaking,
          CopyWork.removing => localization.copyPlaceRemoving,
        },
        icon: _copyIcon,
      );
    }
    if (locked) {
      final branch = place.branch;
      if (branch == null && !place.isCopy) return const SizedBox.shrink();
      return SelectorChip<bool>(
        label: branch ?? localization.copyPlaceCopy,
        icon: _copyIcon,
        tooltip: localization.copyPlaceLocked,
      );
    }
    final branch = place.branch;
    return SelectorChip<bool>(
      label: place.isCopy ? localization.copyPlaceCopy : localization.copyPlaceProject,
      icon: icon,
      tooltip: localization.copyPlaceLabel,
      sections: <AppMenuSection<bool>>[
        AppMenuSection<bool>(
          title: localization.copyPlaceLabel,
          items: <AppMenuItem<bool>>[
            AppMenuItem<bool>(
              value: false,
              title: localization.copyPlaceProject,
              icon: _projectIcon,
              selected: !place.isCopy,
            ),
            AppMenuItem<bool>(
              value: true,
              title: localization.copyPlaceCopy,
              icon: _copyIcon,
              selected: place.isCopy,
              enabled: place.isCopy || place.noCopy == null,
              subtitle: switch (place.noCopy) {
                _ when place.isCopy => branch,
                NoCopyReason.noGit => localization.copyPlaceNoGit,
                NoCopyReason.noCommit => localization.copyPlaceNoCommit,
                null => <String>[
                  if (branch == null)
                    localization.copyPlaceHintDetached
                  else
                    localization.copyPlaceHint(branch),
                  if (place.uncommitted > 0) localization.copyPlaceUncommitted(place.uncommitted),
                ].join('\n'),
              },
            ),
          ],
        ),
      ],
      onSelected: (copy) {
        if (copy != place.isCopy) onChanged(copy);
      },
    );
  }
}

import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:material_ui/material_ui.dart';

/// {@template side_chat_panel}
/// The frame of a side question over its chat: what it is, "Keep as a chat", a button that closes it,
/// and the side chat itself; until that is there, a note that it is being made.
/// {@endtemplate}
class SideChatPanel extends StatelessWidget {
  /// {@macro side_chat_panel}
  const SideChatPanel({required this.chat, required this.onKeep, required this.onClose, super.key});

  /// The side chat; `null` while it is being made.
  final Widget? chat;

  /// Makes it a chat like any other.
  final VoidCallback onKeep;

  /// Closes and deletes it.
  final VoidCallback onClose;

  static const double _maxWidth = 480;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final colors = context.colors;
    final theme = Theme.of(context).textTheme;
    final chat = this.chat;
    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxWidth),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.large),
              boxShadow: <BoxShadow>[
                BoxShadow(color: colors.shadow, blurRadius: 24, offset: const Offset(0, 8)),
              ],
            ),
            child: Material(
              color: colors.bg,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.large),
                side: BorderSide(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(localization.sideChat, style: theme.titleSmall),
                              Text(
                                localization.sideChatHint,
                                style: theme.bodySmall?.copyWith(color: colors.muted),
                              ),
                            ],
                          ),
                        ),
                        if (chat != null) ...<Widget>[
                          TextButton(onPressed: onKeep, child: Text(localization.sideChatKeep)),
                          IconButton(
                            tooltip: localization.sideChatClose,
                            iconSize: 16,
                            icon: const Icon(Icons.close),
                            onPressed: onClose,
                          ),
                        ],
                      ],
                    ),
                  ),
                  Divider(height: 1, color: colors.border),
                  Expanded(
                    child:
                        chat ??
                        Center(
                          child: Text(
                            localization.sideChatOpening,
                            style: theme.bodyMedium?.copyWith(color: colors.muted),
                          ),
                        ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

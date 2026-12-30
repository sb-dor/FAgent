import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/constant/chat_constants.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/chat/widgets/controllers/chat_find_data_controller.dart';
import 'package:material_ui/material_ui.dart';

/// {@template chat_find_bar}
/// Find in the chat (⌘F), above the feed: ↵ goes back in time, ⇧↵ the other way, Esc closes.
/// {@endtemplate}
class ChatFindBar extends StatefulWidget {
  /// {@macro chat_find_bar}
  const ChatFindBar({
    required this.controller,
    required this.focusNode,
    required this.onClose,
    super.key,
  });

  /// What is looked for.
  final ChatFindDataController controller;

  /// Focus of the field.
  final FocusNode focusNode;

  /// Called by Esc and the ✕.
  final VoidCallback onClose;

  @override
  State<ChatFindBar> createState() => _ChatFindBarState();
}

class _ChatFindBarState extends State<ChatFindBar> {
  late final TextEditingController _text = TextEditingController(text: widget.controller.query)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.controller.query.length);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final localization = Localization.of(context);
    final controller = widget.controller;
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
        const SingleActivator(LogicalKeyboardKey.enter, shift: true): controller.previous,
      },
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surface,
          border: Border(bottom: BorderSide(color: colors.border)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: kChatColumnWidth),
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, field) {
                  final matches = controller.matches;
                  return Row(
                    children: <Widget>[
                      Expanded(child: field!),
                      const SizedBox(width: 12),
                      if (controller.query.isNotEmpty)
                        Text(
                          matches.isEmpty
                              ? localization.codeFindNoResults
                              : '${controller.index + 1}/${matches.length}',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: colors.muted),
                        ),
                      const SizedBox(width: 4),
                      _Button(
                        icon: Icons.arrow_upward,
                        tooltip: localization.chatFindOlder,
                        onPressed: matches.isEmpty ? null : controller.next,
                      ),
                      _Button(
                        icon: Icons.arrow_downward,
                        tooltip: localization.chatFindNewer,
                        onPressed: matches.isEmpty ? null : controller.previous,
                      ),
                      _Button(
                        icon: Icons.close,
                        tooltip: localization.close,
                        onPressed: widget.onClose,
                      ),
                    ],
                  );
                },
                child: TextField(
                  controller: _text,
                  focusNode: widget.focusNode,
                  autofocus: true,
                  maxLines: 1,
                  style: Theme.of(context).textTheme.bodyMedium,
                  decoration: InputDecoration(
                    hintText: localization.chatFind,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  onChanged: controller.search,
                  // Not onSubmitted: the field would let its focus go.
                  onEditingComplete: controller.next,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Button extends StatelessWidget {
  const _Button({required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: tooltip,
    icon: Icon(icon, size: 16),
    visualDensity: VisualDensity.compact,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 28, height: 28),
  );
}

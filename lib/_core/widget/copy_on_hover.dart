import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:material_ui/material_ui.dart';

/// {@template copy_on_hover}
/// [child] with a button in its corner that copies [text]; the button is there while the pointer is
/// over the child, and shows a tick for a moment after the click.
/// {@endtemplate}
class CopyOnHover extends StatefulWidget {
  /// {@macro copy_on_hover}
  const CopyOnHover({
    required this.text,
    required this.child,
    this.alignment = Alignment.topRight,
    super.key,
  });

  /// What is copied.
  final String text;

  /// The corner of the button.
  final Alignment alignment;

  /// What the button stands over.
  final Widget child;

  @override
  State<CopyOnHover> createState() => _CopyOnHoverState();
}

class _CopyOnHoverState extends State<CopyOnHover> {
  var _hovered = false;

  /// Runs while the button shows the tick.
  Timer? _copied;

  @override
  void dispose() {
    _copied?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.text));
    } on PlatformException {
      // No tick: nothing was copied.
      return;
    }
    if (!mounted) return;
    _copied?.cancel();
    setState(() {
      _copied = Timer(const Duration(seconds: 2), () => setState(() => _copied = null));
    });
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: Stack(
      // The child keeps the width it has without the button.
      fit: StackFit.passthrough,
      children: <Widget>[
        widget.child,
        if (_hovered || _copied != null)
          Positioned.fill(
            child: Align(
              alignment: widget.alignment,
              child: _CopyButton(copied: _copied != null, onPressed: () => _copy().ignore()),
            ),
          ),
      ],
    ),
  );
}

class _CopyButton extends StatelessWidget {
  const _CopyButton({required this.copied, required this.onPressed});

  final bool copied;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final localization = Localization.of(context);
    return Padding(
      padding: const EdgeInsets.all(4),
      child: Tooltip(
        message: copied ? localization.copied : localization.copy,
        child: Material(
          color: colors.surface,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: colors.border),
            borderRadius: BorderRadius.circular(AppRadius.small),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                copied ? Icons.check : Icons.copy_outlined,
                size: 14,
                color: copied ? colors.ok : colors.muted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/code_view/controller/code_rename_controller.dart';
import 'package:flutter_code_agent/code_view/widgets/code_field_overlay.dart';
import 'package:material_ui/material_ui.dart';

/// {@template code_rename_field}
/// The field with the new name, in the style of the code, and by it "Searching…" or why the name
/// cannot be used. It takes the focus when it appears. Enter, Esc, Tab, ⌘. and F2 go no further
/// than the field; a tap outside closes it.
/// {@endtemplate}
class CodeRenameField extends StatefulWidget {
  /// {@macro code_rename_field}
  const CodeRenameField({
    required this.controller,
    required this.name,
    required this.width,
    required this.style,
    required this.onSubmit,
    required this.onClose,
    this.isMessageBelow = true,
    super.key,
  });

  /// The rename of the tab.
  final CodeRenameController controller;

  /// The text of the field.
  final TextEditingController name;

  /// Width of the field without the message.
  final double width;

  /// The style of the code.
  final TextStyle style;

  /// Renames to this name.
  final ValueChanged<String> onSubmit;

  /// Closes the field.
  final VoidCallback onClose;

  /// Whether the message is below the field; above it at the bottom of the window.
  final bool isMessageBelow;

  /// The least width of the field.
  static const double minWidth = 160;

  /// From the edge of the field to its text.
  static const Offset inset = Offset(6, 3);

  /// Room for the message and the gap to it.
  static const double messageHeight = 64;

  static const double _messageWidth = 360;
  static const double _gap = 2;

  /// Room for the caret behind the last letter.
  static const double _caret = 4;

  /// The width for a name that is [text] wide.
  static double widthFor(double text) => math.max(minWidth, text + 2 * inset.dx + _caret);

  @override
  State<CodeRenameField> createState() => _CodeRenameFieldState();
}

class _CodeRenameFieldState extends State<CodeRenameField> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    // Not `autofocus`: the editor has the focus.
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) =>
      handleCodeFieldKey(
        event,
        value: widget.name.value,
        onSubmit: () => widget.onSubmit(widget.name.text),
        onClose: widget.onClose,
      ) ??
      (event.logicalKey == LogicalKeyboardKey.f2 ? KeyEventResult.handled : KeyEventResult.ignored);

  @override
  Widget build(BuildContext context) => TextFieldTapRegion(
    onTapOutside: (_) => widget.onClose(),
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        verticalDirection: widget.isMessageBelow ? VerticalDirection.down : VerticalDirection.up,
        spacing: CodeRenameField._gap,
        children: <Widget>[
          _buildField(context),
          ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) => _buildMessage(context),
          ),
        ],
      ),
    ),
  );

  Widget _buildField(BuildContext context) {
    final colors = context.colors;
    return SizedBox(
      width: widget.width,
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.small),
          side: BorderSide(color: colors.accent),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: CodeRenameField.inset.dx,
            vertical: CodeRenameField.inset.dy,
          ),
          child: TextField(
            controller: widget.name,
            focusNode: _focus,
            // The field closes and gives the focus back itself.
            onTapOutside: (_) {},
            // As the editor draws it: the text stays where it was.
            style: widget.style.copyWith(
              color: colors.text,
              letterSpacing: 0,
              leadingDistribution: TextLeadingDistribution.proportional,
            ),
            strutStyle: StrutStyle.disabled,
            decoration: InputDecoration.collapsed(
              hintText: Localization.of(context).codeActionsName,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMessage(BuildContext context) {
    final colors = context.colors;
    final error = widget.controller.error;
    if (error == null && !widget.controller.searching) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: CodeRenameField._messageWidth),
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.small),
          side: BorderSide(color: colors.border),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Text(
            error ?? Localization.of(context).codeSearching,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: error == null ? colors.muted : colors.danger),
          ),
        ),
      ),
    );
  }
}

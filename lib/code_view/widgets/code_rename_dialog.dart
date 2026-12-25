import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/generated/generated_localization.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/code_view/models/rename_plan.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Shows what [plan] changes in the project at [root]: Enter or "Rename" confirms it, Esc, "Cancel"
/// or a click beside it does not. With a warning about overridden methods Enter cancels.
///
/// Returns whether the file gets its new name too, `null` when nothing is to be renamed.
Future<({bool renameFile})?> showRenameList(
  BuildContext context,
  RenamePlan plan, {
  required String root,
}) => showDialog<({bool renameFile})>(
  context: context,
  builder: (context) => CodeRenameDialog(plan: plan, root: root),
);

/// {@template code_rename_dialog}
/// The list [showRenameList] shows.
/// {@endtemplate}
class CodeRenameDialog extends StatefulWidget {
  /// {@macro code_rename_dialog}
  const CodeRenameDialog({required this.plan, required this.root, super.key});

  /// What the rename changes.
  final RenamePlan plan;

  /// The project's folder; the paths are relative to it.
  final String root;

  @override
  State<CodeRenameDialog> createState() => _CodeRenameDialogState();
}

class _CodeRenameDialogState extends State<CodeRenameDialog> {
  static const double _rowExtent = 24;
  static const double _margin = 14;

  bool _renameFile = true;

  void _cancel() => Navigator.of(context).pop();

  void _rename() => Navigator.of(context).pop((renameFile: _hasBox && _renameFile));

  /// Whether the file can get a new name.
  bool get _hasBox => widget.plan.fileRename != null && widget.plan.obstacle == null;

  /// The rename may break the code: Enter cancels.
  bool get _isRisky => widget.plan.overrides || widget.plan.isOverrideUnknown;

  /// What may not work any more after the rename; `null` without a risk.
  String? _warning(GeneratedLocalization localization) {
    final RenamePlan(:oldName, :overrides, :isOverrideUnknown, :superUse) = widget.plan;
    if (isOverrideUnknown) return localization.codeRenameOverridesUnknown;
    if (!overrides) return null;
    final warning = localization.codeRenameOverrides(oldName);
    return superUse == null
        ? warning
        : '$warning ${localization.codeRenameSuperUses(superUse.before, superUse.after)}';
  }

  void _setRenameFile(bool value) => setState(() => _renameFile = value);

  /// An Enter that is still held from the field must not confirm a list nobody has read.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) =>
      event is KeyRepeatEvent &&
          (event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter)
      ? KeyEventResult.handled
      : KeyEventResult.ignored;

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final localization = Localization.of(context);
    return Dialog(
      alignment: const Alignment(0, -0.6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.large)),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _buildTitle(context),
              if (_warning(localization) case final warning?) _Warning(text: warning),
              Flexible(child: _buildFiles(context)),
              if (plan.generated > 0)
                _Line(text: localization.codeRenameGeneratedFiles(plan.generated)),
              if (_hasBox)
                _buildBox(context)
              else if (_obstacle(context) case final obstacle?)
                _Line(text: obstacle),
              _buildButtons(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTitle(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final RenamePlan(:oldName, :newName, :files) = widget.plan;
    final places = files.fold(0, (sum, file) => sum + file.places);
    return Padding(
      padding: const EdgeInsets.fromLTRB(_margin, 14, _margin, 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              '$oldName → $newName',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleSmall?.copyWith(color: colors.text),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            Localization.of(context).codeRenameCount(places, files.length),
            style: textTheme.bodySmall?.copyWith(color: colors.muted),
          ),
        ],
      ),
    );
  }

  Widget _buildFiles(BuildContext context) {
    final colors = context.colors;
    final style = Theme.of(context).textTheme.bodySmall;
    final files = widget.plan.files;
    return ListView.builder(
      // The route's own scroller: Page Up and Page Down reach it from the buttons.
      primary: true,
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 8),
      itemExtent: _rowExtent,
      itemCount: files.length,
      itemBuilder: (context, index) {
        final (:path, :places) = files[index];
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: _margin),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  p.relative(path, from: widget.root),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style?.copyWith(color: colors.text),
                ),
              ),
              const SizedBox(width: 12),
              Text('$places', style: style?.copyWith(color: colors.muted)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBox(BuildContext context) {
    final (:from, :to) = widget.plan.fileRename!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, _margin, 0),
      // Enter on the box is for the whole list, as on the buttons; Space is for the box.
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          for (final key in const <LogicalKeyboardKey>[
            LogicalKeyboardKey.enter,
            LogicalKeyboardKey.numpadEnter,
          ])
            SingleActivator(key, includeRepeats: false): _isRisky ? _cancel : _rename,
        },
        child: MergeSemantics(
          child: Row(
            children: <Widget>[
              Checkbox(
                value: _renameFile,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: (value) => _setRenameFile(value ?? false),
              ),
              Flexible(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _setRenameFile(!_renameFile),
                  child: Text(
                    Localization.of(context).codeRenameFile(p.basename(from), p.basename(to)),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: context.colors.text),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Why the file keeps its name; `null` without a new one.
  String? _obstacle(BuildContext context) {
    final localization = Localization.of(context);
    return switch (widget.plan) {
      RenamePlan(:final fileRename?, :final obstacle?) => switch (obstacle) {
        FileRenameObstacle.exists => localization.codeRenameFileExists(p.basename(fileRename.to)),
        FileRenameObstacle.unsaved => localization.codeRenameFileUnsaved,
        FileRenameObstacle.parts => localization.codeRenameFileParts,
        FileRenameObstacle.unknown => localization.codeRenameFileUnknown,
      },
      _ => null,
    };
  }

  /// The one that Enter presses has the focus: "Cancel" with a warning, else "Rename".
  Widget _buildButtons(BuildContext context) {
    final localization = Localization.of(context);
    final isCancelFirst = _isRisky;
    final rename = localization.codeRenameAction;
    return Padding(
      padding: const EdgeInsets.fromLTRB(_margin, 8, _margin, 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        spacing: 8,
        children: <Widget>[
          TextButton(
            autofocus: isCancelFirst,
            onPressed: _cancel,
            child: Text(localization.cancel),
          ),
          FilledButton(
            autofocus: !isCancelFirst,
            onPressed: _rename,
            child: Text(isCancelFirst ? rename : '$rename ⏎'),
          ),
        ],
      ),
    );
  }
}

/// A line of the list that is no file.
class _Line extends StatelessWidget {
  const _Line({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: _CodeRenameDialogState._margin, vertical: 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.colors.muted),
    ),
  );
}

/// The code may not work any more after the rename.
class _Warning extends StatelessWidget {
  const _Warning({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        _CodeRenameDialogState._margin,
        0,
        _CodeRenameDialogState._margin,
        8,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.warnSoft,
          borderRadius: BorderRadius.circular(AppRadius.small),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(Icons.warning_amber_rounded, size: 16, color: colors.warn),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  // Only a name of a hundred letters needs more.
                  maxLines: 7,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

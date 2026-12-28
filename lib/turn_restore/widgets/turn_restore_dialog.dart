import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/error_text.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/turn_restore/controller/turn_restore_controller.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_plan.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_preview.dart';
import 'package:flutter_code_agent/turn_restore/widgets/controllers/restore_selection.dart';
import 'package:flutter_code_agent/turn_restore/widgets/restore_kind_label.dart';
import 'package:material_ui/material_ui.dart';

/// {@template turn_restore_dialog}
/// Shows which files go back to before a message, or to before a restore ([isUndo]), and brings
/// the selected ones back. An undo with nothing to decide happens at once.
/// {@endtemplate}
class TurnRestoreDialog extends StatefulWidget {
  /// {@macro turn_restore_dialog}
  const TurnRestoreDialog({
    required this.sessionId,
    required this.seq,
    this.isUndo = false,
    super.key,
  });

  /// Shows the dialog for event [seq] of chat [sessionId].
  static Future<void> show(
    BuildContext context, {
    required int sessionId,
    required int seq,
    bool isUndo = false,
  }) => showDialog<void>(
    context: context,
    builder: (context) => TurnRestoreDialog(sessionId: sessionId, seq: seq, isUndo: isUndo),
  );

  /// `sessions.id` of the chat.
  final int sessionId;

  /// The event of the turn's files, or of the restore.
  final int seq;

  /// The restore [seq] is taken back.
  final bool isUndo;

  @override
  State<TurnRestoreDialog> createState() => _TurnRestoreDialogState();
}

class _TurnRestoreDialogState extends State<TurnRestoreDialog> {
  late final TurnRestoreController _controller;
  final RestoreSelection _selection = RestoreSelection();

  @override
  void initState() {
    super.initState();
    _controller = TurnRestoreController(repository: Dependencies.of(context).turnRestoreRepository)
      ..load(widget.sessionId, widget.seq, restoreIfPlain: widget.isUndo);
  }

  @override
  void dispose() {
    _controller.dispose();
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    return StateConsumer<TurnRestoreController, TurnRestoreState>(
      controller: _controller,
      listener: (context, controller, previous, current) {
        switch (current) {
          case TurnRestore$LoadedState(:final preview):
            _selection.reset(preview);
          // What could not be restored is in the message the chat now shows, if anything was.
          case TurnRestore$CompletedState(:final failed) when failed.isEmpty:
            Navigator.pop(context);
          case _:
        }
      },
      builder: (context, state, _) => PopScope(
        canPop: state is! TurnRestore$InProgressState,
        child: AlertDialog(
          title: Text(widget.isUndo ? localization.restoreUndoTitle : localization.restoreTitle),
          content: SizedBox(
            width: 560,
            child: switch (state) {
              TurnRestore$LoadedState(:final preview) when preview.entries.isEmpty => Text(
                localization.restoreNothing,
              ),
              TurnRestore$LoadedState(:final preview) => _RestoreList(
                preview: preview,
                selection: _selection,
                isUndo: widget.isUndo,
              ),
              TurnRestore$CompletedState(:final failed) => _FailedList(failed: failed),
              TurnRestore$ErrorState(:final error) => Text(
                errorText(localization, error),
                style: TextStyle(color: context.colors.danger),
              ),
              _ => const LinearProgressIndicator(),
            },
          ),
          actions: switch (state) {
            TurnRestore$LoadedState(:final preview) when preview.entries.isNotEmpty => <Widget>[
              TextButton(onPressed: () => Navigator.pop(context), child: Text(localization.cancel)),
              ListenableBuilder(
                listenable: _selection,
                builder: (context, _) => FilledButton(
                  onPressed: _selection.paths.isEmpty
                      ? null
                      : () => _controller.restore(preview, _selection.paths),
                  child: Text(localization.restoreAction(_selection.paths.length)),
                ),
              ),
            ],
            TurnRestore$ErrorState() => <Widget>[
              TextButton(onPressed: () => Navigator.pop(context), child: Text(localization.cancel)),
              FilledButton(
                onPressed: () => _controller.load(widget.sessionId, widget.seq),
                child: Text(localization.retry),
              ),
            ],
            TurnRestore$InProgressState() => const <Widget>[],
            _ => <Widget>[
              TextButton(onPressed: () => Navigator.pop(context), child: Text(localization.close)),
            ],
          },
        ),
      ),
    );
  }
}

/// The files with a checkbox each, and what the restore does not cover.
class _RestoreList extends StatelessWidget {
  const _RestoreList({required this.preview, required this.selection, required this.isUndo});

  final RestorePreview preview;
  final RestoreSelection selection;
  final bool isUndo;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final colors = context.colors;
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.muted);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(isUndo ? localization.restoreUndoIntro : localization.restoreIntro),
        const SizedBox(height: 12),
        Flexible(
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: colors.border),
              borderRadius: BorderRadius.circular(AppRadius.medium),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListenableBuilder(
                listenable: selection,
                builder: (context, _) => ListView.builder(
                  shrinkWrap: true,
                  itemCount: preview.entries.length,
                  itemBuilder: (context, index) {
                    final entry = preview.entries[index];
                    return _RestoreRow(
                      entry: entry,
                      selected: selection.paths.contains(entry.path),
                      onToggle: () => selection.toggle(entry),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (preview.entries.any((entry) => entry.changedSince))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              localization.restoreChangedSinceHint,
              style: muted?.copyWith(color: colors.warn),
            ),
          ),
        if (preview.unknownTurns > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              localization.restoreUnknownTurns(preview.unknownTurns),
              style: muted?.copyWith(color: colors.warn),
            ),
          ),
        Text(localization.restoreLimits, style: muted),
      ],
    );
  }
}

class _RestoreRow extends StatelessWidget {
  const _RestoreRow({required this.entry, required this.selected, required this.onToggle});

  final RestoreEntry entry;
  final bool selected;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final colors = context.colors;
    final small = Theme.of(context).textTheme.labelSmall;
    return InkWell(
      onTap: entry.isKept ? onToggle : null,
      child: Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Row(
          children: <Widget>[
            Checkbox(
              value: selected,
              onChanged: entry.isKept ? (_) => onToggle() : null,
              semanticLabel: entry.path,
            ),
            Expanded(
              child: Text(
                entry.path,
                overflow: TextOverflow.ellipsis,
                style: AppText.mono(context, size: 12),
              ),
            ),
            const SizedBox(width: 12),
            if (!entry.isKept)
              Text(localization.restoreNotKept, style: small?.copyWith(color: colors.danger))
            else ...<Widget>[
              if (entry.changedSince) ...<Widget>[
                Text(localization.restoreChangedSince, style: small?.copyWith(color: colors.warn)),
                const SizedBox(width: 8),
              ],
              Text(
                restorePlanLabel(localization, entry.kind),
                style: small?.copyWith(
                  color: entry.kind == RestoreKind.delete ? colors.danger : colors.muted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The files that could not be restored, with the reason of the system.
class _FailedList extends StatelessWidget {
  const _FailedList({required this.failed});

  final Map<String, String> failed;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          Localization.of(context).restoreFailed(failed.length),
          style: TextStyle(color: context.colors.danger),
        ),
        const SizedBox(height: 8),
        for (final MapEntry(key: path, value: reason) in failed.entries)
          SelectableText('$path — $reason', style: AppText.mono(context, size: 12)),
      ],
    ),
  );
}

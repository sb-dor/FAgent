import 'package:flutter_code_agent/turn_restore/models/restore_plan.dart';
import 'package:meta/meta.dart';

/// {@template restore_preview}
/// What a restore would do, for the user to choose from.
/// {@endtemplate}
@immutable
final class RestorePreview {
  /// {@macro restore_preview}
  const RestorePreview({
    required this.sessionId,
    required this.root,
    required this.entries,
    this.isLast = true,
    this.unknownTurns = 0,
  });

  /// `sessions.id` of the chat.
  final int sessionId;

  /// The work tree the paths of [entries] are relative to.
  final String root;

  /// The files, by path; empty when all of them already are what they were.
  final List<RestoreEntry> entries;

  /// The chat changed nothing after the turn, or the restore, that is taken back.
  final bool isLast;

  /// Later turns without a snapshot: a file only they changed is not among [entries].
  final int unknownTurns;

  /// There is nothing to decide: every file comes back, and nothing else is lost by it.
  bool get isPlain =>
      isLast && unknownTurns == 0 && entries.isNotEmpty && entries.every((entry) => entry.selected);
}

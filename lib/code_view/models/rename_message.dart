import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/code_view/models/project_change.dart';

/// {@template rename_message}
/// What there is to say after a rename or its undo.
/// {@endtemplate}
@immutable
sealed class RenameMessage {
  /// {@macro rename_message}
  const RenameMessage();
}

/// The code changed before the rename could be made.
final class RenameOutdated extends RenameMessage {
  /// Creates the message.
  const RenameOutdated();
}

/// A rename was made in more than the file in front.
final class RenameDone extends RenameMessage {
  /// Creates the message.
  const RenameDone(this.change, {required this.places, required this.files, required this.unsaved});

  /// What was made, for its undo.
  final ProjectChange change;

  /// How often the name was replaced.
  final int places;

  /// In how many files.
  final int files;

  /// How many open files stay unsaved.
  final int unsaved;
}

/// A rename was undone, or made again with [isRedo], in more than the file in front.
final class RenameUndone extends RenameMessage {
  /// Creates the message.
  const RenameUndone({required this.files, required this.isRedo});

  /// In how many files.
  final int files;

  /// Whether it was made again.
  final bool isRedo;
}

/// A rename, or its undo with [isUndo], was not made.
final class RenameRefused extends RenameMessage {
  /// Creates the message.
  const RenameRefused(this.refusal, {required this.isUndo});

  /// Why.
  final ProjectChangeRefusal refusal;

  /// Whether it was the undo.
  final bool isUndo;
}

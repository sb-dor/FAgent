import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/prompt_sending/models/composer_file.dart';
import 'package:flutter_code_agent/prompt_sending/models/composer_image.dart';

/// {@template chat_draft}
/// What stands in the message field of a chat and was not sent.
/// {@endtemplate}
@immutable
final class ChatDraft {
  /// {@macro chat_draft}
  const ChatDraft({
    this.text = '',
    this.images = const <ComposerImage>[],
    this.files = const <ComposerFile>[],
    this.aside,
  });

  /// An empty field.
  static const ChatDraft empty = ChatDraft();

  /// The text as typed.
  final String text;

  /// The images beside it.
  final List<ComposerImage> images;

  /// The files and folders from outside the project beside it.
  final List<ComposerFile> files;

  /// What the user put aside (⌃S) to send something else first; has nothing aside itself.
  final ChatDraft? aside;

  /// Whether there is nothing worth keeping.
  bool get isEmpty => text.trim().isEmpty && images.isEmpty && files.isEmpty && aside == null;

  @override
  bool operator ==(Object other) =>
      other is ChatDraft &&
      other.text == text &&
      listEquals(other.images, images) &&
      listEquals(other.files, files) &&
      other.aside == aside;

  @override
  int get hashCode => Object.hash(text, Object.hashAll(images), Object.hashAll(files), aside);
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_code_agent/_core/utils/image_thumbnail.dart';
import 'package:flutter_code_agent/prompt_sending/models/prompt_attachment.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

/// At most this many images go with one message.
const int kMaxComposerImages = 10;

/// An image larger than this (5 MB) is refused.
const int kMaxComposerImageBytes = 5 * 1024 * 1024;

/// The MIME type of the image files the composer takes, by lower-case extension (no dot).
const Map<String, String> kComposerImageTypes = <String, String>{
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'gif': 'image/gif',
  'webp': 'image/webp',
};

/// The MIME type of the image file at [path] by its extension; `null` when it is not one the
/// composer takes.
String? composerImageType(String path) {
  final extension = p.extension(path).toLowerCase();
  return extension.isEmpty ? null : kComposerImageTypes[extension.substring(1)];
}

/// {@template composer_image}
/// An image waiting in the composer (dropped or pasted) to go with the next message.
/// {@endtemplate}
@immutable
final class ComposerImage {
  /// {@macro composer_image}
  const ComposerImage({
    required this.name,
    required this.mimeType,
    required this.bytes,
    required this.thumbnail,
  });

  /// The image [bytes] with a thumbnail made from them; throws when they are not an image the
  /// engine can decode.
  static Future<ComposerImage> of({
    required String name,
    required String mimeType,
    required Uint8List bytes,
  }) async => ComposerImage(
    name: name,
    mimeType: mimeType,
    bytes: bytes,
    thumbnail: await imageThumbnail(bytes),
  );

  /// File name, shown in the chip's tooltip.
  final String name;

  /// `image/png`, `image/jpeg`, …
  final String mimeType;

  /// The image file as it is.
  final Uint8List bytes;

  /// A PNG of the image, its longest side at most [kImageThumbnailSize]: shown in the chip and
  /// kept in the chat's journal instead of the image.
  final Uint8List thumbnail;

  /// What goes to the agent: the image, with the thumbnail the journal keeps instead of it.
  PromptAttachment toAttachment() =>
      PromptImage(mimeType, base64Encode(bytes), thumbnailBase64: base64Encode(thumbnail));
}

import 'dart:typed_data';
import 'dart:ui' as ui;

/// Longest side of an image's thumbnail, in pixels.
const int kImageThumbnailSize = 256;

/// A PNG of the image [bytes], its longest side at most [kImageThumbnailSize]; throws when they are
/// not an image the engine can decode.
Future<Uint8List> imageThumbnail(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  // Takes the buffer over and disposes it.
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      final longest = width > height ? width : height;
      if (longest <= kImageThumbnailSize) {
        return ui.TargetImageSize(width: width, height: height);
      }
      final scale = kImageThumbnailSize / longest;
      return ui.TargetImageSize(
        width: (width * scale).round().clamp(1, kImageThumbnailSize),
        height: (height * scale).round().clamp(1, kImageThumbnailSize),
      );
    },
  );
  try {
    final frame = await codec.getNextFrame();
    try {
      final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw const FormatException('The image could not be encoded');
      return png.buffer.asUint8List();
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

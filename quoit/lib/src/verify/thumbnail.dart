import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:meta/meta.dart';

/// Largest image (each side) the SDK decodes for the verification card.
@internal
const maxThumbnailSourceSide = 4096;

/// Largest image (pixels) the SDK decodes for the verification card.
@internal
const int maxThumbnailSourcePixels = 8 * 1000 * 1000;

/// Decodes the first frame of [bytes] at [width] logical pixels wide, or
/// returns null for anything unexpected. Never throws.
///
/// The image comes from the server, so it is checked before any pixel is
/// decoded: PNG, JPEG or WebP only (by their magic bytes), and its declared
/// size within [maxThumbnailSourceSide] and [maxThumbnailSourcePixels]. A
/// crafted image declaring a huge size must not exhaust the host app's
/// memory (non-negotiable 1). Only the small result is kept: the caller
/// drops [bytes], and nothing goes into the host's image cache.
@internal
Future<ui.Image?> decodeThumbnail(Uint8List bytes, {int width = 192}) async {
  if (!_isSupportedImage(bytes)) return null;
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final w = descriptor.width;
    final h = descriptor.height;
    if (w <= 0 || h <= 0) return null;
    if (w > maxThumbnailSourceSide || h > maxThumbnailSourceSide) return null;
    if (w * h > maxThumbnailSourcePixels) return null;
    final target = width < w ? width : w;
    codec = await descriptor.instantiateCodec(
      targetWidth: target,
      targetHeight: (h * target / w).round().clamp(1, maxThumbnailSourceSide),
    );
    return (await codec.getNextFrame()).image;
  } on Object {
    return null;
  } finally {
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}

bool _isSupportedImage(Uint8List b) {
  bool starts(List<int> magic, [int at = 0]) {
    if (b.length < at + magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (b[at + i] != magic[i]) return false;
    }
    return true;
  }

  return starts(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) ||
      starts(const [0xFF, 0xD8, 0xFF]) ||
      (starts(const [0x52, 0x49, 0x46, 0x46]) && // RIFF
          starts(const [0x57, 0x45, 0x42, 0x50], 8)); // WEBP
}

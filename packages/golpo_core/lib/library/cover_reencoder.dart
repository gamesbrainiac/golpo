/// Bounded re-encode of embedded cover art.
library;

import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'metadata_reader.dart';

/// Limits and output settings for [reencodeCover].
///
/// The input limits are checked before any pixel is decoded, so a hostile
/// image cannot exhaust memory: an oversized file or an image declaring too
/// many pixels is rejected and the book is imported without a cover.
abstract final class CoverLimits {
  /// Longest edge of the re-encoded cover, in pixels. Larger images are
  /// scaled down keeping the aspect ratio; smaller images are not enlarged.
  static const int maxEdge = 1024;

  /// JPEG quality (1 to 100) of the re-encoded cover.
  static const int jpegQuality = 85;

  /// Largest accepted encoded input, in bytes.
  static const int maxInputBytes = 12 * 1024 * 1024;

  /// Largest accepted input size in pixels (width times height). 16 million
  /// pixels is about 64 MB decoded.
  static const int maxInputPixels = 16 * 1000 * 1000;

  /// Media type of the re-encoded cover.
  static const String outputMimeType = 'image/jpeg';
}

/// Decodes a JPEG or PNG cover, scales its longest edge down to
/// [CoverLimits.maxEdge], flattens transparency onto white and re-encodes it
/// as a JPEG at [CoverLimits.jpegQuality]. The output carries no metadata
/// (EXIF orientation is applied, then dropped).
///
/// Returns null when [bytes] is empty, is not a JPEG or PNG, exceeds
/// [CoverLimits.maxInputBytes] or [CoverLimits.maxInputPixels], or cannot be
/// decoded. It never throws for bad image data.
CoverImage? reencodeCover(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > CoverLimits.maxInputBytes) return null;
  final img.Decoder decoder;
  if (_isJpeg(bytes)) {
    decoder = img.JpegDecoder();
  } else if (_isPng(bytes)) {
    decoder = img.PngDecoder();
  } else {
    return null;
  }
  try {
    // Header-only pass: dimensions are known before pixels are allocated.
    final info = decoder.startDecode(bytes);
    if (info == null || info.width <= 0 || info.height <= 0) return null;
    if (info.width * info.height > CoverLimits.maxInputPixels) return null;

    var image = decoder.decode(bytes);
    if (image == null) return null;
    image = img.bakeOrientation(image);
    if (image.hasAlpha) image = _flattenOnWhite(image);
    if (image.numChannels != 3 || image.hasPalette) {
      image = image.convert(numChannels: 3);
    }
    final longest = image.width > image.height ? image.width : image.height;
    if (longest > CoverLimits.maxEdge) {
      image = image.width >= image.height
          ? img.copyResize(
              image,
              width: CoverLimits.maxEdge,
              interpolation: img.Interpolation.average,
            )
          : img.copyResize(
              image,
              height: CoverLimits.maxEdge,
              interpolation: img.Interpolation.average,
            );
    }
    image.exif.clear();
    image.iccProfile = null;
    final encoded = img.encodeJpg(image, quality: CoverLimits.jpegQuality);
    return CoverImage(
      bytes: Uint8List.fromList(encoded),
      mimeType: CoverLimits.outputMimeType,
    );
  } on Object {
    return null;
  }
}

bool _isJpeg(Uint8List b) =>
    b.length > 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF;

bool _isPng(Uint8List b) =>
    b.length > 8 &&
    b[0] == 0x89 &&
    b[1] == 0x50 &&
    b[2] == 0x4E &&
    b[3] == 0x47 &&
    b[4] == 0x0D &&
    b[5] == 0x0A &&
    b[6] == 0x1A &&
    b[7] == 0x0A;

img.Image _flattenOnWhite(img.Image source) {
  final rgba = source.convert(numChannels: 4);
  final background = img.Image(
    width: rgba.width,
    height: rgba.height,
    numChannels: 3,
  )..clear(img.ColorRgb8(255, 255, 255));
  return img.compositeImage(background, rgba);
}

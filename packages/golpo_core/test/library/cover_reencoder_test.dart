import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

Uint8List _png(int width, int height, {bool alpha = false}) {
  final image = img.Image(
    width: width,
    height: height,
    numChannels: alpha ? 4 : 3,
  )..clear(alpha ? img.ColorRgba8(255, 0, 0, 0) : img.ColorRgb8(10, 120, 200));
  return img.encodePng(image);
}

/// A PNG whose header claims [width] by [height] but whose pixel data is a
/// single pixel, so it is tiny on disk and hostile if trusted.
Uint8List _lyingPng(int width, int height) {
  final bytes = _png(1, 1);
  final data = ByteData.sublistView(bytes);
  data.setUint32(16, width);
  data.setUint32(20, height);
  data.setUint32(29, _crc32(bytes.sublist(12, 29)));
  return bytes;
}

int _crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}

void main() {
  test('downscales the longest edge to the maximum, keeping aspect ratio', () {
    final cover = reencodeCover(_png(3000, 1500))!;
    expect(cover.mimeType, 'image/jpeg');
    final decoded = img.decodeJpg(cover.bytes)!;
    expect(decoded.width, CoverLimits.maxEdge);
    expect(decoded.height, 512);
  });

  test('downscales a portrait image by its height', () {
    final decoded = img.decodeJpg(reencodeCover(_png(1200, 4800))!.bytes)!;
    expect(decoded.height, CoverLimits.maxEdge);
    expect(decoded.width, 256);
  });

  test('does not enlarge a small image', () {
    final decoded = img.decodeJpg(reencodeCover(_png(100, 60))!.bytes)!;
    expect([decoded.width, decoded.height], [100, 60]);
  });

  test('re-encodes a JPEG and keeps it a JPEG', () {
    final jpeg = img.encodeJpg(
      img.Image(width: 2048, height: 2048)..clear(img.ColorRgb8(1, 2, 3)),
    );
    final cover = reencodeCover(jpeg)!;
    final decoded = img.decodeJpg(cover.bytes)!;
    expect(decoded.width, CoverLimits.maxEdge);
  });

  test('flattens transparency onto white', () {
    final decoded = img.decodeJpg(
      reencodeCover(_png(40, 40, alpha: true))!.bytes,
    )!;
    final pixel = decoded.getPixel(20, 20);
    expect(pixel.r, greaterThan(240));
    expect(pixel.g, greaterThan(240));
    expect(pixel.b, greaterThan(240));
  });

  test('the output carries no EXIF data', () {
    final source = img.Image(width: 50, height: 50)
      ..clear(img.ColorRgb8(5, 5, 5))
      ..exif.imageIfd.make = 'SecretCamera';
    final jpeg = img.encodeJpg(source);
    final cover = reencodeCover(jpeg)!;
    expect(String.fromCharCodes(cover.bytes).contains('SecretCamera'), isFalse);
    expect(img.decodeJpg(cover.bytes)!.exif.isEmpty, isTrue);
  });

  test(
    'rejects an image that declares too many pixels without decoding it',
    () {
      expect(reencodeCover(_lyingPng(20000, 20000)), isNull);
      expect(reencodeCover(_lyingPng(4001, 4000)), isNull);
    },
  );

  test('rejects input over the byte limit', () {
    final big = Uint8List(CoverLimits.maxInputBytes + 1)
      ..setRange(0, 8, [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    expect(reencodeCover(big), isNull);
  });

  test('rejects empty, unknown and truncated data', () {
    expect(reencodeCover(Uint8List(0)), isNull);
    expect(
      reencodeCover(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9])),
      isNull,
    );
    final png = _png(64, 64);
    expect(reencodeCover(png.sublist(0, png.length ~/ 2)), isNull);
  });
}

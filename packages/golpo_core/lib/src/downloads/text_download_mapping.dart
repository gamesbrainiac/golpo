/// A plugin's validated text descriptor as the download manager's
/// descriptor (add-companion-texts task 1.17), and the small JSON a text
/// entry keeps so its descriptor can be fetched again after a restart.
///
/// A text descriptor may leave `sizeBytes` out (Project Gutenberg's does:
/// its catalogue has no sizes). The manager's size is then the size the
/// search result offered, else [DownloadLimits.unknownFileSize]: the
/// transfer runs up to the text limit and the real length is stored when it
/// ends.
library;

import 'dart:convert';

import '../plugins/contracts/download_descriptor.dart';
import '../plugins/contracts/text_download_descriptor.dart';
import '../plugins/contracts/text_item.dart';
import 'download_limits.dart';

/// The MIME type recorded for a text of [format].
String textMimeType(TextFormat format) => switch (format) {
  TextFormat.epub => 'application/epub+zip',
  TextFormat.mobi => 'application/x-mobipocket-ebook',
  TextFormat.txt => 'text/plain',
};

/// [descriptor] as a one-file [DownloadDescriptor]. The size is the
/// descriptor's own, else [offeredSizeBytes] (from the search result), else
/// unknown.
DownloadDescriptor textDescriptorToDownload(
  TextDownloadDescriptor descriptor, {
  int? offeredSizeBytes,
}) {
  final file = descriptor.file;
  final size = file.sizeBytes ?? offeredSizeBytes;
  return DownloadDescriptor(
    files: [
      DownloadFile(
        url: file.url,
        sizeBytes: size != null && size > 0
            ? size
            : DownloadLimits.unknownFileSize,
        mimeType: textMimeType(descriptor.format),
        sha256: file.sha256,
        headers: file.headers,
      ),
    ],
    expiresAt: descriptor.expiresAt,
  );
}

/// What a text entry keeps in `metadataJson`: the format it was asked in and
/// the size the search result offered (for a refresh that must match).
final class TextDownloadMetadata {
  const TextDownloadMetadata({required this.format, this.offeredSizeBytes});

  final TextFormat format;
  final int? offeredSizeBytes;

  String encode() => jsonEncode({
    'textFormat': format.wireName,
    'offeredSizeBytes': ?offeredSizeBytes,
  });

  /// The metadata in [json], or null when it is absent or not this shape.
  static TextDownloadMetadata? decode(String? json) {
    if (json == null) return null;
    try {
      final map = jsonDecode(json);
      if (map is! Map) return null;
      final format = map['textFormat'];
      final size = map['offeredSizeBytes'];
      final parsed = format is String ? TextFormat.fromWireName(format) : null;
      if (parsed == null) return null;
      return TextDownloadMetadata(
        format: parsed,
        offeredSizeBytes: size is int ? size : null,
      );
    } on FormatException {
      return null;
    }
  }
}

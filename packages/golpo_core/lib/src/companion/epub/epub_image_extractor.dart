/// Image extraction for EPUB chapters (add-companion-texts task 2.5; design
/// D3 "image decode capped at 40 megapixels with downscaling", D4, D7, D15).
///
/// For each [EpubImageReference] the converter found, [extractEpubImages]
/// reads the staged archive file with a size bound, sniffs the real format
/// from its bytes and refuses a mismatch with the declared media type,
/// reads the pixel size from the header and refuses oversized images BEFORE
/// any pixel buffer exists (the `image` package's header pass, the one the
/// cover pipeline uses: `reencodeCover`), decodes the first frame only,
/// bakes EXIF orientation, scales the longest edge down to
/// [CompanionTextLimits.maxImageEdge], strips metadata and writes
/// `img/<name>` atomically below the cache directory. JPEG stays JPEG;
/// PNG, GIF and WebP are stored as PNG.
///
/// A refused or failing image never fails the chapter or the book:
/// [applyEpubImages] replaces its block with its alternative text (or drops
/// it) and the result carries a warning. Only manifest items the converter
/// referenced are read: remote and `data:` images never reach this stage.
/// Pure Dart, runs in the ingest worker isolate.
library;

import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../../library/import/import_file_system.dart';
import '../ingest/epub_archive_guard.dart';
import '../ingest/limits.dart';
import '../model/text_model.dart';
import 'epub_content_converter.dart';
import 'epub_package_reader.dart' show readStagedEpubFile;

/// One image written to the cache.
final class StoredEpubImage {
  const StoredEpubImage({
    required this.path,
    required this.width,
    required this.height,
    required this.bytes,
  });

  /// The model path, `img/<name>`.
  final String path;

  /// Stored pixel size.
  final int width;
  final int height;

  /// Stored file size.
  final int bytes;

  @override
  String toString() => 'StoredEpubImage($path ${width}x$height, $bytes B)';
}

/// What image extraction ended with.
final class EpubImageExtraction {
  const EpubImageExtraction({
    required this.stored,
    required this.refused,
    required this.warnings,
    required this.cancelled,
  });

  /// Stored images by model path.
  final Map<String, StoredEpubImage> stored;

  /// Model path to the (English, log-only) reason of each image left out.
  final Map<String, String> refused;

  /// One line per refused image, capped at
  /// [CompanionTextLimits.maxEpubWarnings].
  final List<String> warnings;

  /// True when cancellation stopped it; the rest was not processed.
  final bool cancelled;

  /// Total bytes stored.
  int get totalBytes => stored.values.fold(0, (s, i) => s + i.bytes);
}

/// Extracts [images] from [staged] into `<cacheDirectory>/img/`. At most
/// [maxImages] images and [maxTotalBytes] stored bytes; later images are
/// refused with a warning. Never
/// throws for image content; a storage failure while writing is an
/// [ImportIoException] only for the cache directory itself (an image that
/// cannot be written is refused). [onProgress] gets the share done, 0 to 1,
/// after each image.
Future<EpubImageExtraction> extractEpubImages({
  required ImportFileSystem fileSystem,
  required EpubArchiveStaged staged,
  required List<EpubImageReference> images,
  required String cacheDirectory,
  bool Function()? isCancelled,
  void Function(double fraction)? onProgress,
  int maxImages = CompanionTextLimits.maxImagesPerText,
  int maxTotalBytes = CompanionTextLimits.maxImageTotalBytes,
}) {
  final files = {for (final f in staged.files) f.name: f};
  return storeImages(
    fileSystem: fileSystem,
    images: [
      for (final ref in images)
        ImageToStore(
          path: ref.path,
          label: ref.archivePath,
          mediaType: ref.mediaType,
          read: () async {
            final file = files[ref.archivePath];
            if (file == null) return null;
            return readStagedEpubFile(
              fileSystem,
              file,
              CompanionTextLimits.maxImageFileBytes,
            );
          },
        ),
    ],
    cacheDirectory: cacheDirectory,
    isCancelled: isCancelled,
    onProgress: onProgress,
    maxImages: maxImages,
    maxTotalBytes: maxTotalBytes,
  );
}

/// One image to decode and store, wherever its bytes come from (an EPUB
/// archive file, a MOBI image record).
final class ImageToStore {
  const ImageToStore({
    required this.path,
    required this.label,
    required this.mediaType,
    required this.read,
  });

  /// The model path, `img/<name>`.
  final String path;

  /// Where it came from, for warnings.
  final String label;

  /// The declared media type, checked against the bytes.
  final String mediaType;

  /// Reads the encoded bytes: null when they are absent or over the file
  /// limit. May throw [ImportIoException] (the image is refused).
  final Future<Uint8List?> Function() read;
}

/// The one image path of every format: bounded decode, downscale, metadata
/// stripping ([processEpubImage]) and an atomic write to
/// `<cacheDirectory>/img/<name>`. See [extractEpubImages].
Future<EpubImageExtraction> storeImages({
  required ImportFileSystem fileSystem,
  required List<ImageToStore> images,
  required String cacheDirectory,
  bool Function()? isCancelled,
  void Function(double fraction)? onProgress,
  int maxImages = CompanionTextLimits.maxImagesPerText,
  int maxTotalBytes = CompanionTextLimits.maxImageTotalBytes,
}) async {
  final stored = <String, StoredEpubImage>{};
  final refused = <String, String>{};
  final warnings = <String>[];
  var total = 0;
  var directoryReady = false;
  var done = 0;

  void refuse(ImageToStore ref, String why) {
    refused[ref.path] = why;
    if (warnings.length < CompanionTextLimits.maxEpubWarnings) {
      warnings.add('${ref.label}: image omitted ($why)');
    }
  }

  for (final ref in images) {
    if (isCancelled?.call() ?? false) {
      return EpubImageExtraction(
        stored: stored,
        refused: refused,
        warnings: warnings,
        cancelled: true,
      );
    }
    onProgress?.call(images.isEmpty ? 1 : done / images.length);
    done++;
    if (stored.containsKey(ref.path) || refused.containsKey(ref.path)) continue;
    if (!TextImageBlock.isSafePath(ref.path)) {
      refuse(ref, 'unsafe stored name');
      continue;
    }
    if (stored.length >= maxImages) {
      refuse(ref, 'too many images');
      continue;
    }
    final Uint8List? source;
    try {
      source = await ref.read();
    } on ImportIoException catch (e) {
      refuse(ref, 'unreadable: ${e.message}');
      continue;
    }
    if (source == null) {
      refuse(ref, 'not available or too large');
      continue;
    }
    final processed = processEpubImage(source, ref.mediaType);
    if (processed is EpubImageProcessedRefused) {
      refuse(ref, processed.reason);
      continue;
    }
    final ok = processed as EpubImageProcessed;
    if (total + ok.bytes.length > maxTotalBytes) {
      refuse(ref, 'total image size limit reached');
      continue;
    }
    final name = ref.path.substring('img/'.length);
    final directory = '$cacheDirectory/img';
    final target = '$directory/$name';
    final partial = '$directory/.$name.part';
    try {
      if (!directoryReady) {
        await fileSystem.createDirectory(directory, recursive: true);
        directoryReady = true;
      }
      final writer = await fileSystem.createWrite(partial);
      try {
        await writer.write(ok.bytes, ok.bytes.length);
        await writer.flush();
      } finally {
        await writer.close();
      }
      await fileSystem.rename(partial, target);
    } on ImportIoException catch (e) {
      try {
        await fileSystem.delete(partial);
      } on Object {
        // Best effort.
      }
      refuse(ref, 'could not be written: ${e.message}');
      continue;
    }
    total += ok.bytes.length;
    stored[ref.path] = StoredEpubImage(
      path: ref.path,
      width: ok.width,
      height: ok.height,
      bytes: ok.bytes.length,
    );
  }
  return EpubImageExtraction(
    stored: stored,
    refused: refused,
    warnings: warnings,
    cancelled: false,
  );
}

/// The outcome of [processEpubImage].
sealed class EpubImageOutcome {
  const EpubImageOutcome();
}

/// An image ready to store.
final class EpubImageProcessed extends EpubImageOutcome {
  const EpubImageProcessed(this.bytes, this.width, this.height);
  final Uint8List bytes;
  final int width;
  final int height;
}

/// An image that was refused, with an English reason for logs.
final class EpubImageProcessedRefused extends EpubImageOutcome {
  const EpubImageProcessedRefused(this.reason);
  final String reason;
}

enum _Kind { png, jpeg, gif, webp }

_Kind? _sniff(Uint8List b) {
  if (b.length >= 8 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47 &&
      b[4] == 0x0D &&
      b[5] == 0x0A &&
      b[6] == 0x1A &&
      b[7] == 0x0A) {
    return _Kind.png;
  }
  if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
    return _Kind.jpeg;
  }
  if (b.length >= 6 &&
      b[0] == 0x47 &&
      b[1] == 0x49 &&
      b[2] == 0x46 &&
      b[3] == 0x38 &&
      (b[4] == 0x37 || b[4] == 0x39) &&
      b[5] == 0x61) {
    return _Kind.gif;
  }
  if (b.length >= 12 &&
      b[0] == 0x52 && // RIFF
      b[1] == 0x49 &&
      b[2] == 0x46 &&
      b[3] == 0x46 &&
      b[8] == 0x57 && // WEBP
      b[9] == 0x45 &&
      b[10] == 0x42 &&
      b[11] == 0x50) {
    return _Kind.webp;
  }
  return null;
}

_Kind? _declared(String mediaType) => switch (mediaType.toLowerCase()) {
  'image/png' => _Kind.png,
  'image/jpeg' || 'image/jpg' => _Kind.jpeg,
  'image/gif' => _Kind.gif,
  'image/webp' => _Kind.webp,
  _ => null,
};

/// Validates, decodes, downscales and re-encodes one image. Pure; never
/// throws for image data. Exposed for tests.
EpubImageOutcome processEpubImage(Uint8List bytes, String declaredMediaType) {
  if (bytes.isEmpty) return const EpubImageProcessedRefused('empty file');
  if (bytes.length > CompanionTextLimits.maxImageFileBytes) {
    return const EpubImageProcessedRefused('file too large');
  }
  final kind = _sniff(bytes);
  if (kind == null) {
    return const EpubImageProcessedRefused('not a PNG, JPEG, GIF or WebP');
  }
  if (kind != _declared(declaredMediaType)) {
    return EpubImageProcessedRefused(
      'content is ${kind.name}, declared $declaredMediaType',
    );
  }
  final img.Decoder decoder = switch (kind) {
    _Kind.png => img.PngDecoder(),
    _Kind.jpeg => img.JpegDecoder(),
    _Kind.gif => img.GifDecoder(),
    _Kind.webp => img.WebPDecoder(),
  };
  try {
    // Header-only pass: the size is known before any pixel is allocated.
    final info = decoder.startDecode(bytes);
    if (info == null || info.width <= 0 || info.height <= 0) {
      return const EpubImageProcessedRefused('unreadable image header');
    }
    if (info.width > CompanionTextLimits.maxImageDimension ||
        info.height > CompanionTextLimits.maxImageDimension) {
      return EpubImageProcessedRefused(
        'declared size ${info.width}x${info.height} is absurd',
      );
    }
    if (info.width * info.height >
        CompanionTextLimits.maxImageMegapixels * 1000 * 1000) {
      return EpubImageProcessedRefused(
        'declared size ${info.width}x${info.height} is over '
        '${CompanionTextLimits.maxImageMegapixels} megapixels',
      );
    }
    // First frame only: an animation keeps its first picture.
    var image = decoder.decode(bytes, frame: 0);
    if (image == null) {
      return const EpubImageProcessedRefused('could not be decoded');
    }
    if (image.width != info.width || image.height != info.height) {
      if (image.width * image.height >
          CompanionTextLimits.maxImageMegapixels * 1000 * 1000) {
        return const EpubImageProcessedRefused('decoded size over the limit');
      }
    }
    image = img.bakeOrientation(image);
    final asJpeg = kind == _Kind.jpeg;
    if (asJpeg && image.numChannels != 3) {
      image = image.convert(numChannels: 3);
    }
    final longest = image.width > image.height ? image.width : image.height;
    if (longest > CompanionTextLimits.maxImageEdge) {
      image = image.width >= image.height
          ? img.copyResize(
              image,
              width: CompanionTextLimits.maxImageEdge,
              interpolation: img.Interpolation.average,
            )
          : img.copyResize(
              image,
              height: CompanionTextLimits.maxImageEdge,
              interpolation: img.Interpolation.average,
            );
    }
    image.exif.clear();
    image.iccProfile = null;
    image.textData = null;
    final encoded = asJpeg
        ? img.encodeJpg(image, quality: CompanionTextLimits.imageJpegQuality)
        : img.encodePng(image);
    return EpubImageProcessed(
      Uint8List.fromList(encoded),
      image.width,
      image.height,
    );
  } on Object {
    return const EpubImageProcessedRefused('could not be decoded');
  }
}

/// [chapters] with every image block settled by [extraction]: a stored
/// image gets its stored size; a refused one becomes a paragraph of its
/// alternative text, or is dropped when it has none (its anchors stay on an
/// empty paragraph so links to it still resolve). Blocks nested in quotes
/// and lists are settled too. A path in neither map is treated as refused.
List<TextChapter> applyEpubImages(
  List<TextChapter> chapters,
  EpubImageExtraction extraction,
) => [
  for (final c in chapters)
    TextChapter(
      id: c.id,
      title: c.title,
      blocks: _settle(c.blocks, extraction.stored),
    ),
];

List<TextBlock> _settle(
  List<TextBlock> blocks,
  Map<String, StoredEpubImage> stored,
) {
  final out = <TextBlock>[];
  for (final b in blocks) {
    switch (b) {
      case TextImageBlock():
        final s = stored[b.path];
        if (s != null) {
          out.add(
            TextImageBlock(
              path: b.path,
              altText: b.altText,
              width: s.width,
              height: s.height,
              anchorIds: b.anchorIds,
              layout: b.layout,
            ),
          );
        } else if (b.altText.isNotEmpty) {
          out.add(
            ParagraphBlock(
              [TextRun(b.altText)],
              anchorIds: b.anchorIds,
              layout: b.layout,
            ),
          );
        } else if (b.anchorIds.isNotEmpty) {
          out.add(
            ParagraphBlock(const [], anchorIds: b.anchorIds, layout: b.layout),
          );
        }
      case BlockQuoteBlock():
        out.add(
          BlockQuoteBlock(
            _settle(b.blocks, stored),
            anchorIds: b.anchorIds,
            layout: b.layout,
          ),
        );
      case ListBlock():
        out.add(
          ListBlock(
            ordered: b.ordered,
            start: b.start,
            items: [
              for (final i in b.items) TextListItem(_settle(i.blocks, stored)),
            ],
            anchorIds: b.anchorIds,
            layout: b.layout,
          ),
        );
      default:
        out.add(b);
    }
  }
  return out;
}

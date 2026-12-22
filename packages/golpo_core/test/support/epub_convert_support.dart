/// Stages an EPUB, reads its package and converts its content documents
/// (add-companion-texts tasks 2.3 and 2.4), for the converter tests and the
/// text-reader steps.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart'
    show IoImportFileSystem, createIoZipInflater;

import 'zip_fixtures.dart';

/// Records every path read or statted.
final class ReadRecordingFileSystem implements ImportFileSystem {
  ReadRecordingFileSystem([this.inner = const IoImportFileSystem()]);
  final ImportFileSystem inner;
  final reads = <String>[];

  @override
  Future<ChunkReader> openRead(String path) {
    reads.add(path);
    return inner.openRead(path);
  }

  @override
  Future<ImportEntryInfo?> stat(String path) {
    reads.add(path);
    return inner.stat(path);
  }

  @override
  Future<ChunkWriter> createWrite(String path) => inner.createWrite(path);
  @override
  Future<void> createDirectory(String path, {bool recursive = false}) =>
      inner.createDirectory(path, recursive: recursive);
  @override
  Future<void> rename(String from, String to) => inner.rename(from, to);
  @override
  Future<void> delete(String path) => inner.delete(path);
  @override
  Future<List<String>> list(String path) => inner.list(path);
  @override
  Future<String> resolveLinks(String path) => inner.resolveLinks(path);
}

/// A converted EPUB: its package, the content result, the staging
/// directory and every path read while converting the content.
typedef ConvertedEpub = ({
  EpubPackage package,
  EpubContentResult result,
  String stagingDirectory,
  List<String> contentReads,
  EpubImageExtraction? extraction,
  Map<String, int> imageFiles,
  List<String> imageReads,
  List<TextChapter> settledChapters,
});

/// Stages [bytes] in a fresh temporary directory (deleted afterwards),
/// reads the package, converts the content and extracts its images. Throws a [StateError] when
/// the guard or the package reader refuses the book.
Future<ConvertedEpub> convertEpubBytes(List<int> bytes) async {
  final dir = Directory.systemTemp.createTempSync('golpo_epub_convert');
  try {
    File('${dir.path}/book.epub').writeAsBytesSync(bytes);
    final fs = ReadRecordingFileSystem();
    final staged =
        await EpubArchiveGuard(
          fileSystem: fs,
          inflater: createIoZipInflater,
        ).extract(
          archivePath: '${dir.path}/book.epub',
          stagingDirectory: '${dir.path}/staging',
        );
    if (staged is! EpubArchiveStaged) {
      throw StateError('guard refused: $staged');
    }
    final read = await readEpubPackage(fileSystem: fs, staged: staged);
    if (read is! EpubPackageRead) throw StateError('package refused: $read');
    fs.reads.clear();
    final result = await convertEpubContent(
      fileSystem: fs,
      staged: staged,
      package: read.package,
    );
    final contentReads = List.of(fs.reads);
    fs.reads.clear();
    EpubImageExtraction? extraction;
    var settled = <TextChapter>[];
    final imageFiles = <String, int>{};
    if (result is EpubContentConverted) {
      final cache = '${dir.path}/cache';
      Directory(cache).createSync();
      extraction = await extractEpubImages(
        fileSystem: fs,
        staged: staged,
        images: result.images,
        cacheDirectory: cache,
      );
      settled = applyEpubImages(result.chapters, extraction);
      final images = Directory('$cache/img');
      if (images.existsSync()) {
        for (final f in images.listSync().whereType<File>()) {
          imageFiles[f.uri.pathSegments.last] = f.lengthSync();
        }
      }
    }
    return (
      package: read.package,
      result: result,
      stagingDirectory: staged.stagingDirectory,
      contentReads: contentReads,
      extraction: extraction,
      imageFiles: imageFiles,
      imageReads: List.of(fs.reads),
      settledChapters: settled,
    );
  } finally {
    dir.deleteSync(recursive: true);
  }
}

/// The chapters of [epub], which must have converted, with their images
/// settled by the extraction (task 2.5).
List<TextChapter> convertedChapters(ConvertedEpub epub) {
  final r = epub.result;
  if (r is! EpubContentConverted) throw StateError('refused: $r');
  return epub.settledChapters;
}

/// An EPUB 3 whose spine is one document per entry of [chapters] (manifest
/// id to the document's full source, stored as `OEBPS/<id>.xhtml`), with no
/// navigation document.
Uint8List epubWithChapters(
  Map<String, String> chapters, {
  Map<String, List<int>> images = const {},
  Map<String, String> stylesheets = const {},
}) => buildZip([
  ZipFixtureEntry('mimetype', ascii.encode('application/epub+zip'), method: 0),
  ZipFixtureEntry('META-INF/container.xml', utf8.encode(_container)),
  ZipFixtureEntry(
    'OEBPS/content.opf',
    utf8.encode(
      '<?xml version="1.0" encoding="UTF-8"?>'
      '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" '
      'unique-identifier="id"><metadata '
      'xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">'
      'golpo-chapters</dc:identifier><dc:title>Chapters</dc:title>'
      '</metadata><manifest>'
      '${[for (final id in chapters.keys) '<item id="$id" href="$id.xhtml" media-type="application/xhtml+xml"/>'].join()}'
      '${[for (final name in images.keys) '<item id="${name.replaceAll('.', '_')}" href="$name" media-type="image/png"/>'].join()}'
      '${[for (final name in stylesheets.keys) '<item id="css_${name.replaceAll('.', '_')}" href="$name" media-type="text/css"/>'].join()}'
      '</manifest><spine>'
      '${[for (final id in chapters.keys) '<itemref idref="$id"/>'].join()}'
      '</spine></package>',
    ),
  ),
  for (final MapEntry(key: id, value: source) in chapters.entries)
    ZipFixtureEntry('OEBPS/$id.xhtml', utf8.encode(source)),
  for (final MapEntry(key: name, value: bytes) in images.entries)
    ZipFixtureEntry('OEBPS/$name', bytes, method: 0),
  for (final MapEntry(key: name, value: css) in stylesheets.entries)
    ZipFixtureEntry('OEBPS/$name', utf8.encode(css)),
]);

const _container =
    '<?xml version="1.0"?><container version="1.0" '
    'xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>'
    '<rootfile full-path="OEBPS/content.opf" '
    'media-type="application/oebps-package+xml"/></rootfiles></container>';

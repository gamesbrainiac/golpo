/// What the text format fuzz test checks for one case (add-companion-texts
/// task 2.21): the property (a book within the documented limits, or a
/// refusal with the pipeline's own typed reason; nothing else escapes) and an
/// independent check of whatever was accepted, written without the parsers'
/// own limit code: it reads the files the converter left behind with
/// `dart:io` and counts what the limits in `limits.dart` bound.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart'
    show IoImportFileSystem, createIoZipInflater;

import 'fuzz_support.dart';
import 'text_fuzz_common.dart';

/// The production converter, remembering anything it throws: the pipeline
/// turns a throw into a plain "corrupt" refusal, which would hide a crash.
final class SpyConverter implements TextConverter {
  SpyConverter() : inner = productionTextConverter();

  final TextConverter inner;
  Object? thrown;
  StackTrace? stack;

  @override
  Future<TextConversionResult> convert(
    TextConversionRequest request, {
    required ImportFileSystem fileSystem,
    required bool Function() isCancelled,
    void Function(double fraction)? onProgress,
  }) async {
    try {
      return await inner.convert(
        request,
        fileSystem: fileSystem,
        isCancelled: isCancelled,
        onProgress: onProgress,
      );
    } catch (e, s) {
      thrown = e;
      stack = s;
      rethrow;
    }
  }
}

/// Text of a caught internal error: the shapes `'$e'` takes for the Dart
/// errors a missing bounds or null check raises, and the MOBI readers' own
/// marker for a bug they caught.
final RegExp _internalError = RegExp(
  r'^unexpected:|RangeError|StateError|Bad state|TypeError|NoSuchMethodError|'
  r'Null check|Invalid argument|Stack Overflow|is not a subtype|'
  r'Concurrent modification|Unsupported operation|FormatException|'
  r"type 'Null'|Invalid radix|Not a constant|LateInitializationError|"
  r'AssertionError|OutOfMemory|Instance of ',
);

bool looksInternal(String detail) => _internalError.hasMatch(detail);

/// Counts per mutation kind: accepted, refused.
class KindTally {
  final accepted = <String, int>{};
  final refused = <String, int>{};
  final byFormat = <String, int>{};
  final acceptedByFormat = <String, int>{};
  final refusedByFormat = <String, int>{};
  final oracle = <String, Map<Cert, int>>{};
  final refusals = <String, int>{};

  void note(FuzzCase c, {required bool accepted, String? reason}) {
    byFormat.update(c.format, (n) => n + 1, ifAbsent: () => 1);
    (accepted ? acceptedByFormat : refusedByFormat).update(
      c.format,
      (n) => n + 1,
      ifAbsent: () => 1,
    );
    if (reason != null) {
      refusals.update('${c.format} $reason', (n) => n + 1, ifAbsent: () => 1);
    }
    oracle
        .putIfAbsent(c.format, () => {for (final x in Cert.values) x: 0})
        .update(c.cert, (n) => n + 1);
    for (final k in c.kinds.toSet()) {
      (accepted ? this.accepted : refused).update(
        '${c.format} $k',
        (n) => n + 1,
        ifAbsent: () => 1,
      );
    }
    if (c.muts.isEmpty) {
      (accepted ? this.accepted : refused).update(
        '${c.format} (no mutation)',
        (n) => n + 1,
        ifAbsent: () => 1,
      );
    }
  }
}

Never _fail(String message) => throw FuzzFailure(message);

/// Runs [c] through the worker half of the real pipeline in [dir] and checks
/// it. Throws [FuzzFailure] on any violation.
Future<void> runAndCheck(
  FuzzCase c,
  Directory dir,
  FuzzRecorder rec,
  KindTally tally,
) async {
  const fs = IoImportFileSystem();
  final input = File('${dir.path}/input.bin')..writeAsBytesSync(c.bytes);
  final spy = SpyConverter();
  final stage = '${dir.path}/stage';
  final TextPrepareResult result = await runTextPrepareJob(
    TextPrepareJob(
      source: TextFileSource(
        path: input.path,
        sizeBytes: c.bytes.length,
        displayName: 'book.${c.format}',
      ),
      stagingDirectory: stage,
      parseTimeout: CompanionTextLimits.parseTimeout,
    ),
    fileSystem: fs,
    inflater: createIoZipInflater,
    converter: spy,
    isCancelled: () => false,
  );
  if (spy.thrown != null) {
    _fail(
      'the converter threw ${spy.thrown.runtimeType}: ${spy.thrown}\n'
      '${spy.stack.toString().split('\n').take(10).join('\n')}',
    );
  }
  switch (result) {
    case TextPrepareRefused(:final stage, :final reason, :final detail):
      rec.outcome = '${c.format} refused ${reason.name}';
      tally.note(c, accepted: false, reason: reason.name);
      if (detail.startsWith('conversion took longer')) {
        _fail('the conversion hit its time budget: $detail');
      }
      final guardStage =
          c.format == 'epub' && stage == TextIngestStage.validating;
      if (!guardStage && looksInternal(detail)) {
        _fail(
          'an internal error was caught and reported as a refusal: $detail',
        );
      }
      if (c.cert == Cert.accept) {
        _fail(
          'refused ${reason.name} at ${stage.name} ("$detail") although '
          'the mutations ${c.kinds} change nothing the rules look at',
        );
      }
      final allowed = c.reasons;
      if (c.cert == Cert.reject &&
          allowed != null &&
          !allowed.contains(reason)) {
        _fail(
          'refused as ${reason.name} ("$detail"), the rules say one of '
          '${allowed.map((r) => r.name).toList()}',
        );
      }
    case TextPrepared():
      rec.outcome = '${c.format} accepted';
      tally.note(c, accepted: true);
      if (c.cert == Cert.reject) {
        _fail('accepted a file that certainly breaks a rule: ${c.kinds}');
      }
      await _checkAccepted(c, input, stage, result);
    case TextPrepareFailed(:final stage, :final detail):
      _fail('the pipeline failed at ${stage.name}: $detail');
    case TextPrepareCancelled():
      _fail('the pipeline reported a cancel nobody asked for');
  }
}

// ---------------------------------------------------- accepted books

final RegExp _cacheFile = RegExp(
  r'^(manifest\.json|\d{1,9}\.json|words\.json|img|img/[A-Za-z0-9][A-Za-z0-9_.-]{0,63})$',
);

Future<void> _checkAccepted(
  FuzzCase c,
  File input,
  String stage,
  TextPrepared prepared,
) async {
  final format = c.format;
  if (c.cert == Cert.accept && prepared.format.wireName != format) {
    _fail('the file was detected as ${prepared.format.wireName}, not $format');
  }
  if (prepared.sizeBytes != c.bytes.length) {
    _fail('stored size ${prepared.sizeBytes} is not ${c.bytes.length}');
  }
  if (prepared.sha256 != crypto.sha256.convert(c.bytes).toString()) {
    _fail('the stored hash is not the SHA-256 of the input');
  }
  final conversion = prepared.conversion;
  if (conversion.chapterCount < 1 ||
      conversion.chapterCount > CompanionTextLimits.maxTextChapters) {
    _fail('chapter count ${conversion.chapterCount} is outside 1..5000');
  }
  for (final w in conversion.notes.warnings) {
    if (looksInternal(w)) _fail('a warning reports an internal error: $w');
  }

  // Only the committed tree is left in staging, with the original unchanged.
  final top = Directory(stage).listSync(followLinks: false);
  if (top.any((e) => e is Link)) _fail('a link in staging');
  final names = [for (final e in top) e.path.split('/').last];
  if (names.length != 1 || names.single != TextStagingLayout.text) {
    _fail('staging holds $names, not just ${TextStagingLayout.text}');
  }
  final textDir = '$stage/${TextStagingLayout.text}';
  final original = File(
    '$textDir/${TextStagingLayout.originalName(prepared.format)}',
  );
  if (!original.existsSync() || !_same(original.readAsBytesSync(), c.bytes)) {
    _fail('the stored original differs from the input');
  }

  // The cache directory: names, sizes, no links.
  final cache = Directory('$textDir/${TextStagingLayout.chapters}');
  var imageCount = 0;
  var imageBytes = 0;
  final imageFiles = <String, int>{};
  final raw = StringBuffer();
  for (final e in cache.listSync(recursive: true, followLinks: false)) {
    if (e is Link) _fail('a link in the cache: ${e.path}');
    final rel = e.path.substring(cache.path.length + 1);
    if (!_cacheFile.hasMatch(rel)) _fail('an unexpected cache file: $rel');
    if (e is! File) continue;
    final size = e.lengthSync();
    if (rel.startsWith('img/')) {
      imageCount++;
      imageBytes += size;
      imageFiles[rel] = size;
      if (size > CompanionTextLimits.maxImageFileBytes) {
        _fail('stored image $rel is $size bytes');
      }
      _checkImageHeader(rel, e.readAsBytesSync());
    } else {
      if (size > CompanionTextLimits.maxChapterFileBytes) {
        _fail('cache file $rel is $size bytes, the limit is 16 MiB');
      }
      raw.write(
        latin1.decode(e.readAsBytesSync(), allowInvalid: true).toLowerCase(),
      );
    }
  }
  if (imageCount > CompanionTextLimits.maxImagesPerText) {
    _fail('$imageCount images stored, the limit is 1000');
  }
  if (imageBytes > CompanionTextLimits.maxImageTotalBytes) {
    _fail('$imageBytes image bytes stored, the limit is 150 MiB');
  }

  // Nothing planted in a script, handler or hidden place survives, in any
  // cache file (chapters, manifest, titles).
  final rawText = raw.toString();
  for (final s in c.forbidden) {
    if (rawText.contains(s)) _fail('planted content "$s" reached the cache');
  }

  // The model, read back through the cache's own reader.
  const fs = IoImportFileSystem();
  final store = TextCacheStore(fs, cache.path);
  final opened = await store.open(currentVersion: conversion.convertedVersion);
  if (opened is! TextCacheReady) _fail('the cache does not open: $opened');
  final manifest = opened.manifest;
  if (manifest.chapters.length != conversion.chapterCount) {
    _fail(
      'manifest lists ${manifest.chapters.length} chapters, the converter '
      'reported ${conversion.chapterCount}',
    );
  }
  final ids = <String>{};
  final idPattern = RegExp(r'^[A-Za-z0-9_-]+$');
  for (final ref in manifest.chapters) {
    if (!idPattern.hasMatch(ref.id) || !ids.add(ref.id)) {
      _fail('chapter id "${ref.id}" is invalid or repeated');
    }
  }
  final chapters = <TextChapter>[];
  for (var i = 0; i < manifest.chapters.length; i++) {
    final read = await store.readChapter(manifest, i);
    if (read is! TextChapterReady) _fail('chapter $i does not read: $read');
    chapters.add(read.chapter);
  }
  final anchors = <String, Set<String>>{
    for (final ch in chapters)
      ch.id: {for (final b in ch.blocks) ...b.anchorIds},
  };
  final ctx = _Walk(format, ids, anchors, imageFiles.keys.toSet());
  var totalChars = 0;
  for (final ch in chapters) {
    ctx.chapterChars = 0;
    ctx.nodes = 0;
    if (ch.blocks.length > CompanionTextLimits.maxBlocksPerChapter) {
      _fail('chapter ${ch.id} has ${ch.blocks.length} top-level blocks');
    }
    if (ch.title.runes.length > 400) {
      _fail('chapter title of ${ch.title.runes.length} characters');
    }
    ctx._blocks(ch.blocks, 0, ch.id);
    if (ctx.nodes > CompanionTextLimits.maxNodesPerChapter) {
      _fail('chapter ${ch.id} has ${ctx.nodes} nodes');
    }
    if (ctx.chapterChars > CompanionTextLimits.maxXhtmlChapterChars) {
      _fail('chapter ${ch.id} has ${ctx.chapterChars} characters of text');
    }
    totalChars += ctx.chapterChars;
  }
  final bound = switch (format) {
    'txt' => c.bytes.length * 2 + 1000,
    'mobi' => CompanionTextLimits.maxMobiTextBytes,
    _ =>
      CompanionTextLimits.maxTextChapters *
          CompanionTextLimits.maxXhtmlChapterChars,
  };
  if (totalChars > bound) {
    _fail('$totalChars characters of text from ${c.bytes.length} bytes');
  }
  if ((manifest.title?.length ?? 0) > 100000) _fail('a huge book title');
}

bool _same(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The size an image file says it has, read without the `image` package: a
/// stored image is a PNG or a JPEG, no side over 1600 pixels, under 40
/// megapixels.
void _checkImageHeader(String name, Uint8List b) {
  int? w;
  int? h;
  if (b.length > 24 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47) {
    w = b.get32(16);
    h = b.get32(20);
  } else if (b.length > 4 && b[0] == 0xFF && b[1] == 0xD8) {
    var i = 2;
    while (i + 9 < b.length) {
      if (b[i] != 0xFF) {
        i++;
        continue;
      }
      final m = b[i + 1];
      if (m == 0xFF) {
        i++;
        continue;
      }
      if (m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC) {
        h = b.get16(i + 5);
        w = b.get16(i + 7);
        break;
      }
      i += 2 + b.get16(i + 2);
    }
  } else {
    _fail('stored image $name is neither a PNG nor a JPEG');
  }
  if (w == null || h == null) _fail('stored image $name has no readable size');
  if (w < 1 ||
      h < 1 ||
      w > CompanionTextLimits.maxImageEdge ||
      h > CompanionTextLimits.maxImageEdge) {
    _fail('stored image $name is ${w}x$h, the longest edge limit is 1600');
  }
  if (w * h > CompanionTextLimits.maxImageMegapixels * 1000000) {
    _fail('stored image $name is ${w}x$h pixels');
  }
}

/// Walks a chapter's blocks counting what the limits bound.
class _Walk {
  _Walk(this.format, this.chapterIds, this.anchors, this.images);

  final String format;
  final Set<String> chapterIds;
  final Map<String, Set<String>> anchors;
  final Set<String> images;
  int chapterChars = 0;
  int nodes = 0;

  /// Longest run of UTF-16 units with no line-break opportunity: white space
  /// (not the no-break spaces), the zero-width space, hyphens and dashes, the
  /// soft hyphen, and the scripts broken between characters (CJK, kana,
  /// Hangul, Thai, Lao, Myanmar, Khmer, full-width forms), as the limit's
  /// documentation describes it.
  static int _longestRun(String t) {
    var longest = 0;
    var run = 0;
    for (final c in t.codeUnits) {
      final breaks =
          c == 0x20 ||
          (c >= 0x09 && c <= 0x0D) ||
          c == 0x2D ||
          c == 0xAD ||
          c == 0x3000 ||
          c == 0x1680 ||
          c == 0x205F ||
          (c >= 0x2000 && c <= 0x2006) ||
          (c >= 0x2010 && c <= 0x2014 && c != 0x2011) ||
          (c >= 0x0E00 && c <= 0x0EFF) ||
          (c >= 0x1000 && c <= 0x109F) ||
          (c >= 0x1780 && c <= 0x17FF) ||
          (c >= 0xF900 && c <= 0xFAFF) ||
          c == 0x2028 ||
          c == 0x2029 ||
          (c >= 0x2008 && c <= 0x200B) ||
          (c >= 0x2E80 && c <= 0x9FFF) ||
          (c >= 0xAC00 && c <= 0xD7AF) ||
          (c >= 0xFF00 && c <= 0xFFEF);
      if (breaks) {
        run = 0;
      } else if (++run > longest) {
        longest = run;
      }
    }
    return longest;
  }

  void _blocks(List<TextBlock> list, int depth, String where) {
    if (depth > CompanionTextLimits.maxBlockNesting) {
      _fail('blocks nest ${depth + 1} deep in $where');
    }
    for (final b in list) {
      nodes++;
      if (b.anchorIds.length > CompanionTextLimits.maxAnchorsPerBlock) {
        _fail('${b.anchorIds.length} anchors on one block in $where');
      }
      for (final a in b.anchorIds) {
        if (a.length > 4096) _fail('an anchor id of ${a.length} characters');
      }
      switch (b) {
        case ParagraphBlock(:final spans) || HeadingBlock(:final spans):
          final stats = _Stats();
          _spans(spans, 0, where, stats);
          final text = b.plainText;
          nodes += stats.spans;
          chapterChars += text.length;
          if (text.length > CompanionTextLimits.maxCharsPerBlock) {
            _fail('a block of ${text.length} characters in $where');
          }
          if (stats.spans > CompanionTextLimits.maxSpansPerBlock) {
            _fail('a block of ${stats.spans} spans in $where');
          }
          if (stats.links > CompanionTextLimits.maxLinksPerBlock) {
            _fail('a block of ${stats.links} links in $where');
          }
          final run = _longestRun(text);
          if (run > CompanionTextLimits.maxUnbrokenRunChars) {
            _fail('an unbroken run of $run characters in $where');
          }
        case BlockQuoteBlock(blocks: final inner):
          _blocks(inner, depth + 1, where);
        case ListBlock(:final items):
          if (items.length > CompanionTextLimits.maxBlocksPerChapter) {
            _fail('a list of ${items.length} items in $where');
          }
          for (final i in items) {
            _blocks(i.blocks, depth + 1, where);
          }
        case PreformattedBlock(:final text):
          chapterChars += text.length;
          if (text.length > CompanionTextLimits.maxTextStringChars) {
            _fail(
              'a preformatted block of ${text.length} characters in $where',
            );
          }
        case HorizontalRuleBlock():
          break;
        case TextImageBlock(:final path, :final altText):
          if (!TextImageBlock.isSafePath(path) || !images.contains(path)) {
            _fail(
              'image block "$path" is unsafe or has no stored file in $where',
            );
          }
          if (altText.length > CompanionTextLimits.maxImageAltChars * 4) {
            _fail('alternative text of ${altText.length} characters');
          }
        case TableBlock(:final rows):
          if (rows.length > CompanionTextLimits.maxTableRows) {
            _fail('a table of ${rows.length} rows in $where');
          }
          for (final row in rows) {
            if (row.length > CompanionTextLimits.maxTableColumns) {
              _fail('a table row of ${row.length} cells in $where');
            }
            nodes += row.length;
            for (final cell in row) {
              final stats = _Stats();
              _spans(cell.spans, 0, where, stats);
              nodes += stats.spans;
              for (final s in cell.spans) {
                chapterChars += _plain(s);
              }
            }
          }
      }
    }
  }

  int _plain(TextSpanNode s) => switch (s) {
    TextRun(:final text) => text.length,
    LineBreakSpan() => 0,
    StyledSpan(:final children) ||
    LinkSpan(:final children) ||
    NoteReferenceSpan(
      :final children,
    ) => children.fold(0, (a, c) => a + _plain(c)),
  };

  void _spans(List<TextSpanNode> list, int depth, String where, _Stats stats) {
    if (depth > CompanionTextLimits.maxSpanNesting) {
      _fail('spans nest ${depth + 1} deep in $where');
    }
    if (list.length > CompanionTextLimits.maxSpansPerList) {
      _fail('a span list of ${list.length} in $where');
    }
    for (final s in list) {
      stats.spans++;
      switch (s) {
        case TextRun(:final text):
          if (text.length > CompanionTextLimits.maxTextStringChars) {
            _fail('a text run of ${text.length} characters in $where');
          }
        case LineBreakSpan():
          break;
        case StyledSpan(:final children):
          _spans(children, depth + 1, where, stats);
        case LinkSpan(:final target, :final children):
          stats.links++;
          _target(target, where);
          _spans(children, depth + 1, where, stats);
        case NoteReferenceSpan(:final target, :final children):
          stats.links++;
          _target(target, where);
          _spans(children, depth + 1, where, stats);
      }
    }
  }

  void _target(TextLinkTarget t, String where) {
    switch (t) {
      case ExternalLinkTarget(:final url):
        final lower = url.toLowerCase();
        if (!(lower.startsWith('http://') || lower.startsWith('https://'))) {
          _fail('external link "$url" in $where is not http or https');
        }
        if (url.length > CompanionTextLimits.maxExternalUrlChars) {
          _fail('an external link of ${url.length} characters in $where');
        }
        if (RegExp(r'[\u0000-\u0020\u007F]').hasMatch(url)) {
          _fail('external link with control or space characters in $where');
        }
      case InternalLinkTarget(:final chapterId, :final anchorId):
        if (!chapterIds.contains(chapterId)) {
          _fail('internal link to missing chapter "$chapterId" in $where');
        }
        if (anchorId != null &&
            !(anchors[chapterId]?.contains(anchorId) ?? false)) {
          _fail('internal link to missing anchor "$anchorId" in $chapterId');
        }
    }
  }
}

class _Stats {
  int spans = 0;
  int links = 0;
}

/// The word-offset index of a linked text (add-companion-texts task 3.16,
/// design D16 "Index"): per chapter the counted words, and per top-level
/// block the offset of its first counted word, so the estimated position
/// inside a matched chapter (task 3.17) is a binary search and never a parse.
///
/// Stored as `chapters/words.json` beside the cache. The file is built from
/// the cached chapters one chapter at a time, written atomically, and read
/// back only after it is validated against the cache's manifest: it sits
/// beside untrusted converted content, so a corrupt, truncated, oversized,
/// stale or foreign file is treated as absent and rebuilt, never trusted.
///
/// Pure Dart. Positions are in words, so font size, text scale and margins
/// never change the index.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../../library/import/import_file_system.dart';
import '../ingest/limits.dart';
import '../matching/matter.dart';
import '../matching/normalise.dart';
import '../model/text_cache_store.dart';
import '../model/text_model.dart';
import 'body_word_space.dart';

/// The version of the index file AND of the counting and matter rules below.
/// Change either and bump it: a file with another version is rebuilt.
const wordIndexFormatVersion = 1;

// ---------------------------------------------------------------------------
// Counting words
// ---------------------------------------------------------------------------

final RegExp _cjk = RegExp(
  r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\u30FC]',
  unicode: true,
);
final RegExp _spaceless = RegExp(
  r'[\p{Script=Thai}\p{Script=Lao}\p{Script=Khmer}\p{Script=Myanmar}]',
  unicode: true,
);
final RegExp _letter = RegExp(r'\p{L}', unicode: true);
final RegExp _number = RegExp(r'\p{N}', unicode: true);
final RegExp _mark = RegExp(r'\p{M}', unicode: true);

const int _other = 0;
const int _alpha = 1;
const int _digit = 2;
const int _ideograph = 3;
const int _spaceLess = 4;
const int _extend = 5;

int _classOf(int rune, Map<int, int> cache) {
  if (rune < 0x80) {
    if ((rune >= 0x61 && rune <= 0x7a) || (rune >= 0x41 && rune <= 0x5a)) {
      return _alpha;
    }
    if (rune >= 0x30 && rune <= 0x39) return _digit;
    return _other;
  }
  final known = cache[rune];
  if (known != null) return known;
  final s = String.fromCharCode(rune);
  final int c;
  if (_cjk.hasMatch(s)) {
    c = _ideograph;
  } else if (_spaceless.hasMatch(s)) {
    c = _spaceLess;
  } else if (_letter.hasMatch(s)) {
    c = _alpha;
  } else if (_number.hasMatch(s)) {
    c = _digit;
  } else if (_mark.hasMatch(s)) {
    c = _extend;
  } else {
    c = _other;
  }
  if (cache.length < 4096) cache[rune] = c;
  return c;
}

/// Counts the words of [text] with a simple Unicode word-break rule (the
/// design says "simple Unicode word-break rule" and no more; these are the
/// choices, written down):
///
/// - A word is a run of letters, digits and combining marks, so "chapter12"
///   is one word.
/// - An apostrophe (`'`, `’`) or a full stop between two letters joins them
///   ("don't", "e.g"); a full stop or comma between two digits joins them
///   ("3.14", "1,000"). A trailing one ends the word and is not counted.
/// - A hyphen, dash, underscore or any other punctuation or symbol separates
///   words and is never a word itself ("well-known" is two words; "—" none).
/// - Every Han, Hiragana or Katakana character is one word (these scripts
///   have no spaces); Thai, Lao, Khmer and Myanmar runs count one word per
///   three characters, rounded up (no dictionary). Hangul, which uses
///   spaces, counts like Latin.
/// - Whitespace and control characters only separate.
///
/// Linear in the length of [text]; never throws.
int countWords(String text) {
  var words = 0;
  forEachWordRun(text, (_, _, _, _, count) => words += count);
  return words;
}

/// What a run of [forEachWordRun] is made of.
enum WordRunKind {
  /// One word of letters, digits and marks.
  word,

  /// One Han, Hiragana or Katakana character: one word.
  ideograph,

  /// A Thai, Lao, Khmer or Myanmar run: one word per three characters,
  /// rounded up.
  spaceless,
}

/// Calls [visit] for each run of [text] that [countWords] counts, in order,
/// with the code points of the text, the run's range in them, its kind and how
/// many words it counts for. The ONE implementation of the counting rules:
/// whoever needs the words themselves (the search by listening) numbers them
/// as the index does because both walk this.
void forEachWordRun(
  String text,
  void Function(
    List<int> runes,
    int start,
    int end,
    WordRunKind kind,
    int words,
  )
  visit,
) {
  if (text.isEmpty) return;
  final runes = text.runes.toList(growable: false);
  final cache = <int, int>{};
  final cls = Uint8List(runes.length);
  for (var i = 0; i < runes.length; i++) {
    cls[i] = _classOf(runes[i], cache);
  }
  var i = 0;
  while (i < runes.length) {
    final c = cls[i];
    if (c == _ideograph) {
      visit(runes, i, i + 1, WordRunKind.ideograph, 1);
      i++;
    } else if (c == _spaceLess) {
      var j = i;
      while (j < runes.length && (cls[j] == _spaceLess || cls[j] == _extend)) {
        j++;
      }
      visit(runes, i, j, WordRunKind.spaceless, (j - i + 2) ~/ 3);
      i = j;
    } else if (c == _alpha || c == _digit) {
      var last = c;
      var j = i + 1;
      while (j < runes.length) {
        final d = cls[j];
        if (d == _alpha || d == _digit) {
          last = d;
          j++;
        } else if (d == _extend) {
          j++;
        } else if (j + 1 < runes.length && _joins(runes[j], last, cls[j + 1])) {
          last = cls[j + 1];
          j += 2;
        } else {
          break;
        }
      }
      visit(runes, i, j, WordRunKind.word, 1);
      i = j;
    } else {
      i++;
    }
  }
}

bool _joins(int rune, int before, int after) {
  if (before == _alpha && after == _alpha) {
    return rune == 0x27 || rune == 0x2019 || rune == 0x2e;
  }
  if (before == _digit && after == _digit) {
    return rune == 0x2e || rune == 0x2c;
  }
  return false;
}

// ---------------------------------------------------------------------------
// Which blocks count
// ---------------------------------------------------------------------------

/// The indexes of the top-level blocks of [chapter] that are front or back
/// matter and so are not counted.
typedef MatterBlockDetector = Set<int> Function(TextChapter chapter);

const _boilerplateStarts = [
  'produced by',
  'e-text prepared by',
  'transcribed from',
  "transcriber's note",
  'transcribers note',
  '*** start of',
  '*** end of',
  'start of the project gutenberg',
  'end of the project gutenberg',
  'the project gutenberg ebook of',
];

/// Longest boilerplate paragraph recognised, in words; a longer paragraph
/// that happens to start alike is story.
const _maxBoilerplateWords = 150;

/// The default [MatterBlockDetector] (design D16: "a licence or 'Produced
/// by' header inside a chapter"). Two rules, both on the block itself:
///
/// 1. A heading whose text classifies as front or back matter by the chapter
///    matching's keyword table ([classifyMatter]) starts a run: the heading
///    and every block after it, up to the next heading of the same or a
///    higher level that is not matter, are excluded. The chapter's own
///    heading (the first block, or one that folds to the chapter's title) is
///    never a run start: a "Foreword" chapter keeps its words, and the
///    chapter-level [ChapterWordIndex.matter] flag says it is matter.
/// 2. A short paragraph that starts like Project Gutenberg boilerplate
///    ("Produced by", "*** START OF", "Transcriber's note") is excluded.
Set<int> detectMatterBlocks(TextChapter chapter) {
  final excluded = <int>{};
  final own = normaliseChapterTitle(chapter.title).nameTokens.join(' ');
  int? runLevel;
  for (var i = 0; i < chapter.blocks.length; i++) {
    final block = chapter.blocks[i];
    if (block is HeadingBlock) {
      if (runLevel != null && block.level > runLevel) {
        excluded.add(i);
        continue;
      }
      runLevel = null;
      final title = normaliseChapterTitle(block.plainText);
      final isOwn = i == 0 || title.nameTokens.join(' ') == own;
      if (!isOwn &&
          classifyMatter(
            title,
            index: i,
            count: chapter.blocks.length,
          ).isMatter) {
        runLevel = block.level;
        excluded.add(i);
      }
    } else if (runLevel != null) {
      excluded.add(i);
    } else if (block is ParagraphBlock && _isBoilerplate(block.plainText)) {
      excluded.add(i);
    }
  }
  return excluded;
}

bool _isBoilerplate(String text) {
  final head = text.trimLeft();
  final probe = (head.length > 40 ? head.substring(0, 40) : head)
      .toLowerCase()
      .replaceAll('\u2019', "'");
  for (final start in _boilerplateStarts) {
    if (probe.startsWith(start)) {
      return countWords(text) <= _maxBoilerplateWords;
    }
  }
  return false;
}

/// Whether a block of this kind carries narrated words at all. Images (their
/// alt text is not read by the narrator) and rules are never counted.
bool _isProse(TextBlock block) =>
    block is! TextImageBlock && block is! HorizontalRuleBlock;

// ---------------------------------------------------------------------------
// The index
// ---------------------------------------------------------------------------

/// A numbered run of blocks over counted words: what [PositionMap] and the
/// correction point store need from a chapter, so the same maths runs over one
/// chapter ([ChapterWordIndex]) and over the whole text body ([BodyWordSpace],
/// task 3.19).
abstract interface class BlockWordSpace {
  /// Counted words in the space.
  int get totalWords;

  /// Number of blocks.
  int get blockCount;

  /// Counted words before block [block].
  int startOfBlock(int block);

  /// Counted words of block [block].
  int wordsInBlock(int block);

  /// The block that holds counted word [word] (1-based), null when outside
  /// `1..totalWords`; never a block with zero counted words.
  int? blockOfWord(int word);
}

/// The word offsets of one chapter. [blockStarts] has one entry per
/// top-level block of the model chapter (excluded and non-prose blocks have
/// zero counted words and keep their place, so block indexes match the
/// model); entry `i` is the number of counted words before block `i`.
final class ChapterWordIndex implements BlockWordSpace {
  /// An index over [blockStarts], which must be non-decreasing, start at 0 and
  /// not pass [totalWords].
  const ChapterWordIndex({
    required this.id,
    required this.totalWords,
    required this.matter,
    required this.blockStarts,
  });

  /// The model chapter's id.
  final String id;

  /// Counted words in the chapter.
  @override
  final int totalWords;

  /// The placement of the chapter's own title: [MatterPlacement.body] for a
  /// story chapter, front or back for matter chapters. The words of a matter
  /// chapter are still counted; whole-book consumers leave them out.
  final MatterPlacement matter;

  /// Cumulative counted words before each block.
  final Int32List blockStarts;

  /// Number of top-level blocks (equals the manifest's block count).
  @override
  int get blockCount => blockStarts.length;

  /// The first counted word offset (0-based) of block [block].
  @override
  int startOfBlock(int block) => blockStarts[block];

  /// Counted words of block [block].
  @override
  int wordsInBlock(int block) =>
      (block + 1 < blockStarts.length ? blockStarts[block + 1] : totalWords) -
      blockStarts[block];

  /// The block that holds counted word [word] (1-based, so word 1 is the
  /// first counted word), by binary search; null when [word] is outside
  /// `1..totalWords`. Never a block with zero counted words.
  @override
  int? blockOfWord(int word) {
    if (word < 1 || word > totalWords) return null;
    final k = word - 1;
    var lo = 0;
    var hi = blockStarts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (blockStarts[mid] <= k) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  @override
  bool operator ==(Object other) =>
      other is ChapterWordIndex &&
      other.id == id &&
      other.totalWords == totalWords &&
      other.matter == matter &&
      _intsEqual(other.blockStarts, blockStarts);

  @override
  int get hashCode => Object.hash(id, totalWords, matter, blockStarts.length);

  @override
  String toString() =>
      'ChapterWordIndex($id, $totalWords words, '
      '$blockCount blocks, ${matter.name})';
}

bool _intsEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The word index of a whole text: one [ChapterWordIndex] per model chapter,
/// in the manifest's order.
final class WordIndex {
  /// An index of [chapters] built from a cache of [converterVersion].
  WordIndex({required this.converterVersion, required this.chapters});

  /// The converter version of the cache this was built from.
  final int converterVersion;

  /// One per model chapter, same order and count as the manifest.
  final List<ChapterWordIndex> chapters;

  Map<String, int>? _byId;

  /// The chapter with model id [id], or null.
  ChapterWordIndex? chapterById(String id) {
    final map = _byId ??= {
      for (var i = 0; i < chapters.length; i++) chapters[i].id: i,
    };
    final i = map[id];
    return i == null ? null : chapters[i];
  }

  /// Counted words of the text body: every chapter that is not front or back
  /// matter (the denominator of the whole-book estimate).
  int get bodyWords => chapters
      .where((c) => c.matter == MatterPlacement.body)
      .fold(0, (n, c) => n + c.totalWords);

  BodyWordSpace? _body;

  /// The text body (every chapter that is not front or back matter) as one
  /// word space for the whole-book estimate; derived on first use, never
  /// stored.
  BodyWordSpace get bodySpace => _body ??= BodyWordSpace(this);

  /// The text chapter and block holding body word [word] (1-based, over
  /// [bodyWords]), or null when outside `1..bodyWords`: a binary search over
  /// the cumulative chapter totals, then over the chapter's block starts.
  TextBlockRef? locateBodyWord(int word) => bodySpace.locateWord(word);

  @override
  bool operator ==(Object other) =>
      other is WordIndex &&
      other.converterVersion == converterVersion &&
      other.chapters.length == chapters.length &&
      [
        for (var i = 0; i < chapters.length; i++)
          chapters[i] == other.chapters[i],
      ].every((e) => e);

  @override
  int get hashCode => Object.hash(converterVersion, chapters.length);
}

/// Thrown when an index cannot be built (too many blocks).
final class WordIndexLimitException implements Exception {
  const WordIndexLimitException(this.message);

  final String message;

  @override
  String toString() => 'WordIndexLimitException($message)';
}

/// Builds a [WordIndex] one chapter at a time, so the whole book is never in
/// memory. Chapters must be added in manifest order.
final class WordIndexBuilder {
  /// A builder for a text of [chapterCount] chapters; [detector] decides
  /// which blocks are matter (default [detectMatterBlocks]).
  WordIndexBuilder({required this.chapterCount, MatterBlockDetector? detector})
    : _detector = detector ?? detectMatterBlocks;

  final int chapterCount;
  final MatterBlockDetector _detector;
  final List<ChapterWordIndex> _chapters = [];
  var _blocks = 0;

  /// Counts [chapter] and keeps only its offsets.
  void addChapter(TextChapter chapter) {
    _blocks += chapter.blocks.length;
    if (_blocks > CompanionTextLimits.maxWordIndexBlocks) {
      throw const WordIndexLimitException('too many blocks');
    }
    final excluded = _detector(chapter);
    final starts = Int32List(chapter.blocks.length);
    var total = 0;
    for (var i = 0; i < chapter.blocks.length; i++) {
      starts[i] = total;
      final block = chapter.blocks[i];
      if (!excluded.contains(i) && _isProse(block)) {
        total += countWords(block.plainText);
      }
    }
    final placement = classifyMatter(
      normaliseChapterTitle(chapter.title),
      index: _chapters.length,
      count: chapterCount,
    ).placement;
    _chapters.add(
      ChapterWordIndex(
        id: chapter.id,
        totalWords: total,
        matter: placement,
        blockStarts: starts,
      ),
    );
  }

  /// The finished index for a cache of [converterVersion].
  WordIndex finish(int converterVersion) => WordIndex(
    converterVersion: converterVersion,
    chapters: List.unmodifiable(_chapters),
  );
}

/// Builds the index of a whole in-memory [document] (tests, tools).
WordIndex buildWordIndex(
  TextDocument document, {
  MatterBlockDetector? detector,
}) {
  final builder = WordIndexBuilder(
    chapterCount: document.chapters.length,
    detector: detector,
  );
  document.chapters.forEach(builder.addChapter);
  return builder.finish(document.converterVersion);
}

// ---------------------------------------------------------------------------
// The file
// ---------------------------------------------------------------------------

/// A `words.json` that is not valid for its cache.
final class WordIndexFormatException implements Exception {
  const WordIndexFormatException(this.message);

  final String message;

  @override
  String toString() => 'WordIndexFormatException($message)';
}

/// Encodes [index]:
/// `{"v":1,"cv":<converter version>,"c":[["<id>",<words>,<matter 0|1|2>,[<block starts>]],...]}`.
List<int> encodeWordIndex(WordIndex index) {
  final b = StringBuffer(
    '{"v":$wordIndexFormatVersion,'
    '"cv":${index.converterVersion},"c":[',
  );
  for (var i = 0; i < index.chapters.length; i++) {
    final c = index.chapters[i];
    if (i > 0) b.write(',');
    b
      ..write('[')
      ..write(jsonEncode(c.id))
      ..write(',${c.totalWords},${c.matter.index},[')
      ..writeAll(c.blockStarts, ',')
      ..write(']]');
  }
  b.write(']}');
  return utf8.encode(b.toString());
}

/// Decodes and validates [bytes] against [manifest]: version, converter
/// version, chapter ids and block counts must all agree. Throws
/// [WordIndexFormatException] for anything else.
WordIndex decodeWordIndex(List<int> bytes, TextManifest manifest) {
  if (bytes.isEmpty ||
      bytes.length > CompanionTextLimits.maxWordIndexFileBytes) {
    throw const WordIndexFormatException('bad size');
  }
  final Object? json;
  try {
    json = jsonDecode(utf8.decode(bytes));
  } on FormatException catch (e) {
    throw WordIndexFormatException('not json: ${e.message}');
  }
  if (json is! Map<String, Object?>) {
    throw const WordIndexFormatException('not an object');
  }
  final v = json['v'];
  if (v is! int || v != wordIndexFormatVersion) {
    throw const WordIndexFormatException('unsupported format');
  }
  final cv = json['cv'];
  if (cv is! int || cv != manifest.converterVersion) {
    throw const WordIndexFormatException('converter version differs');
  }
  final list = json['c'];
  if (list is! List<Object?> || list.length != manifest.chapters.length) {
    throw const WordIndexFormatException('chapter count differs');
  }
  final chapters = <ChapterWordIndex>[];
  for (var i = 0; i < list.length; i++) {
    final ref = manifest.chapters[i];
    final e = list[i];
    if (e is! List<Object?> || e.length != 4) {
      throw WordIndexFormatException('chapter $i malformed');
    }
    final total = e[1];
    final m = e[2];
    final starts = e[3];
    if (e[0] != ref.id) throw WordIndexFormatException('chapter $i id differs');
    if (total is! int || total < 0 || total > 0x7fffffff) {
      throw WordIndexFormatException('chapter $i total invalid');
    }
    if (m is! int || m < 0 || m >= MatterPlacement.values.length) {
      throw WordIndexFormatException('chapter $i matter invalid');
    }
    if (starts is! List<Object?> || starts.length != ref.blockCount) {
      throw WordIndexFormatException('chapter $i block count differs');
    }
    final out = Int32List(starts.length);
    var prev = 0;
    for (var k = 0; k < starts.length; k++) {
      final s = starts[k];
      if (s is! int || s < prev || s > total || (k == 0 && s != 0)) {
        throw WordIndexFormatException('chapter $i offsets invalid');
      }
      out[k] = s;
      prev = s;
    }
    if (starts.isEmpty && total != 0) {
      throw WordIndexFormatException('chapter $i has words but no blocks');
    }
    chapters.add(
      ChapterWordIndex(
        id: ref.id,
        totalWords: total,
        matter: MatterPlacement.values[m],
        blockStarts: out,
      ),
    );
  }
  return WordIndex(converterVersion: cv, chapters: List.unmodifiable(chapters));
}

/// Reads, builds and writes `words.json` in a text's cache directory
/// (`Texts/<id>/chapters`). Nothing here throws: every problem is an absent
/// index, and the estimate is simply unavailable until the next attempt.
final class WordIndexStore {
  /// A store over the cache directory [directory].
  WordIndexStore(this.fileSystem, this.directory)
    : _cache = TextCacheStore(fileSystem, directory);

  final ImportFileSystem fileSystem;

  /// Absolute path of the cache directory.
  final String directory;

  final TextCacheStore _cache;

  /// The file's name.
  static const fileName = 'words.json';
  static const _chunk = 64 * 1024;

  String get _path => '$directory/$fileName';

  /// The index on disk, or null when there is none, the cache is not ready
  /// for [currentVersion], or the file is not valid for the cache.
  Future<WordIndex?> load({required int currentVersion}) async {
    final open = await _cache.open(currentVersion: currentVersion);
    if (open is! TextCacheReady) return null;
    return _read(open.manifest);
  }

  /// Builds the index from the cache, writes it, and returns it; null when
  /// the cache is not ready or a chapter is unreadable or over a limit. A
  /// write failure still returns the index (it just is not persisted).
  Future<WordIndex?> build({required int currentVersion}) async {
    final open = await _cache.open(currentVersion: currentVersion);
    if (open is! TextCacheReady) return null;
    return _build(open.manifest);
  }

  /// [load], and when that gives nothing, [build] (the lazy path for a text
  /// linked before the index existed, or whose file was lost).
  Future<WordIndex?> loadOrBuild({required int currentVersion}) async {
    final open = await _cache.open(currentVersion: currentVersion);
    if (open is! TextCacheReady) return null;
    return await _read(open.manifest) ?? await _build(open.manifest);
  }

  /// Removes the file (and a leftover temp file).
  Future<void> remove() async {
    try {
      await fileSystem.delete(_path);
      await fileSystem.delete('$_path.tmp');
    } on Object {
      // Nothing to do: the file is validated on every read.
    }
  }

  Future<WordIndex?> _build(TextManifest manifest) async {
    try {
      final builder = WordIndexBuilder(chapterCount: manifest.chapters.length);
      for (var i = 0; i < manifest.chapters.length; i++) {
        final read = await _cache.readChapter(manifest, i);
        if (read is! TextChapterReady) return null;
        builder.addChapter(read.chapter);
      }
      final index = builder.finish(manifest.converterVersion);
      final bytes = encodeWordIndex(index);
      if (bytes.length > CompanionTextLimits.maxWordIndexFileBytes) return null;
      try {
        await _writeAtomic(bytes);
      } on Object {
        // Not persisted; the next open retries.
      }
      return index;
    } on Object {
      return null;
    }
  }

  Future<WordIndex?> _read(TextManifest manifest) async {
    try {
      final info = await fileSystem.stat(_path);
      if (info == null ||
          !info.isFile ||
          info.sizeBytes > CompanionTextLimits.maxWordIndexFileBytes) {
        return null;
      }
      final reader = await fileSystem.openRead(_path);
      final out = BytesBuilder(copy: false);
      try {
        final buffer = Uint8List(_chunk);
        while (true) {
          final n = await reader.readInto(buffer, buffer.length);
          if (n == 0) break;
          out.add(Uint8List.fromList(buffer.sublist(0, n)));
          if (out.length > CompanionTextLimits.maxWordIndexFileBytes) {
            return null;
          }
        }
      } finally {
        await reader.close();
      }
      return decodeWordIndex(out.takeBytes(), manifest);
    } on Object {
      return null;
    }
  }

  Future<void> _writeAtomic(List<int> bytes) async {
    final temp = '$_path.tmp';
    await fileSystem.delete(temp);
    final writer = await fileSystem.createWrite(temp);
    try {
      final data = Uint8List.fromList(bytes);
      for (var i = 0; i < data.length; i += _chunk) {
        final end = i + _chunk < data.length ? i + _chunk : data.length;
        final slice = Uint8List.sublistView(data, i, end);
        await writer.write(slice, slice.length);
      }
      await writer.flush();
    } on Object {
      await writer.close();
      await fileSystem.delete(temp);
      rethrow;
    }
    await writer.close();
    try {
      await fileSystem.rename(temp, _path);
    } on ImportIoException catch (e) {
      if (e.kind != ImportIoErrorKind.alreadyExists) {
        await fileSystem.delete(temp);
        rethrow;
      }
      await fileSystem.delete(_path);
      await fileSystem.rename(temp, _path);
    }
  }
}

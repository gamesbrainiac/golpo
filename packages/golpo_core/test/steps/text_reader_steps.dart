/// Step definitions for the `text-reader` domain features. Every step is
/// implemented. The two large-book performance scenarios are `@owner-run` (see
/// their feature file). The fixtures are in
/// `../support/text_reader_fixtures.dart`.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/companion_link_world.dart';
import '../support/epub_convert_support.dart';
import '../support/follow_rig.dart';
import '../support/mobi_fixtures.dart' show buildMobi;
import '../support/model_walk.dart';
import '../support/text_reader_fixtures.dart';
import '../support/word_index_support.dart'
    show CachingTextConverter, paragraph, sampleWordDocument, words;
import 'library_storage_steps.dart' show runUnderNetworkGuard;
import 'registry.dart';

const _epubBytesKey = 'textReader.epubBytes';
const _epubPackageKey = 'textReader.epubPackage';
const _epubChaptersKey = 'textReader.epubChapters';
const _epubConvertedKey = 'textReader.epubConverted';

/// Stages the scenario's EPUB through the archive guard on a temporary
/// directory, reads its package (TXT-203) and converts its content
/// documents (TXT-204).
Future<void> _convertEpub(ScenarioContext ctx) async {
  final bytes = ctx.state[_epubBytesKey] as List<int>?;
  expect(bytes, isNotNull, reason: 'no EPUB was given');
  // Under the counting guard that 'no network request is made' checks.
  final epub = await runUnderNetworkGuard(ctx, () => convertEpubBytes(bytes!));
  ctx.state[_epubPackageKey] = epub.package;
  ctx.state[_epubChaptersKey] = convertedChapters(epub);
  ctx.state[_epubConvertedKey] = epub;
}

List<TextChapter> _chapters(ScenarioContext ctx) =>
    ctx.state[_epubChaptersKey]! as List<TextChapter>;

const _mobiBytesKey = 'textReader.mobiBytes';
const _mobiLinkKey = 'textReader.mobiLink';

/// A MOBI link through the real service over a temporary storage root
/// (TXT-207): the book it was linked to and the outcome.
final class _MobiLink {
  _MobiLink(this.world);

  final CompanionLinkWorld world;
  String? bookId;
  CompanionLinkOutcome? outcome;
}

_MobiLink _mobiLink(ScenarioContext ctx) {
  final existing = ctx.state[_mobiLinkKey] as _MobiLink?;
  if (existing != null) return existing;
  final link = _MobiLink(
    CompanionLinkWorld.create(realConverter: productionTextConverter()),
  );
  addTearDown(link.world.dispose);
  return ctx.state[_mobiLinkKey] = link;
}

/// Links the scenario's MOBI to a new library book.
Future<void> _linkMobi(ScenarioContext ctx) async {
  final bytes = ctx.state[_mobiBytesKey] as List<int>?;
  expect(bytes, isNotNull, reason: 'no MOBI was given');
  final s = _mobiLink(ctx);
  final bookId = s.bookId = await s.world.addBook('Tiny Novel');
  final source = await s.world.pick('book.mobi', bytes!);
  s.outcome = await s.world.service.link(source, bookId: bookId).outcome;
}

const _mobiConvertedKey = 'textReader.mobiConverted';

/// A MOBI 6 novel of [chapters] chapters with no table of contents: each
/// opens on a page break and an `h2` heading when [structured], else on a
/// "CHAPTER I." paragraph with neither.
Uint8List _mobiNovel({required bool structured, int chapters = 3}) {
  const numerals = ['I', 'II', 'III', 'IV', 'V'];
  final b = StringBuffer('<html><head><guide></guide></head><body>');
  for (var c = 0; c < chapters; c++) {
    final title = 'CHAPTER ${numerals[c]}.';
    b.write(structured ? '<mbp:pagebreak/><h2>$title</h2>' : '<p>$title</p>');
    for (var p = 0; p < 3; p++) {
      b.write(
        '<p>The boats came in at dusk, one behind the other, and the '
        'harbour filled with voices, lamps and the smell of tar.</p>',
      );
    }
  }
  b.write('</body></html>');
  return buildMobi(html: b.toString(), title: 'Harbour Lights');
}

Future<MobiContentConverted> _convertMobi(Uint8List bytes) async {
  final opened = await MobiContainer.openBytes(bytes);
  expect(opened, isA<MobiOk<MobiContainer>>(), reason: '$opened');
  final container = (opened as MobiOk<MobiContainer>).value;
  try {
    final result = await convertMobi6Content(container);
    expect(result, isA<MobiContentConverted>(), reason: '$result');
    return result as MobiContentConverted;
  } finally {
    await container.close();
  }
}

// ---- TXT-210: the registered converters, progress and the rebuild ----

Uint8List _smallPng() {
  final image = img.Image(width: 24, height: 16, numChannels: 4)
    ..clear(img.ColorRgba8(10, 120, 200, 255));
  return img.encodePng(image);
}

const _novelTitles = ['CHAPTER I.', 'CHAPTER II.', 'CHAPTER III.'];

String _novelParagraphs(int chapter) => [
  for (var p = 0; p < 3; p++)
    '<p>Chapter $chapter, paragraph $p: the boats came in at dusk and the '
        'harbour filled with voices and lamps.</p>',
].join();

/// The sample novel as a MOBI 6 book: three chapters, an image in the first.
Uint8List _sampleMobiNovel() => buildMobi(
  html:
      '<html><head><guide></guide></head><body>'
      '${[for (var c = 0; c < 3; c++) '<mbp:pagebreak/><h2>${_novelTitles[c]}</h2>'
            '${_novelParagraphs(c + 1)}${c == 0 ? '<img recindex="00001"/>' : ''}'].join()}'
      '</body></html>',
  title: 'Harbour Lights',
  images: [_smallPng()],
);

/// The same novel as an EPUB.
Uint8List _sampleEpubNovel() => epubWithChapters(
  {
    for (var c = 0; c < 3; c++)
      'c${c + 1}':
          '<?xml version="1.0" encoding="utf-8"?>'
          '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>t</title>'
          '</head><body><h2>${_novelTitles[c]}</h2>${_novelParagraphs(c + 1)}'
          '${c == 0 ? '<p><img src="art.png" alt=""/></p>' : ''}</body></html>',
  },
  images: {'art.png': _smallPng()},
);

/// The block kinds of every chapter, for comparing two books' models.
List<List<String>> _shape(List<TextChapter> chapters) => [
  for (final c in chapters)
    [for (final b in c.blocks) b.runtimeType.toString()],
];

Future<List<TextChapter>> _chaptersOf(OpenedCompanionText text) async => [
  for (var i = 0; i < text.manifest.chapters.length; i++)
    (await text.loadChapter(i))!,
];

const _sizedRunKey = 'textReader.largeLink';

final class _LargeLink {
  final fractions = <double>[];
  final gaps = <int>[];
  late CompanionLinkWorld world;
}

// ---- TXT-219: large-book performance, on the host (owner-run scenarios) ----

const _perfKey = 'textReader.perf';

/// The 5 MB book and the 100,000 word chapter of the performance scenarios.
/// The scenarios are `@owner-run` (the spec names the reference device and
/// the gate never runs them): this is the host half, the same sizes as
/// `app/integration_test/text_reader_perf_test.dart`, which holds the frame
/// numbers.
final class _Perf {
  late CompanionLinkWorld world;
  late String textId;
  late CompanionTextOpener opener;
  OpenedCompanionText? text;
  Duration firstScreen = Duration.zero;
  int paragraphs = 0;
  int words = 0;
}

_Perf _perf(ScenarioContext ctx) {
  final perf = ctx.state[_perfKey] as _Perf?;
  if (perf == null) throw StateError('no performance book was given');
  return perf;
}

/// An EPUB of 120 chapters whose archive is at least 5 MB: pseudo random
/// words so that deflate does not shrink it far below its text.
Uint8List _bigEpub() {
  final random = Random(7);
  const letters = 'abcdefghijklmnopqrstuvwxyz';
  final vocabulary = [
    for (var i = 0; i < 6000; i++)
      String.fromCharCodes([
        for (var j = 0; j < 3 + random.nextInt(8); j++)
          letters.codeUnitAt(random.nextInt(26)),
      ]),
  ];
  var paragraphs = 40;
  for (var attempt = 0; attempt < 4; attempt++) {
    final bytes = epubWithChapters({
      for (var c = 0; c < 120; c++)
        'c${c + 1}':
            '<?xml version="1.0" encoding="utf-8"?>'
            '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>t'
            '</title></head><body><h2>Chapter ${c + 1}</h2>'
            '${[
              for (var p = 0; p < paragraphs; p++) '<p>${[for (var w = 0; w < 60; w++) vocabulary[random.nextInt(vocabulary.length)]].join(' ')}</p>',
            ].join()}'
            '</body></html>',
    });
    if (bytes.length >= 5 * 1000 * 1000) return bytes;
    paragraphs = (paragraphs * 5 * 1000 * 1000 * 1.05 / bytes.length).ceil();
  }
  throw StateError('could not reach 5 MB');
}

// ---- TXT-211: the position after a replace ----

const _replaceKey = 'textReader.replace';

final class _Replace {
  final world = CompanionLinkWorld.create();
  late final store = ReadingPositionStore(database: world.db);
  late String bookId;
  late String textId;
  late TextManifest manifest;
  WordIndex? index;
  OpenedCompanionText? text;
}

/// A second book of the same three chapters shape, with equal paragraphs, so
/// that an estimate in its second chapter is a known paragraph: four
/// paragraphs of 20 words.
TextDocument _replacementDocument() => TextDocument(
  converterVersion: currentConverterVersion(TextFormat.epub),
  title: 'The Replacement',
  chapters: [
    TextChapter(
      id: 'c0',
      title: 'Chapter 1',
      blocks: [paragraph(words('a', 20)), paragraph(words('b', 20))],
    ),
    TextChapter(
      id: 'c1',
      title: 'Chapter 2',
      blocks: [for (var p = 0; p < 4; p++) paragraph(words('p$p-', 20))],
    ),
  ],
);

const _rebuildKey = 'textReader.rebuild';

final class _Rebuild {
  _Rebuild(this.world, this.textId, this.bookId, this.opener);

  final CompanionLinkWorld world;
  final String textId;
  final String bookId;
  final CompanionTextOpener opener;
  final progress = <double>[];
  CompanionTextOpenOutcome? opened;
}

const _chapter6Paragraph40 = TextLocation(chapterIndex: 5, blockIndex: 39);

final _positionManifest = TextManifest(
  converterVersion: 1,
  chapters: [
    for (var i = 0; i < 10; i++)
      TextChapterRef(id: 'c$i', title: 'Chapter $i', blockCount: 100),
  ],
);

final class _PositionBook {
  _PositionBook(this.id, this.textId);

  final String id;
  final String textId;
}

/// Reading positions through the real link service (TXT-211).
final class _PositionWorld {
  final world = CompanionLinkWorld.create();
  final clock = FakeClock();
  late final store = ReadingPositionStore(database: world.db, clock: clock);
  final books = <String, _PositionBook>{};
  final restored = <String, TextLocation>{};

  Future<_PositionBook> book(String title) async {
    final id = await world.addBook(title);
    world.converter.title = title;
    final source = await world.pick(
      'b.epub',
      world.fixture('sample-book.epub'),
    );
    final outcome = await world.service.link(source, bookId: id).outcome;
    expect(outcome, isA<CompanionLinked>(), reason: '$outcome');
    return books[title] = _PositionBook(
      id,
      (outcome as CompanionLinked).link.id,
    );
  }
}

_PositionWorld _positions(ScenarioContext ctx) {
  final existing = ctx.state['textReader.positions'] as _PositionWorld?;
  if (existing != null) return existing;
  final w = _PositionWorld();
  addTearDown(w.world.dispose);
  return ctx.state['textReader.positions'] = w;
}

/// A step ran without the step before it that sets up its state: a mistake in
/// the feature file, not an unimplemented step.
Never _missingSetup(String step) =>
    throw StateError('"$step" ran before the step that prepares it');

const _appearanceStoreKey = 'textReader.appearanceStore';
const _appearanceOtherBookKey = 'textReader.appearanceOtherBook';

/// Settings in memory, enough for [ReaderAppearanceSettings] to load and
/// save.
final class _MemorySettings implements SettingsStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> getString(String key) async => _values[key];

  @override
  Future<void> setString(String key, String value) async =>
      _values[key] = value;

  @override
  Future<int?> getInt(String key) async => int.tryParse(_values[key] ?? '');

  @override
  Future<void> setInt(String key, int value) => setString(key, '$value');

  @override
  Future<void> remove(String key) async => _values.remove(key);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

void registerTextReaderSteps(StepRegistry registry) {
  registry
    ..define('the reader settings of a first book', (ctx, args) async {
      // One settings store for the whole app: every book's reader reads it.
      final store = _MemorySettings();
      ctx.state[_appearanceStoreKey] = store;
      expect(
        await ReaderAppearanceSettings(store).load(),
        const ReaderAppearance(),
        reason: 'a fresh store gives the defaults',
      );
    })
    ..define('the user picks sans and relaxed spacing', (ctx, args) async {
      final settings = ReaderAppearanceSettings(
        ctx.state[_appearanceStoreKey]! as SettingsStore,
      );
      await settings.save(
        (await settings.load()).copyWith(
          typeface: ReaderTypeface.sans,
          lineSpacing: ReaderLineSpacing.relaxed,
        ),
      );
    })
    ..define('another book\'s Text tab is opened', (ctx, args) async {
      // A second book's reader builds its own settings object on the same
      // store and reads what the first one saved.
      ctx.state[_appearanceOtherBookKey] = await ReaderAppearanceSettings(
        ctx.state[_appearanceStoreKey]! as SettingsStore,
      ).load();
    })
    ..define('that book also uses sans and relaxed spacing', (ctx, args) {
      final other = ctx.state[_appearanceOtherBookKey]! as ReaderAppearance;
      expect(other.typeface, ReaderTypeface.sans);
      expect(other.lineSpacing, ReaderLineSpacing.relaxed);
    })
    ..define('an XHTML file with a script element and an onclick handler', (
      ctx,
      args,
    ) {
      ctx.state[_epubBytesKey] = scriptedEpub();
    })
    ..define('the EPUB is converted', (ctx, args) => _convertEpub(ctx))
    ..define('neither the script nor the handler is in the model', (ctx, args) {
      final strings = [
        for (final c in _chapters(ctx)) ...modelStrings(c.blocks),
      ].join('\n');
      expect(strings, isNot(contains('steal')));
      expect(strings, isNot(contains('onclick')));
    })
    ..define('the visible text still renders', (ctx, args) {
      final text = _chapters(ctx).single.blocks.map((b) => b.plainText);
      expect(text, contains('Visible text stays.'));
    })
    ..define('a chapter that references {string}', (ctx, args) {
      ctx.state[_epubBytesKey] = epubWithChapters({
        'c1':
            '<html xmlns="http://www.w3.org/1999/xhtml"><body><p>Text.</p>'
            '<p><img src="${args[0]}" alt="tracker"/></p></body></html>',
      });
    })
    ..define('the model has no image block for it', (ctx, args) {
      final epub = ctx.state[_epubConvertedKey]! as ConvertedEpub;
      expect((epub.result as EpubContentConverted).images, isEmpty);
      // Nothing was extracted, read or written for it.
      expect(epub.extraction!.stored, isEmpty);
      expect(epub.imageFiles, isEmpty);
      expect(epub.imageReads, isEmpty);
      for (final c in _chapters(ctx)) {
        expect(c.blocks.whereType<TextImageBlock>(), isEmpty);
      }
    })
    ..define('an EPUB whose navigation document has 24 entries', (ctx, args) {
      ctx.state[_epubBytesKey] = epubWithNavEntries(24);
    })
    ..define('the contents list has those 24 entries in order', (ctx, args) {
      final package = ctx.state[_epubPackageKey]! as EpubPackage;
      expect(package.contentsSource, EpubContentsSource.navigationDocument);
      expect(package.contents.map((c) => c.title).toList(), [
        for (var i = 1; i <= 24; i++) 'Chapter $i',
      ]);
    })
    ..define('an EPUB with a link to a missing anchor', (ctx, args) {
      ctx.state[_epubBytesKey] = epubWithChapters({
        'c1':
            '<html xmlns="http://www.w3.org/1999/xhtml"><body><p>See '
            '<a href="#missing">there</a>.</p></body></html>',
      });
    })
    ..define('the link is resolved', (ctx, args) async {
      await _convertEpub(ctx);
    })
    ..define('it resolves to no target', (ctx, args) {
      final epub = ctx.state[_epubConvertedKey]! as ConvertedEpub;
      final chapters = _chapters(ctx);
      final converted = epub.result as EpubContentConverted;
      expect(converted.brokenLinkCount, 1);
      // No error: the book converted whole.
      expect(converted.failures, isEmpty);
      expect(TextAnchorIndex.build(chapters).resolve('c1', 'missing'), isNull);
      // Nothing dangling is left in the model: the text stays, not the link.
      expect(chapters.single.blocks.single.plainText, 'See there.');
      expect(modelSpans(chapters.single.blocks).whereType<LinkSpan>(), isEmpty);
    })
    ..define('the sample Gutenberg-style EPUB', (ctx, args) {
      ctx.state[_epubBytesKey] = sampleEpub3();
    })
    ..define('the chapters are in spine order', (ctx, args) {
      final package = ctx.state[_epubPackageKey]! as EpubPackage;
      final chapters = _chapters(ctx);
      expect(chapters.map((c) => c.id).toList(), [
        for (final d in package.spine)
          if (d.linear) d.chapterId,
      ]);
      expect(chapters.map((c) => c.title).toList(), [
        'The Harbour',
        'The Lamp',
        'The Letter',
      ]);
    })
    ..define('they contain headings, paragraphs and italic spans', (ctx, args) {
      final chapters = _chapters(ctx);
      for (final c in chapters) {
        expect(c.blocks.first, isA<HeadingBlock>(), reason: c.id);
        expect(c.blocks.whereType<ParagraphBlock>(), isNotEmpty, reason: c.id);
      }
      final italics = [
        for (final c in chapters)
          ...modelSpans(c.blocks)
              .whereType<StyledSpan>()
              .where((s) => s.style == TextSpanStyle.emphasis),
      ];
      expect(italics.map((s) => s.plainText), contains('dusk'));
    })
    ..define(
      'an EPUB whose style sheet uses CSS floats and absolute positioning',
      (ctx, args) {
        ctx.state[_epubBytesKey] = epubWithChapters(
          {
            'c1':
                '<html xmlns="http://www.w3.org/1999/xhtml"><head>'
                '<link rel="stylesheet" type="text/css" href="style.css"/>'
                '</head><body><p class="side">First paragraph.</p>'
                '<p class="pinned">Second paragraph.</p>'
                '<p>Third paragraph.</p></body></html>',
          },
          stylesheets: {
            'style.css':
                '.side { float: left; width: 40%; } '
                '.pinned { position: absolute; top: 0; left: 0; }',
          },
        );
      },
    )
    ..define('its text is a single column of ordinary blocks', (ctx, args) {
      final blocks = _chapters(ctx).single.blocks;
      expect(blocks.every((b) => b is ParagraphBlock), isTrue);
      expect(blocks.map((b) => b.plainText).toList(), [
        'First paragraph.',
        'Second paragraph.',
        'Third paragraph.',
      ]);
    })
    ..define(
      'an EPUB whose chapter has an inline illustration with alternative text {string}',
      (ctx, args) {
        ctx.state[_epubBytesKey] = epubWithChapters(
          {
            'c1':
                '<html xmlns="http://www.w3.org/1999/xhtml"><body><p>Text.</p>'
                '<p><img src="lighthouse.png" alt="${args[0]}"/></p></body></html>',
          },
          images: {'lighthouse.png': tinyPng},
        );
      },
    )
    ..define(
      'the chapter has an image block with the alternative text {string}',
      (ctx, args) {
        final images = _chapters(ctx).single.blocks.whereType<TextImageBlock>();
        expect(images.map((b) => b.altText), [args[0]]);
      },
    )
    ..define('the image is scaled to fit the column width', (ctx, args) {
      // The model side: the stored image is at most the maximum edge, with
      // its intrinsic size recorded; the reader fits it to the column.
      final epub = ctx.state[_epubConvertedKey]! as ConvertedEpub;
      final image = _chapters(ctx).single.blocks
          .whereType<TextImageBlock>()
          .single;
      expect(epub.imageFiles.keys, [image.path.substring('img/'.length)]);
      expect(image.width, isNotNull);
      expect(image.height, isNotNull);
      expect(image.width!, lessThanOrEqualTo(CompanionTextLimits.maxImageEdge));
      expect(
        image.height!,
        lessThanOrEqualTo(CompanionTextLimits.maxImageEdge),
      );
    })
    ..define('an EPUB that declares a fixed layout', (ctx, args) {
      ctx.state[_epubBytesKey] = fixedLayoutEpub();
    })
    ..define('its content documents become reflowable chapters', (ctx, args) {
      final package = ctx.state[_epubPackageKey]! as EpubPackage;
      expect(package.fixedLayout, isTrue);
      final chapters = _chapters(ctx);
      expect(chapters, hasLength(2));
      for (final c in chapters) {
        expect(c.blocks.whereType<ParagraphBlock>(), isNotEmpty, reason: c.id);
      }
    })
    ..define('its images are placed in reading order', (ctx, args) {
      final first = _chapters(ctx).first.blocks;
      expect(first.first, isA<ParagraphBlock>());
      expect(first.last, isA<TextImageBlock>());
      expect((first.last as TextImageBlock).altText, 'Page art');
    })
    ..define('a 5 MB EPUB with 120 chapters already linked', (ctx, args) async {
      final perf = _Perf()
        ..world = CompanionLinkWorld.create(
          realConverter: productionTextConverter(),
        );
      addTearDown(perf.world.dispose);
      final bytes = _bigEpub();
      expect(bytes.length, greaterThanOrEqualTo(5 * 1000 * 1000));
      final bookId = await perf.world.addBook('Large');
      final linked = await perf.world.service
          .link(await perf.world.pick('large.epub', bytes), bookId: bookId)
          .outcome;
      expect(linked, isA<CompanionLinked>(), reason: '$linked');
      perf.textId = (linked as CompanionLinked).link.id;
      perf.opener = perf.world.newOpener();
      ctx.state[_perfKey] = perf;
    })
    ..define('the Text tab opens', (ctx, args) async {
      // The follow scenarios (TXT-310) open the Text tab on the follow rig.
      final follow = FollowRig.maybeOf(ctx);
      if (follow != null) {
        follow.markNow();
        follow.controller.textOpened();
        return;
      }
      final perf = ctx.state[_perfKey] as _Perf?;
      if (perf != null) {
        // From the call of open to the first chapter's blocks in memory:
        // everything of the first screen except drawing it.
        final watch = Stopwatch()..start();
        final outcome = await perf.opener.open(perf.textId);
        expect(outcome, isA<CompanionTextOpened>(), reason: '$outcome');
        final text = (outcome as CompanionTextOpened).text;
        expect(text.rebuilt, isFalse, reason: 'the cache is complete');
        final first = await text.loadChapter(0);
        perf.firstScreen = watch.elapsed;
        expect(first!.blocks.whereType<ParagraphBlock>(), isNotEmpty);
        expect(text.manifest.chapters, hasLength(120));
        perf.text = text;
        return;
      }
      final r = ctx.state[_rebuildKey] as _Rebuild?;
      if (r == null) _missingSetup('the Text tab opens');
      r.opened = await r.opener.open(
        r.textId,
        onRebuildProgress: (p) {
          final f = p.fraction;
          if (f != null) r.progress.add(f);
        },
      );
    })
    ..define('the first screen is shown within 1 second', (ctx, args) {
      final perf = _perf(ctx);
      expect(
        perf.firstScreen,
        lessThan(budget(const Duration(seconds: 1))),
        reason: 'open and read of the first chapter of a 5 MB book',
      );
    })
    ..define('a chapter of 100,000 words in the Text tab', (ctx, args) async {
      final random = Random(5);
      final chapter = TextChapter(
        id: 'c0',
        title: 'The long chapter',
        blocks: [
          for (var p = 0; p < 2000; p++)
            paragraph(
              [for (var w = 0; w < 50; w++) 'w${random.nextInt(9000)}']
                  .join(' '),
            ),
        ],
      );
      final perf = _Perf()
        ..world = CompanionLinkWorld.create(
          realConverter: CachingTextConverter(
            TextDocument(
              converterVersion: currentConverterVersion(TextFormat.epub),
              title: 'The long chapter',
              chapters: [chapter],
            ),
            version: currentConverterVersion(TextFormat.epub),
          ),
        );
      addTearDown(perf.world.dispose);
      final bookId = await perf.world.addBook('Long');
      final linked = await perf.world.service
          .link(
            await perf.world.pick(
              'b.epub',
              perf.world.fixture('sample-book.epub'),
            ),
            bookId: bookId,
          )
          .outcome;
      expect(linked, isA<CompanionLinked>(), reason: '$linked');
      perf.textId = (linked as CompanionLinked).link.id;
      perf.opener = perf.world.newOpener();
      ctx.state[_perfKey] = perf;
    })
    ..define('the user scrolls through the chapter', (ctx, args) async {
      // The host half of a scroll: the chapter is read from the cache once and
      // every block is reachable. The frames are the next step.
      final perf = _perf(ctx);
      final opened = await perf.opener.open(perf.textId) as CompanionTextOpened;
      final chapter = (await opened.text.loadChapter(0))!;
      for (final block in chapter.blocks.whereType<ParagraphBlock>()) {
        perf.paragraphs++;
        perf.words += block.plainText.split(' ').length;
      }
      expect(perf.paragraphs, 2000);
      expect(perf.words, 100000);
    })
    ..define('no frame exceeds the frame budget in the performance test', (
      ctx,
      args,
    ) async {
      // The frames are timed by the performance test of the app (a widget
      // test: it needs the Flutter engine, which a domain step does not
      // have), so this step runs that test and reads its verdict.
      final root = findRepoRoot().path;
      final fvm = File('$root/.fvmrc').existsSync();
      final run = await Process.run(fvm ? 'fvm' : 'flutter', [
        if (fvm) 'flutter',
        'test',
        '--no-pub',
        'test/features/player/text/text_reader_perf_test.dart',
      ], workingDirectory: '$root/app');
      final out = '${run.stdout}${run.stderr}';
      final lines = out.split('\n').where((l) => l.contains('PERF')).join('\n');
      stdout.writeln(lines);
      expect(run.exitCode, 0, reason: '$lines\n$out');
      expect(lines, contains('PERF scroll'));
    })
    ..define('a large book is being linked', (ctx, args) async {
      final run = _LargeLink();
      ctx.state[_sizedRunKey] = run;
      run.world = CompanionLinkWorld.create();
      addTearDown(run.world.dispose);
      // 150 chapters of text: enough to take a while and to report many
      // distinct fractions.
      ctx.state['textReader.largeBytes'] = epubWithChapters({
        for (var c = 1; c <= 150; c++)
          'c$c':
              '<?xml version="1.0" encoding="utf-8"?>'
              '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>t'
              '</title></head><body><h2>Chapter $c</h2>'
              '${_novelParagraphs(c)}${_novelParagraphs(c)}'
              '${_novelParagraphs(c)}</body></html>',
      });
    })
    ..define('the conversion runs', (ctx, args) async {
      final run = ctx.state[_sizedRunKey] as _LargeLink?;
      if (run == null) _missingSetup('the conversion runs');
      // The production composition: the converters run in a worker isolate.
      final root = run.world.storage;
      final pipeline = TextIngestPipeline(
        fileSystem: const IoImportFileSystem(),
        storageRoot: FixedStorageRoot(root),
        worker: const IsolateTextIngestWorker.production(),
      );
      final source = await run.world.pick(
        'large.epub',
        ctx.state['textReader.largeBytes']! as List<int>,
      );
      // A ticking timer stands for playback and the UI: it must keep
      // running while the book converts.
      final watch = Stopwatch()..start();
      var last = 0;
      final ticker = Timer.periodic(const Duration(milliseconds: 20), (_) {
        run.gaps.add(watch.elapsedMilliseconds - last);
        last = watch.elapsedMilliseconds;
      });
      final task = pipeline.start(source);
      task.events.listen((e) {
        if (e is TextIngestProgressed &&
            e.progress.stage == TextIngestStage.converting &&
            e.progress.fraction != null) {
          run.fractions.add(e.progress.fraction!);
        }
      });
      final outcome = await task.outcome;
      ticker.cancel();
      expect(outcome, isA<TextIngestSucceeded>(), reason: '$outcome');
    })
    ..define('the card shows conversion progress', (ctx, args) {
      final run = ctx.state[_sizedRunKey] as _LargeLink?;
      if (run == null) _missingSetup('the card shows conversion progress');
      expect(run.fractions.toSet().length, greaterThan(5));
      for (var i = 1; i < run.fractions.length; i++) {
        expect(run.fractions[i], greaterThanOrEqualTo(run.fractions[i - 1]));
      }
      expect(run.fractions.last, 1);
      expect(run.fractions.where((f) => f >= 1), hasLength(1));
    })
    ..define('playback is not interrupted', (ctx, args) {
      final run = ctx.state[_sizedRunKey] as _LargeLink?;
      if (run == null) _missingSetup('playback is not interrupted');
      // The calling isolate kept running during the conversion: its timer
      // fired and never stalled for a second. The number of ticks is not
      // asserted: it only measures how long the conversion took, and a
      // quick conversion (about 200 ms) gave exactly 10 and failed.
      expect(run.gaps, isNotEmpty);
      expect(
        run.gaps.reduce((a, b) => a > b ? a : b),
        lessThan(budgetOf(1000)),
      );
    })
    ..define(
      'a linked book whose converted cache is missing or fails its integrity check',
      (ctx, args) async {
        final world = CompanionLinkWorld.create(
          realConverter: productionTextConverter(),
        );
        addTearDown(world.dispose);
        final bookId = await world.addBook('Harbour Lights');
        final linked = await world.service
            .link(
              await world.pick('book.epub', _sampleEpubNovel()),
              bookId: bookId,
            )
            .outcome;
        expect(linked, isA<CompanionLinked>(), reason: '$linked');
        final textId = (linked as CompanionLinked).link.id;
        final cache = '${world.textsDirectory}/$textId/chapters';
        // Missing and corrupt at once: the manifest is gone and a chapter
        // file is damaged.
        File('$cache/manifest.json').deleteSync();
        File('$cache/0.json').writeAsStringSync('{broken');
        ctx.state[_rebuildKey] = _Rebuild(
          world,
          textId,
          bookId,
          world.newOpener(),
        );
      },
    )
    ..define('the cache is rebuilt from the stored file', (ctx, args) async {
      final r = ctx.state[_rebuildKey] as _Rebuild?;
      if (r == null) _missingSetup('the cache is rebuilt from the stored file');
      final opened = r.opened;
      expect(opened, isA<CompanionTextOpened>(), reason: '$opened');
      final text = (opened! as CompanionTextOpened).text;
      expect(text.rebuilt, isTrue);
      expect([for (final c in text.manifest.chapters) c.title], _novelTitles);
      expect(await text.loadChapter(0), isNotNull);
      expect(r.world.stagingEmpty, isTrue);
    })
    ..define('a progress indicator is shown', (ctx, args) {
      final r = ctx.state[_rebuildKey] as _Rebuild?;
      if (r == null) _missingSetup('a progress indicator is shown');
      expect(r.progress, isNotEmpty);
      for (var i = 1; i < r.progress.length; i++) {
        expect(r.progress[i], greaterThanOrEqualTo(r.progress[i - 1]));
      }
      expect(r.progress.last, 1);
    })
    ..define('the sample non-DRM MOBI of a novel', (ctx, args) {
      ctx.state[_mobiBytesKey] = _sampleMobiNovel();
    })
    ..define('the MOBI is linked', (ctx, args) => _linkMobi(ctx))
    ..define(
      'the text has the same chapters and images in the same model as an EPUB',
      (ctx, args) async {
        final s = _mobiLink(ctx);
        expect(s.outcome, isA<CompanionLinked>(), reason: '${s.outcome}');
        final world = s.world;
        final opener = world.newOpener();
        final mobi = (await opener.open(
          (s.outcome! as CompanionLinked).link.id,
        ) as CompanionTextOpened).text;
        final epubBook = await world.addBook('Same Novel As EPUB');
        final epubLinked = await world.service
            .link(
              await world.pick('same.epub', _sampleEpubNovel()),
              bookId: epubBook,
            )
            .outcome;
        final epub = (await opener.open(
          (epubLinked as CompanionLinked).link.id,
        ) as CompanionTextOpened).text;
        expect(
          [for (final c in mobi.manifest.chapters) c.title],
          [for (final c in epub.manifest.chapters) c.title],
        );
        final mobiChapters = await _chaptersOf(mobi);
        final epubChapters = await _chaptersOf(epub);
        expect(_shape(mobiChapters), _shape(epubChapters));
        for (final text in [mobi, epub]) {
          final image = (await text.loadChapter(0))!.blocks
              .whereType<TextImageBlock>()
              .single;
          expect(File(text.imageFile(image.path)!).existsSync(), isTrue);
          expect(image.width, 24);
        }
      },
    )
    ..define('a MOBI with no table of contents but headings and page breaks', (
      ctx,
      args,
    ) {
      ctx.state[_mobiBytesKey] = _mobiNovel(structured: true);
    })
    ..define('the MOBI is converted', (ctx, args) async {
      final bytes = ctx.state[_mobiBytesKey] as Uint8List?;
      expect(bytes, isNotNull, reason: 'no MOBI was given');
      ctx.state[_mobiConvertedKey] = await _convertMobi(bytes!);
    })
    ..define('the chapters are detected from the headings and page breaks', (
      ctx,
      args,
    ) {
      final d = ctx.state[_mobiConvertedKey]! as MobiContentConverted;
      expect(d.tocSource, MobiTocSource.pageBreaksAndHeadings);
      expect(
        [for (final c in d.chapters) c.title],
        ['CHAPTER I.', 'CHAPTER II.', 'CHAPTER III.'],
      );
      for (final c in d.chapters) {
        expect(c.blocks.first, isA<HeadingBlock>());
        expect(c.blocks, hasLength(4));
      }
    })
    ..define('a MOBI with neither falls back to the TXT heuristics', (
      ctx,
      args,
    ) async {
      final d = await _convertMobi(_mobiNovel(structured: false));
      expect(d.tocSource, MobiTocSource.headingHeuristics);
      expect(
        [for (final c in d.chapters) c.title],
        ['CHAPTER I.', 'CHAPTER II.', 'CHAPTER III.'],
      );
    })
    ..define('a MOBI that uses an unsupported compression scheme', (ctx, args) {
      ctx.state[_mobiBytesKey] = sampleMobi(
        compression: unsupportedMobiCompression,
      );
    })
    ..define('linking fails with {string}', (ctx, args) {
      final outcome = _mobiLink(ctx).outcome;
      expect(outcome, isA<CompanionLinkNotStored>(), reason: '$outcome');
      final ingest = (outcome! as CompanionLinkNotStored).ingest;
      expect(ingest, isA<TextIngestRefused>(), reason: '$ingest');
      expect((ingest as TextIngestRefused).message, args[0]! as String);
    })
    ..define('nothing is linked', (ctx, args) async {
      final s = _mobiLink(ctx);
      expect(await s.world.allTextRows(), isEmpty);
      expect(await s.world.service.linkOf(s.bookId!), isNull);
      expect(await s.world.service.unlinkedTexts(), isEmpty);
      expect(s.world.stagingEmpty, isTrue, reason: 'staging is not empty');
      expect(s.world.filesBelow(s.world.textsDirectory), isEmpty);
    })
    ..define(
      'the user read to paragraph 40 of chapter 6 and force-quit the app',
      (ctx, args) async {
        final w = _positions(ctx);
        final book = await w.book('Dracula');
        final saver = ReadingPositionSaver(
          store: w.store,
          clock: w.clock,
          bookId: book.id,
          textId: book.textId,
        );
        saver.update(_chapter6Paragraph40);
        // The app is killed after the scroll came to rest: no dispose.
        await saver.flush(ReadingSaveTrigger.scrollEnd);
      },
    )
    ..define('the Text tab is reopened', (ctx, args) async {
      final w = _positions(ctx);
      final book = w.books.values.single;
      // A new process: a new store over the same database.
      w.restored[book.id] = await ReadingPositionStore(database: w.world.db)
          .restore(book.id, book.textId, manifest: _positionManifest);
    })
    ..define('the reader shows paragraph 40 of chapter 6 at the top', (
      ctx,
      args,
    ) {
      final w = _positions(ctx);
      expect(w.restored[w.books.values.single.id], _chapter6Paragraph40);
    })
    ..define('two books that each have a saved reading position', (
      ctx,
      args,
    ) async {
      final w = _positions(ctx);
      final one = await w.book('Dracula');
      final two = await w.book('Carmilla');
      await w.store.write(one.id, one.textId, _chapter6Paragraph40);
      await w.store.write(
        two.id,
        two.textId,
        const TextLocation(chapterIndex: 1, blockIndex: 3, charOffset: 7),
      );
    })
    ..define('each book\'s reading position is restored', (ctx, args) async {
      final w = _positions(ctx);
      for (final book in w.books.values) {
        w.restored[book.id] = await w.store.restore(
          book.id,
          book.textId,
          manifest: _positionManifest,
        );
      }
    })
    ..define('each restores its own', (ctx, args) {
      final w = _positions(ctx);
      expect(w.restored[w.books['Dracula']!.id], _chapter6Paragraph40);
      expect(
        w.restored[w.books['Carmilla']!.id],
        const TextLocation(chapterIndex: 1, blockIndex: 3, charOffset: 7),
      );
    })
    ..define('a book whose link is replaced by another text', (
      ctx,
      args,
    ) async {
      final r = _Replace();
      addTearDown(r.world.dispose);
      ctx.state[_replaceKey] = r;
      final version = currentConverterVersion(TextFormat.epub);
      r.world.switchable.real = CachingTextConverter(
        sampleWordDocument(version: version),
        version: version,
      );
      r.bookId = await r.world.addBook('Dracula');
      final first = await r.world.service
          .link(
            await r.world.pick('a.epub', r.world.fixture('sample-book.epub')),
            bookId: r.bookId,
          )
          .outcome;
      expect(first, isA<CompanionLinked>(), reason: '$first');
      final oldId = (first as CompanionLinked).link.id;
      // The reader had got to the third block of the second chapter.
      const saved = TextLocation(chapterIndex: 1, blockIndex: 2);
      expect(await r.store.write(r.bookId, oldId, saved), isTrue);
      expect(await r.store.read(r.bookId, oldId), saved);
    })
    ..define('the new link is saved', (ctx, args) async {
      final r = ctx.state[_replaceKey]! as _Replace;
      final version = currentConverterVersion(TextFormat.epub);
      r.world.switchable.real = CachingTextConverter(
        _replacementDocument(),
        version: version,
      );
      final outcome = await r.world.service
          .link(
            await r.world.pick('b.epub', _sampleEpubNovel()),
            bookId: r.bookId,
            replace: true,
          )
          .outcome;
      expect(outcome, isA<CompanionLinked>(), reason: '$outcome');
      r.textId = (outcome as CompanionLinked).link.id;
      final opened =
          await r.world.newOpener().open(r.textId) as CompanionTextOpened;
      r.text = opened.text;
      r.manifest = opened.text.manifest;
      r.index = await opened.text.wordIndex();
    })
    ..define(
      'the reading position is the estimated paragraph of the matching chapter of the audio position',
      (ctx, args) async {
        final r = ctx.state[_replaceKey]! as _Replace;
        // The old text's place is not carried over: the saved row is gone and
        // a restore gives the start.
        expect(await r.store.read(r.bookId, r.textId), isNull);
        expect(
          await r.store.restore(r.bookId, r.textId, manifest: r.manifest),
          TextLocation.start,
        );
        // The estimate: the audio chapter "Chapter 2" matches the second text
        // chapter (four equal paragraphs); 62 percent through it is word 50 of
        // 80, which is in the third paragraph.
        final estimate = buildChapterEstimate(
          index: r.index,
          origin: AudioChapterOrigin.metadata,
          durationMs: 600000,
          textChapter: 1,
        );
        expect(estimate.hasEstimate, isTrue);
        final at = estimate.at(372000);
        expect(at, isNotNull);
        expect(at!.chapter, 1);
        expect(at.block, 2);
      },
    )
    ..define('it is the beginning when there is no estimate', (
      ctx,
      args,
    ) async {
      final r = ctx.state[_replaceKey]! as _Replace;
      // A text that has no matching chapter (or no word index) gives no
      // estimate, and the position is the beginning.
      final unmatched = buildChapterEstimate(
        index: r.index,
        origin: AudioChapterOrigin.metadata,
        durationMs: 600000,
        textChapter: null,
      );
      expect(unmatched.hasEstimate, isFalse);
      expect(unmatched.at(372000), isNull);
      final noIndex = buildChapterEstimate(
        index: null,
        origin: AudioChapterOrigin.metadata,
        durationMs: 600000,
        textChapter: 1,
      );
      expect(noIndex.hasEstimate, isFalse);
      expect(
        await r.store.restore(r.bookId, r.textId, manifest: r.manifest),
        TextLocation.start,
      );
    })
    ..define('a TXT containing {string} through {string}', (ctx, args) {
      ctx.state['txtText'] = chapterHeadingsTxt();
      ctx.state['txtTitles'] = [args[0]! as String, args[1]! as String];
    })
    ..define('the TXT is converted', (ctx, args) {
      ctx.state['txtDoc'] = convertTxt(
        ctx.state['txtText']! as String,
        title: ctx.state['txtTitle'] as String?,
      );
    })
    ..define('27 text chapters are detected with those titles', (ctx, args) {
      final doc = ctx.state['txtDoc']! as TextDocument;
      final titles = ctx.state['txtTitles']! as List<String>;
      expect(doc.chapters, hasLength(27));
      expect(doc.chapters.first.title, titles.first);
      expect(doc.chapters.last.title, titles.last);
    })
    ..define('a TXT with lines wrapped at 72 columns', (ctx, args) {
      ctx.state['txtText'] = hardWrappedTxt();
    })
    ..define('each paragraph is one block without line breaks at column 72', (
      ctx,
      args,
    ) {
      final doc = ctx.state['txtDoc']! as TextDocument;
      final blocks = doc.chapters.expand((c) => c.blocks).toList();
      expect(blocks, hasLength(2));
      for (final b in blocks) {
        expect(b, isA<ParagraphBlock>());
        expect(b.plainText, isNot(contains('\n')));
        expect(b.plainText.length, greaterThan(72));
      }
    })
    ..define('a TXT with no recognisable headings titled {string}', (
      ctx,
      args,
    ) {
      ctx.state['txtText'] = noHeadingsTxt();
      ctx.state['txtTitle'] = args[0]! as String;
    })
    ..define('the whole text is one chapter titled {string}', (ctx, args) {
      final doc = ctx.state['txtDoc']! as TextDocument;
      expect(doc.chapters, hasLength(1));
      expect(doc.chapters.single.title, args[0]! as String);
      expect(doc.chapters.single.blocks, hasLength(3));
    });
}

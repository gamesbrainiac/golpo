/// Step definitions for the `text-reader` domain features. Every step throws
/// until the task named by its scenario's `@wip` tag (TXT-203 to TXT-223)
/// implements it. The fixtures are in `../support/text_reader_fixtures.dart`.
library;

import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import '../support/companion_link_world.dart';
import '../support/epub_convert_support.dart';
import '../support/mobi_fixtures.dart' show buildMobi;
import '../support/model_walk.dart';
import '../support/text_reader_fixtures.dart';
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
  final link = _MobiLink(CompanionLinkWorld.create());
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

Never _pending(String step) => throw UnimplementedError(step);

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
    ..define(
      'a 5 MB EPUB with 120 chapters already linked',
      (ctx, args) => _pending('a 5 MB EPUB with 120 chapters already linked'),
    )
    ..define(
      'the Text tab opens',
      (ctx, args) => _pending('the Text tab opens'),
    )
    ..define(
      'the first screen is shown within 1 second',
      (ctx, args) => _pending('the first screen is shown within 1 second'),
    )
    ..define(
      'a chapter of 100,000 words in the Text tab',
      (ctx, args) => _pending('a chapter of 100,000 words in the Text tab'),
    )
    ..define(
      'the user scrolls through the chapter',
      (ctx, args) => _pending('the user scrolls through the chapter'),
    )
    ..define(
      'no frame exceeds the frame budget in the performance test',
      (ctx, args) =>
          _pending('no frame exceeds the frame budget in the performance test'),
    )
    ..define(
      'a large book is being linked',
      (ctx, args) => _pending('a large book is being linked'),
    )
    ..define(
      'the conversion runs',
      (ctx, args) => _pending('the conversion runs'),
    )
    ..define(
      'the card shows conversion progress',
      (ctx, args) => _pending('the card shows conversion progress'),
    )
    ..define(
      'playback is not interrupted',
      (ctx, args) => _pending('playback is not interrupted'),
    )
    ..define(
      'a linked book whose converted cache is missing or fails its integrity check',
      (ctx, args) => _pending(
        'a linked book whose converted cache is missing or fails its integrity check',
      ),
    )
    ..define(
      'the cache is rebuilt from the stored file',
      (ctx, args) => _pending('the cache is rebuilt from the stored file'),
    )
    ..define(
      'a progress indicator is shown',
      (ctx, args) => _pending('a progress indicator is shown'),
    )
    ..define(
      'the sample non-DRM MOBI of a novel',
      (ctx, args) => _pending('the sample non-DRM MOBI of a novel'),
    )
    ..define('the MOBI is linked', (ctx, args) => _linkMobi(ctx))
    ..define(
      'the text has the same chapters and images in the same model as an EPUB',
      (ctx, args) => _pending(
        'the text has the same chapters and images in the same model as an EPUB',
      ),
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
    ..define(
      'a book whose link is replaced by another text',
      (ctx, args) => _pending('a book whose link is replaced by another text'),
    )
    ..define(
      'the new link is saved',
      (ctx, args) => _pending('the new link is saved'),
    )
    ..define(
      'the reading position is the estimated paragraph of the matching chapter of the audio position',
      (ctx, args) => _pending(
        'the reading position is the estimated paragraph of the matching chapter of the audio position',
      ),
    )
    ..define(
      'it is the beginning when there is no estimate',
      (ctx, args) => _pending('it is the beginning when there is no estimate'),
    )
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

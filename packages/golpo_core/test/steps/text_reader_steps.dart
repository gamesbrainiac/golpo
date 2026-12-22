/// Step definitions for the `text-reader` domain features. Every step throws
/// until the task named by its scenario's `@wip` tag (TXT-203 to TXT-223)
/// implements it. The fixtures are in `../support/text_reader_fixtures.dart`.
library;

import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart'
    show IoImportFileSystem, createIoZipInflater;
import 'package:test/test.dart';

import '../support/text_reader_fixtures.dart';
import 'registry.dart';

const _epubBytesKey = 'textReader.epubBytes';
const _epubPackageKey = 'textReader.epubPackage';

/// Stages the scenario's EPUB through the archive guard on a temporary
/// directory and reads its package. Conversion of the content documents is
/// a later task (TXT-204); the package reader is what the steps of TXT-203
/// need.
Future<void> _readEpubPackage(ScenarioContext ctx) async {
  final bytes = ctx.state[_epubBytesKey] as List<int>?;
  expect(bytes, isNotNull, reason: 'no EPUB was given');
  final dir = Directory.systemTemp.createTempSync('golpo_text_reader_step');
  try {
    File('${dir.path}/book.epub').writeAsBytesSync(bytes!);
    const fs = IoImportFileSystem();
    final staged =
        await const EpubArchiveGuard(
          fileSystem: fs,
          inflater: createIoZipInflater,
        ).extract(
          archivePath: '${dir.path}/book.epub',
          stagingDirectory: '${dir.path}/staging',
        );
    expect(staged, isA<EpubArchiveStaged>(), reason: 'guard refused: $staged');
    final result = await readEpubPackage(
      fileSystem: fs,
      staged: staged as EpubArchiveStaged,
    );
    expect(result, isA<EpubPackageRead>(), reason: '$result');
    ctx.state[_epubPackageKey] = (result as EpubPackageRead).package;
  } finally {
    dir.deleteSync(recursive: true);
  }
}

Never _pending(String step) => throw UnimplementedError(step);

void registerTextReaderSteps(StepRegistry registry) {
  registry
    ..define(
      'the reader settings of a first book',
      (ctx, args) => _pending('the reader settings of a first book'),
    )
    ..define(
      'the user picks sans and relaxed spacing',
      (ctx, args) => _pending('the user picks sans and relaxed spacing'),
    )
    ..define(
      'another book\'s Text tab is opened',
      (ctx, args) => _pending('another book\'s Text tab is opened'),
    )
    ..define(
      'that book also uses sans and relaxed spacing',
      (ctx, args) => _pending('that book also uses sans and relaxed spacing'),
    )
    ..define(
      'an XHTML file with a script element and an onclick handler',
      (ctx, args) => _pending(
        'an XHTML file with a script element and an onclick handler',
      ),
    )
    ..define('the EPUB is converted', (ctx, args) => _readEpubPackage(ctx))
    ..define(
      'neither the script nor the handler is in the model',
      (ctx, args) =>
          _pending('neither the script nor the handler is in the model'),
    )
    ..define(
      'the visible text still renders',
      (ctx, args) => _pending('the visible text still renders'),
    )
    ..define(
      'a chapter that references {string}',
      (ctx, args) => _pending('a chapter that references {string}'),
    )
    ..define(
      'the model has no image block for it',
      (ctx, args) => _pending('the model has no image block for it'),
    )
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
    ..define(
      'an EPUB with a link to a missing anchor',
      (ctx, args) => _pending('an EPUB with a link to a missing anchor'),
    )
    ..define(
      'the link is resolved',
      (ctx, args) => _pending('the link is resolved'),
    )
    ..define(
      'it resolves to no target',
      (ctx, args) => _pending('it resolves to no target'),
    )
    ..define(
      'the sample Gutenberg-style EPUB',
      (ctx, args) => _pending('the sample Gutenberg-style EPUB'),
    )
    ..define(
      'the chapters are in spine order',
      (ctx, args) => _pending('the chapters are in spine order'),
    )
    ..define(
      'they contain headings, paragraphs and italic spans',
      (ctx, args) =>
          _pending('they contain headings, paragraphs and italic spans'),
    )
    ..define(
      'an EPUB whose style sheet uses CSS floats and absolute positioning',
      (ctx, args) => _pending(
        'an EPUB whose style sheet uses CSS floats and absolute positioning',
      ),
    )
    ..define(
      'its text is a single column of ordinary blocks',
      (ctx, args) => _pending('its text is a single column of ordinary blocks'),
    )
    ..define(
      'an EPUB whose chapter has an inline illustration with alternative text {string}',
      (ctx, args) => _pending(
        'an EPUB whose chapter has an inline illustration with alternative text {string}',
      ),
    )
    ..define(
      'the chapter has an image block with the alternative text {string}',
      (ctx, args) => _pending(
        'the chapter has an image block with the alternative text {string}',
      ),
    )
    ..define(
      'the image is scaled to fit the column width',
      (ctx, args) => _pending('the image is scaled to fit the column width'),
    )
    ..define(
      'an EPUB that declares a fixed layout',
      (ctx, args) => _pending('an EPUB that declares a fixed layout'),
    )
    ..define(
      'its content documents become reflowable chapters',
      (ctx, args) =>
          _pending('its content documents become reflowable chapters'),
    )
    ..define(
      'its images are placed in reading order',
      (ctx, args) => _pending('its images are placed in reading order'),
    )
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
    ..define(
      'the MOBI is linked',
      (ctx, args) => _pending('the MOBI is linked'),
    )
    ..define(
      'the text has the same chapters and images in the same model as an EPUB',
      (ctx, args) => _pending(
        'the text has the same chapters and images in the same model as an EPUB',
      ),
    )
    ..define(
      'a MOBI with no table of contents but headings and page breaks',
      (ctx, args) => _pending(
        'a MOBI with no table of contents but headings and page breaks',
      ),
    )
    ..define(
      'the MOBI is converted',
      (ctx, args) => _pending('the MOBI is converted'),
    )
    ..define(
      'the chapters are detected from the headings and page breaks',
      (ctx, args) => _pending(
        'the chapters are detected from the headings and page breaks',
      ),
    )
    ..define(
      'a MOBI with neither falls back to the TXT heuristics',
      (ctx, args) =>
          _pending('a MOBI with neither falls back to the TXT heuristics'),
    )
    ..define(
      'a MOBI that uses an unsupported compression scheme',
      (ctx, args) =>
          _pending('a MOBI that uses an unsupported compression scheme'),
    )
    ..define(
      'linking fails with {string}',
      (ctx, args) => _pending('linking fails with {string}'),
    )
    ..define('nothing is linked', (ctx, args) => _pending('nothing is linked'))
    ..define(
      'the user read to paragraph 40 of chapter 6 and force-quit the app',
      (ctx, args) => _pending(
        'the user read to paragraph 40 of chapter 6 and force-quit the app',
      ),
    )
    ..define(
      'the Text tab is reopened',
      (ctx, args) => _pending('the Text tab is reopened'),
    )
    ..define(
      'the reader shows paragraph 40 of chapter 6 at the top',
      (ctx, args) =>
          _pending('the reader shows paragraph 40 of chapter 6 at the top'),
    )
    ..define(
      'two books that each have a saved reading position',
      (ctx, args) =>
          _pending('two books that each have a saved reading position'),
    )
    ..define(
      'each book\'s reading position is restored',
      (ctx, args) => _pending('each book\'s reading position is restored'),
    )
    ..define(
      'each restores its own',
      (ctx, args) => _pending('each restores its own'),
    )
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

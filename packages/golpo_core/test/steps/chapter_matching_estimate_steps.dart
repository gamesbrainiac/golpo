/// Step definitions for the estimated-position scenarios of the
/// `chapter-matching` domain features (task 3.15). Every step throws until the
/// task named by its scenario's `@wip` tag (TXT-316 to TXT-320) implements it;
/// TXT-326 turns the rest green. The fixture book those scenarios use is
/// described by `../fixtures/chapter_matching/estimate-book/manifest.json` and
/// loads through `../support/estimate_book_fixture.dart`.
library;

import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/companion_link_world.dart';
import '../support/word_index_support.dart';
import 'registry.dart';

/// The word-index scenarios' world (TXT-316): the real service over a
/// temporary storage root, with a converter that writes a real cache.
final class _IndexWorld {
  _IndexWorld(this.converter, this.world);

  final CachingTextConverter converter;
  final CompanionLinkWorld world;
  late CompanionLinked linked;
  Map<String, int?>? before;

  String get chapters => '${world.textsDirectory}/${linked.link.id}/chapters';
}

const _worldKey = 'estimate.indexWorld';

_IndexWorld _indexWorld(ScenarioContext ctx) {
  final existing = ctx.state[_worldKey] as _IndexWorld?;
  if (existing != null) return existing;
  final converter = CachingTextConverter(
    sampleWordDocument(),
    version: currentConverterVersion(TextFormat.epub),
  );
  final world = CompanionLinkWorld.create(realConverter: converter);
  addTearDown(world.dispose);
  return ctx.state[_worldKey] = _IndexWorld(converter, world);
}

Future<void> _link(_IndexWorld w) async {
  final book = await w.world.addBook('The Sample');
  final source = await w.world.pick(
    'book.epub',
    w.world.fixture('sample-book.epub'),
  );
  final outcome = await w.world.service.link(source, bookId: book).outcome;
  expect(outcome, isA<CompanionLinked>(), reason: '$outcome');
  w.linked = outcome as CompanionLinked;
}

Future<OpenedCompanionText> _open(_IndexWorld w) async {
  final opened = await w.world.newOpener().open(w.linked.link.id);
  expect(opened, isA<CompanionTextOpened>());
  return (opened as CompanionTextOpened).text;
}

/// One step per sentence of the estimate scenarios, in feature order. A
/// sentence that already exists elsewhere is not listed again.
const _pendingSteps = [
  // Estimated position inside a chapter
  'a matched chapter of 4,000 counted words',
  'the audio is exactly halfway through the chapter',
  'the estimate is the paragraph containing word 2,000',
  'the audio is at 50 percent of the chapter at 1.0x',
  'the speed is changed to 2.0x at the same position',
  'the estimated paragraph does not change',
  'a text chapter begins with 300 words of recognised front matter followed by 3,700 words of story',
  'the audio is at 50 percent of its chapter',
  'the estimate is the paragraph containing story word 1,850',
  // Cheap recomputation from a link-time index
  'a 100,000-word chapter plays with the Text tab open in the performance test',
  'each recomputation stays within 1 millisecond and audio output shows no underruns or position drift',
  // Auto-scroll while following
  'the reader is following and the estimated paragraph is inside the comfortable zone',
  'the audio advances a few seconds',
  'the reader does not scroll',
  'the estimated paragraph moves below the comfortable zone',
  'the reader scrolls once with a short ease so that paragraph sits near the upper third of the text area',
  'the user seeks back 5 seconds and the estimated paragraph is still in view',
  'the system asks for reduced motion',
  'auto-scroll is needed',
  'the reader moves without animation and with the same dead band',
  // Manual scroll turns following off
  'the user scrolled by hand inside chapter 4',
  'the audio enters chapter 5',
  'the reader does not move and following stays off',
  // Correction points ("I'm hearing this")
  'the estimate puts the audio at paragraph 20 while the narrator is reading paragraph 35',
  'the user taps paragraph 35 and chooses "I\'m hearing this"',
  'the marker moves to paragraph 35 and later positions interpolate from there to the chapter end',
  'points exist at audio 10:00 to paragraph 30 and audio 20:00 to paragraph 60',
  'the user marks audio 15:00 as paragraph 70',
  'the 20:00 point is replaced and the points remain increasing in both audio and text',
  // Correction points are durable and clearable
  'a chapter has two correction points',
  'the app is force-quit and reopened',
  'the estimate still uses both points',
  'a backup is exported and restored with the text file reattached',
  'the correction points are restored',
  'the user changes audio chapter 5 to match a different text chapter',
  'the correction points of chapter 5 are removed',
  'chapters 3 and 5 each have correction points',
  'the user changes only the match of audio chapter 5',
  'the correction points of chapter 3 are unchanged',
  // Listen from about here
  'the user seeks to the estimated time of a paragraph',
  'the estimate then returns the same paragraph',
  // Estimate boundaries and fallbacks
  'a matched chapter of 20 seconds',
  'it plays',
  'the reader shows its start and does not scroll within it',
];

/// Registers the estimate steps; each one fails until its task implements it.
void registerChapterMatchingEstimateSteps(StepRegistry registry) {
  registry
    ..define('a text is linked', (ctx, args) async {
      await _link(_indexWorld(ctx));
    })
    ..define(
      'the word-offset index exists before the Text tab first opens and no '
      'parsing happens on open',
      (ctx, args) async {
        final w = _indexWorld(ctx);
        expect(File('${w.chapters}/words.json').existsSync(), isTrue);
        final runs = w.converter.runs;
        final opened = await _open(w);
        expect(opened.rebuilt, isFalse);
        final index = await opened.wordIndex();
        expect(
          index,
          buildWordIndex(
            sampleWordDocument(
              version: currentConverterVersion(TextFormat.epub),
            ),
          ),
        );
        expect(w.converter.runs, runs, reason: 'nothing was converted');
      },
    )
    ..define('the converted cache is rebuilt from the stored file', (
      ctx,
      args,
    ) async {
      final w = _indexWorld(ctx);
      await _link(w);
      w.before = blockOfEveryWord((await (await _open(w)).wordIndex())!);
      Directory(w.chapters).deleteSync(recursive: true);
      final reopened = await _open(w);
      expect(reopened.rebuilt, isTrue);
    })
    ..define(
      'the index is rebuilt with it and the estimate gives the same results '
      'as before',
      (ctx, args) async {
        final w = _indexWorld(ctx);
        expect(File('${w.chapters}/words.json').existsSync(), isTrue);
        final after = blockOfEveryWord((await (await _open(w)).wordIndex())!);
        expect(w.before, isNotEmpty);
        expect(after, w.before);
      },
    );
  for (final step in _pendingSteps) {
    registry.define(step, (ctx, args) => throw UnimplementedError(step));
  }
}

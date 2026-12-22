/// Step definitions for the `chapter-matching` domain features. Every step
/// throws until the task named by its scenario's `@wip` tag (TXT-302 to
/// TXT-319) implements it. The golden chapter lists the scenarios compare
/// against are in `../fixtures/chapter_matching/` and load through
/// `../support/chapter_matching_fixtures.dart`.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart' show expect, hasLength, isNotNull, isTrue;

import 'registry.dart';

final class _FactsLibrary implements AudioChapterLibrary {
  _FactsLibrary(this._facts);
  final AudioBookFacts _facts;

  @override
  Future<AudioBookFacts?> read(String bookId) async => _facts;
}

Never _pending(String step) => throw UnimplementedError(step);

/// Registers the `chapter-matching` steps.
void registerChapterMatchingSteps(StepRegistry registry) {
  registry
    ..define(
      'an audiobook of {int} MP3 files without chapter metadata and a {int}-chapter text',
      (ctx, args) {
        final files = args[0]! as int;
        ctx.state['audioChapterBook'] = AudioBookFacts(
          title: 'Twelve files',
          files: [
            for (var i = 0; i < files; i++)
              AudioFileFacts(
                index: i,
                name: 'file${(i + 1).toString().padLeft(2, '0')}.mp3',
                duration: Duration(minutes: 10, seconds: i + 1),
              ),
          ],
        );
        ctx.state['audioChapterTextCount'] = args[1]! as int;
      },
    )
    ..define('the text is linked', (ctx, args) async {
      final facts = ctx.state['audioChapterBook'] as AudioBookFacts?;
      if (facts == null) _pending('the text is linked');
      ctx.state['audioChapterList'] = await AudioChapterSource(
        _FactsLibrary(facts),
      ).chaptersOf('book');
    })
    ..define('files are treated as chapters and matched in order', (ctx, args) {
      final list = ctx.state['audioChapterList'] as AudioChapterList?;
      if (list == null) {
        return _pending('files are treated as chapters and matched in order');
      }
      final texts = ctx.state['audioChapterTextCount']! as int;
      expect(list.origin, AudioChapterOrigin.files);
      // Synthetic titles are what makes the later stages match by order.
      expect(list.titlesSynthetic, isTrue);
      expect(list.chapters, hasLength(texts));
      expect(
        [for (final c in list.chapters) c.index],
        [for (var i = 0; i < texts; i++) i],
      );
    })
    ..define(
      'a one-file audiobook without chapters and a linked text',
      (ctx, args) =>
          _pending('a one-file audiobook without chapters and a linked text'),
    )
    ..define(
      'the user turns on {string}',
      (ctx, args) => _pending('the user turns on {string}'),
    )
    ..define(
      'the reader follows by whole-book word proportion with the marker, and the choice is still on after restart',
      (ctx, args) => _pending(
        'the reader follows by whole-book word proportion with the marker, and the choice is still on after restart',
      ),
    )
    ..define(
      'the whole-book estimate is on',
      (ctx, args) => _pending('the whole-book estimate is on'),
    )
    ..define(
      'the user turns it off',
      (ctx, args) => _pending('the user turns it off'),
    )
    ..define(
      'the marker and auto-scroll stop and stored correction points are kept for later',
      (ctx, args) => _pending(
        'the marker and auto-scroll stop and stored correction points are kept for later',
      ),
    )
    ..define(
      'a one-file audiobook without chapters with the whole-book estimate on and far off',
      (ctx, args) => _pending(
        'a one-file audiobook without chapters with the whole-book estimate on and far off',
      ),
    )
    ..define(
      'the user taps a paragraph and chooses {string}',
      (ctx, args) => _pending('the user taps a paragraph and chooses {string}'),
    )
    ..define(
      'the estimate interpolates through that correction point',
      (ctx, args) =>
          _pending('the estimate interpolates through that correction point'),
    )
    ..define(
      'audio chapters {string} to {string} and text chapters {string} to {string}',
      (ctx, args) => _pending(
        'audio chapters {string} to {string} and text chapters {string} to {string}',
      ),
    )
    ..define(
      'each audio chapter is matched to the text chapter with the same number',
      (ctx, args) => _pending(
        'each audio chapter is matched to the text chapter with the same number',
      ),
    )
    ..define(
      'audio chapters titled {string} to {string} and {int} text chapters with unrelated titles',
      (ctx, args) => _pending(
        'audio chapters titled {string} to {string} and {int} text chapters with unrelated titles',
      ),
    )
    ..define(
      'chapters are matched in order and the summary notes that matching used order only',
      (ctx, args) => _pending(
        'chapters are matched in order and the summary notes that matching used order only',
      ),
    )
    ..define('audio chapter {string} and text chapter {string}', (ctx, args) {
      ctx.state['titlePair'] = (args[0]! as String, args[1]! as String);
    })
    ..define('matching runs', (ctx, args) {
      final pair = ctx.state['titlePair'] as (String, String)?;
      if (pair == null) return _pending('matching runs');
      ctx.state['normalisedPair'] = normaliseChapterTitles([pair.$1, pair.$2]);
    })
    ..define('they are matched', (ctx, args) {
      final pair = ctx.state['normalisedPair'] as List<NormalisedTitle>?;
      if (pair == null) return _pending('they are matched');
      final [audio, text] = pair;
      // Title normalisation (task 3.2) only: both titles carry the same
      // number and agree on the name where both have one. The scoring and
      // alignment that decide a real match are tasks 3.3 and 3.4.
      expect(audio.number, isNotNull, reason: '$audio');
      expect(audio.number, text.number, reason: '$audio vs $text');
      expect(
        audio.name.isEmpty || text.name.isEmpty || audio.name == text.name,
        isTrue,
        reason: '$audio vs $text',
      );
    })
    ..define(
      'matching runs twice on the same inputs',
      (ctx, args) => _pending('matching runs twice on the same inputs'),
    )
    ..define(
      'the results are identical',
      (ctx, args) => _pending('the results are identical'),
    )
    ..define(
      'a Gutenberg text with a header, {int} chapters and a licence section, and an audiobook with {int} chapters plus {string}',
      (ctx, args) => _pending(
        'a Gutenberg text with a header, {int} chapters and a licence section, and an audiobook with {int} chapters plus {string}',
      ),
    )
    ..define(
      'the {int} audio chapters match the {int} text chapters and the opening credits and licence stay unmatched',
      (ctx, args) => _pending(
        'the {int} audio chapters match the {int} text chapters and the opening credits and licence stay unmatched',
      ),
    )
    ..define(
      'the audiobook has a chapter {string} and the text has a chapter {string}',
      (ctx, args) => _pending(
        'the audiobook has a chapter {string} and the text has a chapter {string}',
      ),
    )
    ..define(
      'those two are matched by title',
      (ctx, args) => _pending('those two are matched by title'),
    )
    ..define(
      'the user scrolls within text chapter {int} while audio is in chapter {int}',
      (ctx, args) => _pending(
        'the user scrolls within text chapter {int} while audio is in chapter {int}',
      ),
    )
    ..define(
      'following stops, the text stays where the user scrolled and the indicator is shown as off',
      (ctx, args) => _pending(
        'following stops, the text stays where the user scrolled and the indicator is shown as off',
      ),
    )
    ..define(
      'the reader is not following',
      (ctx, args) => _pending('the reader is not following'),
    )
    ..define(
      'audio enters chapter {int}',
      (ctx, args) => _pending('audio enters chapter {int}'),
    )
    ..define(
      'the reader does not move',
      (ctx, args) => _pending('the reader does not move'),
    )
    ..define(
      'the user corrected chapter {int}',
      (ctx, args) => _pending('the user corrected chapter {int}'),
    )
    ..define(
      'the book\'s chapter list is re-read with the same {int} chapters',
      (ctx, args) => _pending(
        'the book\'s chapter list is re-read with the same {int} chapters',
      ),
    )
    ..define(
      'the correction remains',
      (ctx, args) => _pending('the correction remains'),
    )
    ..define(
      'a manually matched text chapter no longer exists after a text replacement',
      (ctx, args) => _pending(
        'a manually matched text chapter no longer exists after a text replacement',
      ),
    )
    ..define(
      'its row is cleared and a notice states how many manual matches were dropped',
      (ctx, args) => _pending(
        'its row is cleared and a notice states how many manual matches were dropped',
      ),
    )
    ..define('airplane mode', (ctx, args) => _pending('airplane mode'))
    ..define(
      'a text is linked from the device',
      (ctx, args) => _pending('a text is linked from the device'),
    )
    ..define(
      'matching completes and the summary is shown',
      (ctx, args) => _pending('matching completes and the summary is shown'),
    )
    ..define(
      '{int} audio chapters are matched against {int} text chapters',
      (ctx, args) => _pending(
        '{int} audio chapters are matched against {int} text chapters',
      ),
    )
    ..define(
      'matching completes within {int} second in the performance test',
      (ctx, args) => _pending(
        'matching completes within {int} second in the performance test',
      ),
    )
    ..define(
      'playback is in chapter {int} and the reader is following',
      (ctx, args) =>
          _pending('playback is in chapter {int} and the reader is following'),
    )
    ..define(
      'it shows the estimated paragraph of text chapter {int} (its start when no estimate exists), unless a reading position was saved while the user was last reading in that same chapter and following was not active',
      (ctx, args) => _pending(
        'it shows the estimated paragraph of text chapter {int} (its start when no estimate exists), unless a reading position was saved while the user was last reading in that same chapter and following was not active',
      ),
    )
    ..define(
      'the user seeks to another audio chapter',
      (ctx, args) => _pending('the user seeks to another audio chapter'),
    )
    ..define(
      'the reader follows to the matched chapter',
      (ctx, args) => _pending('the reader follows to the matched chapter'),
    )
    ..define(
      'the user switches to Cover and then back to Text',
      (ctx, args) =>
          _pending('the user switches to Cover and then back to Text'),
    )
    ..define(
      'the reader shows the estimated paragraph and following is on',
      (ctx, args) => _pending(
        'the reader shows the estimated paragraph and following is on',
      ),
    )
    ..define(
      'the reader is following in chapter {int}',
      (ctx, args) => _pending('the reader is following in chapter {int}'),
    )
    ..define(
      'playback enters an unmatched audio chapter',
      (ctx, args) => _pending('playback enters an unmatched audio chapter'),
    )
    ..define(
      'the reader keeps showing chapter {int} and shows the note',
      (ctx, args) =>
          _pending('the reader keeps showing chapter {int} and shows the note'),
    );
}

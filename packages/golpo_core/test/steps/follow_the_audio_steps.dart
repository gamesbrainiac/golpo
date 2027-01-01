/// Steps of `features/follow-the-audio/` that run without a screen.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/map_support.dart';
import 'registry.dart';

/// Registers the follow-the-audio steps.
void registerFollowTheAudioSteps(StepRegistry registry) {
  registry
    ..define('the linked text belongs to another book', (ctx, args) {
      final heard = spoken(madeWords(5000, 1));
      ctx.state['result'] = mapOfOneFile(
        MapBook([('One', paragraphs(madeWords(5000, 2)))]),
        heard,
        heard.last.endMs,
      );
    })
    // The core gives no map and a reason of its own; what Golpo says, and the
    // estimate that stays, are checked with the screens of MAP-302.
    ..define(
      'no map is kept, Golpo says that text and audio do not fit, and the '
      'estimate stays',
      (ctx, args) {
        final result = ctx.state['result']! as MapResult;
        expect(result, isA<MapRefused>());
        expect((result as MapRefused).reason, MapRefusal.otherText);
      },
    )
    ..define(
      'a book is one long file without chapters and its text has chapters',
      (ctx, args) {
        final words = madeWords(12000, 3);
        final book = MapBook([
          for (var c = 0; c < 8; c++)
            (
              'Chapter ${c + 1}',
              paragraphs(words.sublist(c * 1500, (c + 1) * 1500)),
            ),
        ]);
        final heard = withSlips(spoken(words), 20, 4);
        ctx.state['book'] = book;
        ctx.state['result'] = mapOfOneFile(book, heard, 12000 * stepMs);
      },
    )
    ..define('the map leads to the right chapter of the text at every time', (
      ctx,
      args,
    ) {
      final book = ctx.state['book']! as MapBook;
      final map = (ctx.state['result']! as MapFits).map;
      for (var ms = 0; ms < 12000 * stepMs; ms += 500) {
        // Within two words of a border either chapter is right.
        final word = ms ~/ stepMs + 1;
        if ((word + 2) % 1500 < 5) continue;
        final place = map.placeAt(0, ms);
        expect(place.state, MapState.read, reason: '$ms ms');
        expect(
          book.space.locateWord(place.word)!.chapter,
          (word - 1) ~/ 1500,
          reason: '$ms ms',
        );
      }
    });
}

// The listening journey (see journey_on_host.dart) with every comparison of
// the highlight put off by two seconds, as on a slow machine or tablet where
// the audio is already further when the test looks (LOC-613). The journey still
// passes, because it accepts the paragraphs the narrator was in between the
// start of the wait and the comparison; the narrator's paragraphs of each
// comparison are in its log.
@Timeout(Duration(seconds: 120))
library;

import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/listening_journey_test.dart'
    show listeningComparisonDelay;
import '../../integration_test/support/narrated_book.dart';
import 'journey_on_host.dart';

void main() {
  test('a comparison that comes late still finds the highlight where the '
      'audio was', () async {
    listeningComparisonDelay = const Duration(seconds: 2);
    addTearDown(() => listeningComparisonDelay = Duration.zero);
    final result = await journeyOnHost('listening');
    final log = '${result['log']}';
    expect(result['passed'], isTrue, reason: log);
    expect(log, contains('LISTENING back: by play, '));
    final sees = RegExp(
      r'the narrator in (\d+) paragraphs while it was waited for',
    ).allMatches(log).map((m) => int.parse(m.group(1)!)).toList();
    expect(sees, hasLength(2), reason: log);
    expect(
      sees.last,
      greaterThan(1),
      reason: 'the audio moved on into another paragraph meanwhile; $log',
    );
  });

  group('the paragraphs the narrator was in', () {
    final story = narratedStory();
    final first = story.first;

    test('only the paragraph of a place that does not move', () {
      final at = first.inside(2);
      expect(narratorsBetween(story, at, at), {(0, 2)});
    });

    test('every paragraph from the start of the wait to the comparison, and '
        'no other', () {
      final from = first.inside(2);
      final to = first.inside(4);
      expect(narratorsBetween(story, from, to), {(0, 2), (0, 3), (0, 4)});
      // The paragraph before the start and the one after the comparison are
      // not there.
      expect(narratorsBetween(story, from, to), isNot(contains((0, 1))));
      expect(narratorsBetween(story, from, to), isNot(contains((0, 5))));
    });

    test('across a chapter', () {
      final last = first.blocks.length - 1;
      final found = narratorsBetween(
        story,
        first.inside(last),
        first.length + story[1].inside(1),
      );
      expect(found, containsAll({(0, last), (1, 0), (1, 1)}));
      expect(found, isNot(contains((0, last - 1))));
      expect(found, isNot(contains((1, 2))));
    });

    test('an audio that went back cannot be compared', () {
      expect(
        () => narratorsBetween(story, first.inside(3), first.inside(2)),
        throwsArgumentError,
      );
    });
  });
}

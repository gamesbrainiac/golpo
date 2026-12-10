import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_scrubber.dart';

/// Usage: they are divided by {1.5}
///
/// The seeded book lasts an hour, in two chapters of half an hour, and sits
/// at its start: the chapter has 30:00 and the book 60:00 of audio left.
Future<void> theyAreDividedBy(WidgetTester tester, num divisor) async {
  String text(Key key) => tester.widget<Text>(find.byKey(key)).data!;
  const chapterAudio = Duration(minutes: 30);
  const bookAudio = Duration(hours: 1);
  Duration divided(Duration d) =>
      Duration(microseconds: (d.inMicroseconds / divisor).round());
  expect(
    text(playerChapterRemainingKey),
    '-${formatClock(divided(chapterAudio))}',
  );
  expect(
    text(playerBookRemainingKey),
    '${formatClock(divided(bookAudio))} left in book',
  );
}

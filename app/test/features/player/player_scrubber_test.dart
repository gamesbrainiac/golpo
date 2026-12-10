@Tags(['player-ui'])
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';

String _text(WidgetTester tester, Key key) =>
    tester.widget<Text>(find.byKey(key)).data!;

Future<TestGesture> _down(WidgetTester tester, double fraction) async {
  final rect = tester.getRect(find.byKey(playerScrubberKey));
  final track = rect.width - 16;
  return tester.startGesture(
    Offset(rect.left + 8 + track * fraction, rect.center.dy),
    kind: PointerDeviceKind.touch,
  );
}

Offset _at(WidgetTester tester, double fraction) {
  final rect = tester.getRect(find.byKey(playerScrubberKey));
  return Offset(rect.left + 8 + (rect.width - 16) * fraction, rect.center.dy);
}

FakeAudioBackend get _backend => testPlayer.backend;

void main() {
  group('formatting', () {
    test('clock shows m:ss below an hour and h:mm:ss from an hour', () {
      expect(formatClock(Duration.zero), '0:00');
      expect(
        formatClock(const Duration(seconds: 59, milliseconds: 999)),
        '0:59',
      );
      expect(formatClock(const Duration(minutes: 12, seconds: 3)), '12:03');
      expect(formatClock(const Duration(minutes: 59, seconds: 59)), '59:59');
      expect(formatClock(const Duration(hours: 1)), '1:00:00');
      expect(
        formatClock(const Duration(hours: 11, minutes: 5, seconds: 9)),
        '11:05:09',
      );
      expect(formatClock(const Duration(seconds: -4)), '0:00');
    });

    test('remaining rounds a fraction of a second up', () {
      expect(formatRemaining(const Duration(milliseconds: 1)), '0:01');
      expect(formatRemaining(const Duration(seconds: 2)), '0:02');
      expect(formatRemaining(Duration.zero), '0:00');
    });

    test('audio is divided by the speed', () {
      expect(
        atSpeed(const Duration(minutes: 60), 2),
        const Duration(minutes: 30),
      );
      expect(
        atSpeed(const Duration(minutes: 30), 1.5),
        const Duration(minutes: 20),
      );
      expect(
        atSpeed(const Duration(minutes: 1), 0),
        const Duration(minutes: 1),
      );
    });

    test('spoken durations drop zero parts and pluralise', () {
      expect(
        spokenDuration(const Duration(minutes: 12, seconds: 3)),
        '12 minutes 3 seconds',
      );
      expect(spokenDuration(const Duration(minutes: 40)), '40 minutes');
      expect(
        spokenDuration(const Duration(hours: 1, seconds: 1)),
        '1 hour 1 second',
      );
      expect(spokenDuration(Duration.zero), '0 seconds');
    });
  });

  group('drag', () {
    testWidgets('a cancelled drag restores the times and does not seek', (
      tester,
    ) async {
      await ensurePlayerOpen(tester);
      final g = await _down(tester, 0.25);
      await g.moveTo(_at(tester, 0.4));
      await g.moveTo(_at(tester, 0.8));
      await tester.pump();
      expect(_text(tester, playerElapsedKey), '24:00');
      await g.cancel();
      await settlePlayer(tester);
      expect(_text(tester, playerElapsedKey), '0:00');
      expect(_backend.position, Duration.zero);
    });

    testWidgets('the drag target is the position of the finger, clamped', (
      tester,
    ) async {
      await ensurePlayerOpen(tester);
      final g = await _down(tester, 0.25);
      await g.moveTo(_at(tester, 0.4));
      await g.moveTo(const Offset(2000, 400));
      await tester.pump();
      expect(_text(tester, playerElapsedKey), '30:00');
      expect(_text(tester, playerChapterRemainingKey), '-0:00');
      await g.up();
      await settlePlayer(tester);
    });

    testWidgets('a tap seeks inside the chapter without a preview', (
      tester,
    ) async {
      await ensurePlayerOpen(tester);
      await tester.tapAt(_at(tester, 0.5));
      await settlePlayer(tester);
      expect(_backend.position, const Duration(minutes: 15));
      expect(_text(tester, playerElapsedKey), '15:00');
    });

    testWidgets('the bar spans the current chapter', (tester) async {
      await ensurePlayerOpen(tester);
      await tester.tap(find.byKey(const ValueKey('player-next-chapter')));
      await settlePlayer(tester);
      expect(_text(tester, playerElapsedKey), '0:00');
      expect(_text(tester, playerChapterRemainingKey), '-30:00');
      await tester.tapAt(_at(tester, 0.5));
      await settlePlayer(tester);
      expect(_backend.position, const Duration(minutes: 45));
      expect(_text(tester, playerBookRemainingKey), '15:00 left in book');
    });

    testWidgets('the target is at least 44 pt high and has semantics', (
      tester,
    ) async {
      await ensurePlayerOpen(tester);
      expect(
        tester.getSize(find.byKey(playerScrubberKey)).height,
        greaterThanOrEqualTo(44),
      );
      final handle = tester.ensureSemantics();
      final node = tester.getSemantics(find.byKey(playerScrubberKey));
      expect(node.label, 'Position');
      expect(node.value, '0 seconds of 30 minutes');
      handle.dispose();
    });

    testWidgets('times use tabular figures', (tester) async {
      await ensurePlayerOpen(tester);
      final style = tester.widget<Text>(find.byKey(playerElapsedKey)).style!;
      expect(style.fontFeatures, contains(const FontFeature.tabularFigures()));
    });
  });
}

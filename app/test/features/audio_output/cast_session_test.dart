@Tags(['audio-output'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/cast_notice.dart';
import 'package:golpo/features/audio_output/cast_session_providers.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo/features/player/speed_sheet.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/play_on_harness.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';

/// The Cast session as the app shows it (task 7.24), against the simulated
/// receiver: no Cast hardware is involved.
void main() {
  Future<void> closePicker(WidgetTester tester) async {
    Navigator.of(tester.element(find.text('Play on'))).pop();
    await tester.pumpAndSettle();
  }

  /// Lets a session end: closing a stream subscription completes in the real
  /// zone, which a widget test does not run by itself.
  Future<void> settleEnd(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pumpAndSettle();
  }

  /// Plays the book, chooses Kitchen and closes the picker again.
  Future<void> castToKitchen(WidgetTester tester) async {
    testPlayer.cast.addDevice(kitchen);
    await openPlayOnPicker(tester);
    await tester.tap(rowNamed('Kitchen'));
    await settlePlayer(tester);
    await tester.pumpAndSettle();
    expectRow('Kitchen', OutputKind.cast, current: true);
    await closePicker(tester);
    expect(testPlayer.speaker.isPlaying, isTrue);
    expect(testPlayer.backend.status.isSounding, isFalse);
  }

  testWidgets('the player shows the speaker as the output', (tester) async {
    await castToKitchen(tester);
    expect(find.text('Cast'), findsOneWidget);
    expect(find.byIcon(Icons.cast), findsOneWidget);
    // The phone's own outputs do not change that.
    testPlayer.routes.route = const OutputRoute(kind: OutputKind.bluetooth);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.cast), findsOneWidget);
  });

  testWidgets('the speed control shows the reported speed with its note, and '
      'the remaining time follows it', (tester) async {
    await ensureBookLoaded(tester);
    await appEngine(tester).setSpeed(3);
    await castToKitchen(tester);
    expect(testPlayer.speaker.rate, 2);
    final control = find.byKey(playerSpeedKey);
    expect(
      find.descendant(of: control, matching: find.text('2.0×')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: control,
        matching: find.text('Limited by this device'),
      ),
      findsOneWidget,
    );
    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(control).label,
      'Speed, 2.0 times, Limited by this device',
    );
    semantics.dispose();
    // An hour of book at 2.0× is about 30 minutes, not 20.
    final left = tester.widget<Text>(find.byKey(playerBookRemainingKey)).data!;
    expect(left, startsWith('30:00'), reason: left);

    // The sheet is about the choice and says what the speaker does.
    await tester.ensureVisible(control);
    await tester.tap(control);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(speedValueKey)).data, '3.0×');
    expect(find.byKey(speedLimitKey), findsOneWidget);
    await tester.tap(find.byKey(speedUseForBookKey));
    await tester.pumpAndSettle();

    // Back on the phone the chosen speed returns, without a note.
    await openPlayOnPicker(tester);
    await tester.tap(rowNamed('This phone'));
    await settleEnd(tester);
    await closePicker(tester);
    expect(
      find.descendant(of: control, matching: find.text('3.0×')),
      findsOneWidget,
    );
    expect(find.text('Limited by this device'), findsNothing);
  });

  testWidgets('"Reconnecting" shows until the speaker is back', (tester) async {
    await castToKitchen(tester);
    testPlayer.cast.dropConnection();
    await tester.pumpAndSettle();
    expect(find.text('Reconnecting'), findsOneWidget);
    expect(find.byKey(castNoticeDismissKey), findsNothing);
    expect(testPlayer.backend.status.isSounding, isFalse);
    testPlayer.cast.restoreConnection();
    await settlePlayer(tester);
    await tester.pumpAndSettle();
    expect(find.text('Reconnecting'), findsNothing);
    expect(testPlayer.speaker.isPlaying, isTrue);
  });

  testWidgets('leaving Wi-Fi says so and pauses the speaker', (tester) async {
    await castToKitchen(tester);
    testPlayer.addresses.leaveNetwork();
    await settlePlayer(tester);
    await tester.pumpAndSettle();
    expect(find.text('Phone is no longer on the same network'), findsOneWidget);
    expect(testPlayer.speaker.isPlaying, isFalse);
    expect(testPlayer.backend.status.isSounding, isFalse);
  });

  testWidgets('a session that ended says why in both players until the book '
      'plays again', (tester) async {
    await castToKitchen(tester);
    testPlayer.cast.endSession();
    await settleEnd(tester);
    expect(find.textContaining('Kitchen stopped playing'), findsOneWidget);
    expect(appEngine(tester).state.isPlaying, isFalse);
    await tester.tap(find.byKey(playerCloseKey));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(miniPlayerKey),
        matching: find.textContaining('Kitchen stopped playing'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(miniPlayerPlayPauseKey));
    await settlePlayer(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(castNoticeKey), findsNothing);
    expect(testPlayer.backend.status.isSounding, isTrue);
  });

  testWidgets('the end message can be dismissed', (tester) async {
    await castToKitchen(tester);
    testPlayer.cast.dropConnection();
    testPlayer.clock.advance(const Duration(seconds: 31));
    await settleEnd(tester);
    expect(find.textContaining('lost the connection'), findsOneWidget);
    await tester.tap(find.byKey(castNoticeDismissKey));
    await tester.pumpAndSettle();
    expect(find.byKey(castNoticeKey), findsNothing);
    expect(testPlayer.backend.status.isSounding, isFalse);
  });

  testWidgets('volume buttons change the speaker while it plays, and are '
      'left to the phone otherwise', (tester) async {
    await ensurePlayerOpen(tester);
    Future<bool> press(LogicalKeyboardKey key) async {
      final down = await tester.sendKeyDownEvent(key);
      final up = await tester.sendKeyUpEvent(key);
      await settlePlayer(tester);
      expect(up, down, reason: 'the release goes where the press went');
      return down;
    }

    expect(await press(LogicalKeyboardKey.audioVolumeUp), isFalse);
    await castToKitchen(tester);
    final before = testPlayer.speaker.volume;
    expect(await press(LogicalKeyboardKey.audioVolumeUp), isTrue);
    expect(await press(LogicalKeyboardKey.audioVolumeUp), isTrue);
    expect(testPlayer.speaker.volume, closeTo(before + 0.1, 0.001));
    expect(await press(LogicalKeyboardKey.audioVolumeDown), isTrue);
    expect(testPlayer.speaker.volume, closeTo(before + 0.05, 0.001));
    expect(testPlayer.volume.sets, isEmpty, reason: 'the phone keeps its own');
  });

  testWidgets('the picker slider is the speaker volume while it plays', (
    tester,
  ) async {
    await castToKitchen(tester);
    await openPlayOnPicker(tester);
    Slider slider() => tester.widget<Slider>(find.byKey(playOnVolumeKey));
    expect(slider().value, closeTo(testPlayer.speaker.volume, 0.001));
    slider().onChanged!(0.8);
    await settlePlayer(tester);
    expect(testPlayer.speaker.volume, closeTo(0.8, 0.001));
    expect(slider().value, closeTo(0.8, 0.001));
    expect(testPlayer.volume.sets, isEmpty);
  });

  group('a speaker that cannot be used', () {
    testWidgets('fails with Retry, which works when it can', (tester) async {
      testPlayer.cast
        ..addDevice(kitchen)
        ..refuse.add('connect');
      await openPlayOnPicker(tester);
      await tester.tap(rowNamed('Kitchen'));
      await settlePlayer(tester);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('could not connect to Kitchen'),
        findsOneWidget,
      );
      expect(find.textContaining("Couldn't switch"), findsNothing);
      expect(find.byKey(playOnTakeOverKey), findsNothing);
      expect(testPlayer.backend.status.isSounding, isTrue);

      testPlayer.cast.refuse.clear();
      await tester.ensureVisible(find.byKey(playOnRetryKey));
      await tester.tap(find.byKey(playOnRetryKey));
      await settlePlayer(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(playOnFailureKey), findsNothing);
      expectRow('Kitchen', OutputKind.cast, current: true);
      expect(testPlayer.backend.status.isSounding, isFalse);
    });

    testWidgets('that is busy offers Take over and Cancel', (tester) async {
      testPlayer.cast
        ..addDevice(kitchen)
        ..busy.add(kitchen.id);
      await openPlayOnPicker(tester);
      Future<void> choose() async {
        await tester.ensureVisible(rowNamed('Kitchen'));
        await tester.tap(rowNamed('Kitchen'));
        await settlePlayer(tester);
        await tester.pumpAndSettle();
      }

      await choose();
      expect(find.textContaining('in use by another app'), findsOneWidget);
      expect(find.byKey(playOnRetryKey), findsNothing);
      await tester.ensureVisible(find.byKey(playOnCancelKey));
      await tester.tap(find.byKey(playOnCancelKey));
      await tester.pumpAndSettle();
      expect(find.byKey(playOnFailureKey), findsNothing);
      expect(testPlayer.backend.status.isSounding, isTrue);
      expectRow('This phone', OutputKind.phoneSpeaker, current: true);

      await choose();
      await tester.ensureVisible(find.byKey(playOnTakeOverKey));
      await tester.tap(find.byKey(playOnTakeOverKey));
      await settlePlayer(tester);
      await tester.pumpAndSettle();
      expect(testPlayer.cast.calls, contains('connect:kitchen:takeover'));
      expectRow('Kitchen', OutputKind.cast, current: true);
      expect(testPlayer.backend.status.isSounding, isFalse);
    });
  });

  testWidgets('a speaker of an earlier run that cannot be reached holds the '
      'first play back and says why', (tester) async {
    testPlayer.castDiscovery = testPlayer.cast;
    testPlayer.cast.leftover = CastLeftover.unconfirmed;
    await ensurePlayerOpen(tester);
    expect(testPlayer.backend.status.isSounding, isFalse);
    expect(find.text(CastNotice.leftover.text), findsOneWidget);
    await tester.tap(find.byKey(playerPlayPauseKey));
    await settlePlayer(tester);
    await tester.pumpAndSettle();
    expect(testPlayer.backend.status.isSounding, isTrue);
    expect(find.byKey(castNoticeKey), findsNothing);
  });
}

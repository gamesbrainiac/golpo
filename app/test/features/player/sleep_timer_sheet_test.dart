// Goldens are regenerated from the `app/` directory with:
//   fvm flutter test --update-goldens --tags golden \
//     test/features/player/sleep_timer_sheet_test.dart
@Tags(['sleep-timer'])
library;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/playback_settings_controller.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/sleep_timer_providers.dart';
import 'package:golpo/features/player/sleep_timer_sheet.dart';
import 'package:golpo/features/player/sleep_timer_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/shell_harness.dart';
import '../../support/sleep_timer_harness.dart';
import '../../theme/font_loader.dart';

Future<SleepTimer> _open(WidgetTester tester) async {
  await ensureBookLoaded(tester);
  final timer = await appSleepTimer(tester);
  await openSleepSheet(tester);
  return timer;
}

Future<void> _enter(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(sleepCustomFieldKey), text);
  await tester.ensureVisible(find.byKey(sleepCustomStartKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(sleepCustomStartKey));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('the control opens the sheet with the six presets', (
    tester,
  ) async {
    await _open(tester);
    for (final minutes in [5, 10, 15, 30, 45, 60]) {
      expect(find.byKey(sleepPresetKey(minutes)), findsOneWidget);
      expect(find.text('$minutes minutes'), findsOneWidget);
    }
    expect(find.byKey(sleepEndOfChapterKey), findsOneWidget);
    expect(find.byKey(sleepCancelKey), findsNothing);
  });

  testWidgets('a preset starts its countdown and closes the sheet', (
    tester,
  ) async {
    final timer = await _open(tester);
    await tester.tap(find.byKey(sleepPresetKey(30)));
    await tester.pumpAndSettle();
    expect(timer.state.isRunning, isTrue);
    expect(timer.state.total, const Duration(minutes: 30));
    expect(find.byKey(sleepPresetKey(30)), findsNothing);
    expect(sleepControlTextOf(tester), '30:00');
  });

  testWidgets('a custom duration starts a countdown', (tester) async {
    final timer = await _open(tester);
    await _enter(tester, '95');
    expect(timer.state.total, const Duration(minutes: 95));
    expect(sleepControlTextOf(tester), '1:35:00');
  });

  testWidgets('0, more than 720 and no number are refused with a message', (
    tester,
  ) async {
    final timer = await _open(tester);
    await _enter(tester, '0');
    expect(find.text('Enter at least 1 minute.'), findsOneWidget);
    await _enter(tester, '721');
    expect(find.text('Enter at most 720 minutes.'), findsOneWidget);
    await _enter(tester, '');
    expect(find.text(sleepCustomNotANumber), findsOneWidget);
    expect(timer.state.status, SleepTimerStatus.idle);
    expect(find.byKey(sleepCustomFieldKey), findsOneWidget);
    // Typing again clears the message.
    await tester.enterText(find.byKey(sleepCustomFieldKey), '5');
    await tester.pump();
    expect(find.byKey(sleepErrorKey), findsNothing);
  });

  testWidgets('End of chapter starts a chapter timer', (tester) async {
    final timer = await _open(tester);
    await tester.tap(find.byKey(sleepEndOfChapterKey));
    await tester.pumpAndSettle();
    expect(timer.state.mode, SleepTimerMode.endOfChapter);
    expect(timer.state.isRunning, isTrue);
  });

  testWidgets('a running timer shows its time, offers Cancel and no Extend', (
    tester,
  ) async {
    await startSleepTimer(tester, 15);
    await openSleepSheet(tester);
    expect(find.byKey(sleepRemainingKey), findsOneWidget);
    String shown() => tester.widget<Text>(find.byKey(sleepRemainingKey)).data!;
    expect(shown(), '15:00');
    expect(find.byKey(sleepCancelKey), findsOneWidget);
    // Extending only applies in the last minute.
    expect(find.byKey(sleepExtendKey), findsNothing);
    testPlayer.clock.advance(const Duration(seconds: 1));
    await settlePlayer(tester);
    expect(shown(), '14:59');
  });

  testWidgets('Extend appears in the last minute and adds the last length', (
    tester,
  ) async {
    final timer = await startSleepTimer(tester, 5);
    await passPlaybackTime(tester, const Duration(seconds: 250));
    await openSleepSheet(tester);
    expect(find.byKey(sleepExtendKey), findsOneWidget);
    await tester.tap(find.byKey(sleepExtendKey));
    await tester.pumpAndSettle();
    expect(
      timer.remaining,
      greaterThan(const Duration(minutes: 5)),
      reason: 'about 50 s plus the 5 minutes chosen',
    );
    expect(find.byKey(sleepExtendKey), findsNothing);
  });

  testWidgets('Cancel stops the timer, closes the sheet, keeps playing', (
    tester,
  ) async {
    final timer = await startSleepTimer(tester, 15);
    await openSleepSheet(tester);
    await tester.tap(find.byKey(sleepCancelKey));
    await tester.pumpAndSettle();
    expect(timer.state.status, SleepTimerStatus.idle);
    expect(find.byKey(sleepCancelKey), findsNothing);
    expect(sleepControlTextOf(tester), sleepControlIdleText);
    await passPlaybackTime(tester, const Duration(minutes: 20));
    expect(appEngine(tester).state.status, PlaybackStatus.playing);
  });

  testWidgets('the control counts down and reads its state', (tester) async {
    final semantics = tester.ensureSemantics();
    await ensurePlayerOpen(tester);
    await tester.ensureVisible(find.byKey(playerSleepTimerKey));
    await tester.pumpAndSettle();
    expect(nodeOf(tester, playerSleepTimerKey).label, 'Sleep timer');
    expect(sleepControlTextOf(tester), 'Sleep');

    final timer = await appSleepTimer(tester);
    timer.startPreset(10);
    await settlePlayer(tester);
    final node = nodeOf(tester, playerSleepTimerKey);
    expect(node.label, 'Sleep timer, 10 minutes left');
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(sleepControlTextOf(tester), '10:00');
    await passPlaybackTime(tester, const Duration(seconds: 61));
    expect(sleepControlTextOf(tester), '8:59');
    expect(
      nodeOf(tester, playerSleepTimerKey).label,
      'Sleep timer, 9 minutes left',
    );
    timer.cancel();
    await settlePlayer(tester);
    expect(nodeOf(tester, playerSleepTimerKey).label, 'Sleep timer');
    semantics.dispose();
  });

  testWidgets('the timer follows the fade-out and shake settings', (
    tester,
  ) async {
    await pumpGolpoApp(
      tester,
      overrides: [shakeAvailableProvider.overrideWithValue(true)],
    );
    await ensureBookLoaded(tester);
    final timer = await appSleepTimer(tester);
    expect(timer.fadeOut, isTrue);
    expect(timer.shakeToExtend, isTrue);
    final settings = appContainer(tester)
        .read(playbackSettingsProvider.notifier);
    await settings.setSleepFadeOut(on: false);
    await settings.setShakeToExtend(on: false);
    await settlePlayer(tester);
    expect(timer.fadeOut, isFalse);
    expect(timer.shakeToExtend, isFalse);
  });

  testWidgets('shake to extend counts as off while no sensor exists', (
    tester,
  ) async {
    await ensureBookLoaded(tester);
    final timer = await appSleepTimer(tester);
    expect(appContainer(tester).read(shakeAvailableProvider), isFalse);
    expect(timer.shakeToExtend, isFalse);
    final settings = appContainer(tester)
        .read(playbackSettingsProvider.notifier);
    await settings.setShakeToExtend(on: true);
    await settlePlayer(tester);
    expect(timer.shakeToExtend, isFalse);
    // The stored preference is untouched, ready for a real sensor.
    expect(
      await appContainer(tester)
          .read(playbackSettingsStoreProvider)
          .requireValue
          .shakeToExtend(),
      isTrue,
    );
  });

  testWidgets('the timer follows the auto-activate window', (tester) async {
    await ensureBookLoaded(tester);
    final timer = await appSleepTimer(tester);
    expect(timer.autoWindow?.enabled, isFalse);
    const window = SleepTimerWindow(
      enabled: true,
      startMinute: 21 * 60,
      endMinute: 5 * 60,
      duration: Duration(minutes: 45),
    );
    await appContainer(tester)
        .read(playbackSettingsProvider.notifier)
        .setSleepAutoWindow(window);
    await settlePlayer(tester);
    expect(timer.autoWindow, window);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('targets are 44 points and nothing is cut at ${scale}x text', (
      tester,
    ) async {
      useDevice(tester, phone, textScale: scale);
      await startSleepTimer(tester, 15);
      await openSleepSheet(tester);
      final keys = [
        for (final m in sleepTimerPresetMinutes) sleepPresetKey(m),
        sleepEndOfChapterKey,
        sleepCustomStartKey,
        sleepCancelKey,
      ];
      for (final key in keys) {
        await tester.ensureVisible(find.byKey(key));
        await tester.pumpAndSettle();
        final size = tester.getSize(find.byKey(key));
        expect(size.height, greaterThanOrEqualTo(44), reason: '$key');
        expect(size.width, greaterThanOrEqualTo(44), reason: '$key');
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('sleep sheet, running, light theme', tags: ['golden'], (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await startSleepTimer(tester, 15);
    await openSleepSheet(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/sleep_timer_sheet_running_light.png'),
    );
  });

  testWidgets('sleep sheet at 200% text', tags: ['golden'], (tester) async {
    useDevice(tester, phone, textScale: 2);
    await ensureBookLoaded(tester);
    await openSleepSheet(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/sleep_timer_sheet_text_200.png'),
    );
  });
}

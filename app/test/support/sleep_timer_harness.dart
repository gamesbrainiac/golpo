import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/sleep_timer_providers.dart';
import 'package:golpo/features/player/sleep_timer_sheet.dart';
import 'package:golpo_core/golpo_core.dart';

import 'player_harness.dart';
import 'player_ui_harness.dart';

/// The sleep timer of the running app, created if it is not yet.
Future<SleepTimer> appSleepTimer(WidgetTester tester) async {
  final container = appContainer(tester);
  for (var i = 0; i < 50; i++) {
    if (container.read(sleepTimerProvider).value != null) break;
    await tester.pump(const Duration(milliseconds: 10));
  }
  return container.read(sleepTimerProvider).requireValue;
}

/// Loads the scenario's book (playing) and starts a preset timer of
/// [minutes] on the app's sleep timer.
Future<SleepTimer> startSleepTimer(WidgetTester tester, int minutes) async {
  await ensureBookLoaded(tester);
  final timer = await appSleepTimer(tester);
  timer.startPreset(minutes);
  await settlePlayer(tester);
  return timer;
}

/// Opens the full-screen player and the sleep timer sheet from its control.
Future<void> openSleepSheet(WidgetTester tester) async {
  await ensurePlayerOpen(tester);
  await tester.ensureVisible(find.byKey(playerSleepTimerKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(playerSleepTimerKey));
  await tester.pumpAndSettle();
  expect(find.byKey(sleepPresetKey(30)), findsOneWidget);
}

/// Moves fake time forward [by], one second at a time, letting the engine
/// and the timer settle after each second.
Future<void> passPlaybackTime(WidgetTester tester, Duration by) async {
  for (var i = 0; i < by.inSeconds; i++) {
    testPlayer.clock.advance(const Duration(seconds: 1));
    await tester.pump();
  }
  await settlePlayer(tester);
}

/// The text of the player's sleep timer control.
String sleepControlTextOf(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(
        of: find.byKey(playerSleepTimerKey),
        matching: find.byType(Text),
      ),
    )
    .data!;

import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';

import '../support/player_harness.dart';
import '../support/player_text_harness.dart';
import '../support/player_text_layout_harness.dart';

/// Usage: the Text tab is open in portrait while a book plays
///
/// A 360 by 640 phone upright, the player on Text, a four-chapter text resting
/// inside paragraph 12 of chapter 1; the place and the audio calls are noted.
Future<void> theTextTabIsOpenInPortraitWhileABookPlays(
  WidgetTester tester,
) async {
  await openTextTabAt(tester, const Size(360, 640));
  expect(testPlayer.backend.status.isSounding, isTrue);
  layoutScenario.before = readerTop(tester);
  playerTextScenario.callsBefore = List.of(testPlayer.backend.calls);
  expect(find.byKey(playerTextSlotKey), findsOneWidget);
}

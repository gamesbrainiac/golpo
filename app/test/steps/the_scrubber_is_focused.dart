import 'dart:ui' as ui;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_scrubber.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the scrubber is focused
///
/// Gives the scrubber the input focus the way a screen reader does.
Future<void> theScrubberIsFocused(WidgetTester tester) async {
  ensureScreenReader(tester);
  await ensurePlayerOpen(tester);
  performSemantics(tester, playerScrubberKey, SemanticsAction.focus);
  await tester.pump();
  await tester.pump();
  final flags = nodeOf(tester, playerScrubberKey).getSemanticsData();
  expect(flags.flagsCollection.isFocused, ui.Tristate.isTrue);
  playerScenario.positionBefore = testPlayer.backend.position;
}

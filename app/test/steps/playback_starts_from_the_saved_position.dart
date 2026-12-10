import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/library_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: playback starts from the saved position
///
/// The engine plays "Dune" from 15:00, where it was saved.
Future<void> playbackStartsFromTheSavedPosition(WidgetTester tester) async {
  final state = appEngine(tester).state;
  expect(state.bookId, testLibrary.bookIds['Dune']);
  expect(state.status, PlaybackStatus.playing);
  expect(state.position, const Duration(minutes: 15));
}

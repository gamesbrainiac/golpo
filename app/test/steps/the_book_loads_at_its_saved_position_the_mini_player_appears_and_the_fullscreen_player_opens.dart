import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../support/library_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the book loads at its saved position, the mini player appears and the full-screen player opens
///
/// The engine plays "Dune" from 15:00, where it was saved; the full-screen
/// player is on top and shows it, and closing it reveals the mini player.
Future<void>
theBookLoadsAtItsSavedPositionTheMiniPlayerAppearsAndTheFullscreenPlayerOpens(
  WidgetTester tester,
) async {
  final state = appEngine(tester).state;
  expect(state.bookId, testLibrary.bookIds['Dune']);
  expect(state.status, PlaybackStatus.playing);
  expect(state.position, const Duration(minutes: 15));

  expect(find.byKey(playerCoverKey), findsOneWidget);
  expect(tester.widget<Text>(find.byKey(playerTitleKey)).data, 'Dune');
  expect(find.byKey(miniPlayerKey, skipOffstage: false), findsOneWidget);

  await tester.tap(find.byKey(playerCloseKey));
  await tester.pumpAndSettle();
  expect(find.byKey(miniPlayerKey), findsOneWidget);
  expect(find.byType(FullScreenPlayer), findsNothing);
}

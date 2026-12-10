import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/playback_settings_screen.dart';

import '../support/player_ui_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the setting shows {45} and the player's forward button shows {45}
///
/// The restarted app's settings screen shows the interval, and the player of
/// a book played afterwards labels its forward button with it.
Future<void> theSettingShowsAndThePlayersForwardButtonShows(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  await openPlaybackSettings(tester);
  expect(
    tester.getSemantics(find.byKey(skipForwardRowKey)).label,
    'Skip forward, ${param1.toInt()} seconds',
  );
  await tester.tap(find.byKey(playbackSettingsBackKey));
  await tester.pumpAndSettle();
  await tester.tap(navDestination('Library'));
  await tester.pumpAndSettle();
  await ensurePlayerOpen(tester);
  final forward = find.byKey(playerSkipForwardKey);
  expect(
    tester.getSemantics(forward).label,
    'Skip forward ${param2.toInt()} seconds',
  );
  expect(
    find.descendant(of: forward, matching: find.text('${param2.toInt()}')),
    findsOneWidget,
  );
}

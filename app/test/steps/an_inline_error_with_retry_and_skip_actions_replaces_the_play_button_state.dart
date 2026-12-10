import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/player_ui_harness.dart';

/// Usage: an inline error with retry and skip actions replaces the play button state
///
/// The error sits with the transport controls (above the play button), offers
/// Retry and Skip file, and the play button shows "Play": nothing is playing.
Future<void> anInlineErrorWithRetryAndSkipActionsReplacesThePlayButtonState(
  WidgetTester tester,
) async {
  final panel = find.byKey(playerErrorKey);
  expect(panel, findsOneWidget);
  expect(find.byKey(playerRetryKey).hitTestable(), findsOneWidget);
  expect(find.byKey(playerSkipFileKey).hitTestable(), findsOneWidget);
  expect(
    tester.getRect(panel).bottom,
    lessThanOrEqualTo(tester.getRect(find.byKey(playerPlayPauseKey)).top),
    reason: 'the error sits above the transport controls',
  );
  expect(byTooltipMessage('Play'), findsOneWidget);
  expect(byTooltipMessage('Pause'), findsNothing);
}

// Tap to open (PLY-211): a tap on the media notification brings the player
// forward for the loaded book, also after a process death (the restore loads
// the book first), and never stacks a second player. The platform side
// (audio_service's `notificationClicked`) is a fake stream here; see
// docs/first-device-test.md for the real tap.
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo_core/golpo_core.dart' show RestoreOutcome;

import '../../support/notification_tap_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/restore_harness.dart' hide appEngine;

void main() {
  testWidgets('from the library with a book playing, a tap opens its player', (
    tester,
  ) async {
    await ensureAppWithNotificationTaps(tester);
    await ensureBookLoaded(tester);
    expect(find.byKey(playerCoverKey), findsNothing);

    await tapNotificationBody(tester);

    expect(find.byKey(playerCoverKey), findsOneWidget);
    expect(tester.widgetList(find.byKey(playerCloseKey)), hasLength(1));
  });

  testWidgets('taps while the player is open do not stack a second one', (
    tester,
  ) async {
    await ensureAppWithNotificationTaps(tester);
    await ensureBookLoaded(tester);

    await tapNotificationBody(tester);
    await tapNotificationBody(tester);
    // Two taps in one frame (the platform may repeat one).
    notificationClicks
      ..add(null)
      ..add(null);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(playerCloseKey));
    await tester.pumpAndSettle();
    expect(find.byKey(playerCoverKey), findsNothing);
    expect(find.byKey(miniPlayerOpenKey), findsOneWidget);
  });

  testWidgets('a tap with no book loaded does nothing', (tester) async {
    await ensureAppWithNotificationTaps(tester);
    await tester.pumpAndSettle();

    await tapNotificationBody(tester);

    expect(find.byKey(playerCoverKey), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('after the process was killed: restore loads the book, then '
      'the tap opens its player', (tester) async {
    await seedLastPlayedBook(title: 'Dune');
    await ensureAppWithNotificationTaps(tester);
    final outcome = await openAppAndAwaitRestore(tester);
    expect(outcome, RestoreOutcome.restored);
    expect(find.byKey(miniPlayerOpenKey), findsOneWidget);
    expect(find.byKey(playerCoverKey), findsNothing);

    await tapNotificationBody(tester);

    expect(find.byKey(playerCoverKey), findsOneWidget);
    expect(find.text('Dune'), findsWidgets);
    // The tap did not start playback: it was paused when it was killed.
    expect(appEngine(tester).state.isPlaying, isFalse);
  });

  testWidgets('a tap that arrives while the restore runs waits for it', (
    tester,
  ) async {
    await seedLastPlayedBook(title: 'Dune');
    await ensureAppWithNotificationTaps(tester);
    // The click is queued by the platform and delivered at once, before the
    // restore (a post-frame callback) has finished.
    notificationClicks.add(null);
    final outcome = await openAppAndAwaitRestore(tester);
    expect(outcome, RestoreOutcome.restored);
    await tester.pumpAndSettle();

    expect(find.byKey(playerCoverKey), findsOneWidget);
  });
}

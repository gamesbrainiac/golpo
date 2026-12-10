import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/shell/destinations.dart';

import '../support/shell_harness.dart';

/// Usage: the mini player appears on every tab
Future<void> theMiniPlayerAppearsOnEveryTab(WidgetTester tester) async {
  for (final destination in primaryDestinations) {
    await tester.tap(navDestination(destination.label));
    await tester.pumpAndSettle();
    expect(
      find.byKey(miniPlayerKey),
      findsOneWidget,
      reason: 'on ${destination.label}',
    );
  }
}

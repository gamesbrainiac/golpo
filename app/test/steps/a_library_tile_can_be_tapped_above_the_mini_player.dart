import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/mini_player.dart';

import '../support/library_checks.dart';

/// Usage: a library tile can be tapped above the mini player
Future<void> aLibraryTileCanBeTappedAboveTheMiniPlayer(
  WidgetTester tester,
) async {
  expect(anyLibraryRow.hitTestable(), findsWidgets);
  expect(
    tester.getTopLeft(anyLibraryRow.first).dy,
    lessThan(tester.getTopLeft(find.byKey(miniPlayerKey)).dy - 48),
  );
}

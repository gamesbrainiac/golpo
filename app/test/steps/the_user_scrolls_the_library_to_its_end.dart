import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/library_reveal.dart';
import '../support/mini_player_checks.dart';

/// Usage: the user scrolls the library to its end
Future<void> theUserScrollsTheLibraryToItsEnd(WidgetTester tester) async {
  tilesUnderTheMiniPlayer = 0;
  for (var i = 0; i < 60; i++) {
    if (tileBehindMiniPlayer(tester)) tilesUnderTheMiniPlayer++;
    await tester.drag(libraryScrollable, const Offset(0, -300));
    await tester.pumpAndSettle();
    final position = tester.state<ScrollableState>(libraryScrollable).position;
    if (position.pixels >= position.maxScrollExtent) return;
  }
  fail('the library has no end');
}

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:material_ui/material_ui.dart';

import '../support/player_ui_harness.dart';

/// Usage: a placeholder cover with the book title initial is drawn
Future<void> aPlaceholderCoverWithTheBookTitleInitialIsDrawn(
  WidgetTester tester,
) async {
  final fallback = find.descendant(
    of: find.byKey(playerCoverKey),
    matching: find.byKey(const ValueKey('book-cover-fallback')),
  );
  expect(fallback, findsOneWidget);
  expect(
    find.descendant(
      of: fallback,
      matching: find.text(playerScenario.title.substring(0, 1)),
    ),
    findsOneWidget,
  );
}

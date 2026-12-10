import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

/// Usage: the skip buttons show {15} and {30}
Future<void> theSkipButtonsShowAnd(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  expect(
    find.descendant(
      of: find.byKey(playerSkipBackKey),
      matching: find.text('${param1.toInt()}'),
    ),
    findsOneWidget,
  );
  expect(
    find.descendant(
      of: find.byKey(playerSkipForwardKey),
      matching: find.text('${param2.toInt()}'),
    ),
    findsOneWidget,
  );
}

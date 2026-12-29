import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/organize/shelf_drag.dart';

/// Usage: the tile under the finger says {'Group these two'}
Future<void> theTileUnderTheFingerSays(
  WidgetTester tester,
  String param1,
) async {
  expect(
    find.descendant(
      of: find.byKey(shelfGroupHintKey),
      matching: find.text(param1),
    ),
    findsOneWidget,
  );
  expect(find.byKey(shelfGapHintKey), findsNothing);
}

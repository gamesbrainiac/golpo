import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/organize/shelf_drag.dart';

/// Usage: no line shows in the gap and no tile says anything
Future<void> noLineShowsInTheGapAndNoTileSaysAnything(
  WidgetTester tester,
) async {
  expect(find.byKey(shelfGapHintKey), findsNothing);
  expect(find.byKey(shelfGroupHintKey), findsNothing);
}

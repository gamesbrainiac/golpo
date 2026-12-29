import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/organize/shelf_drag.dart';

/// Usage: a line shows in the gap and no tile says anything
Future<void> aLineShowsInTheGapAndNoTileSaysAnything(
  WidgetTester tester,
) async {
  expect(find.byKey(shelfGapHintKey), findsOneWidget);
  expect(find.byKey(shelfGroupHintKey), findsNothing);
}

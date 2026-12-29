import 'package:flutter_test/flutter_test.dart';

import '../support/highlighted_harness.dart';

/// Usage: the highlighted tile shows the text {'Dune'}
Future<void> theHighlightedTileShowsTheText(
  WidgetTester tester,
  String param1,
) async {
  expect(inHighlightedTile(find.text(param1)), findsOneWidget);
}

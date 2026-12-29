import 'package:flutter_test/flutter_test.dart';

import '../support/highlighted_harness.dart';

/// Usage: it is announced as {'Continue listening: Dune'}
///
/// The label of the highlighted tile, a button, starts with [param1].
Future<void> itIsAnnouncedAs(WidgetTester tester, String param1) async {
  final node = tester.getSemantics(highlightedTile);
  expect(node.label, startsWith(param1));
  expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
}

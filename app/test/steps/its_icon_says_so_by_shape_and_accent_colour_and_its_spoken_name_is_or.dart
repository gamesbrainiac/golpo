import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';

import '../support/follow_harness.dart';

/// Usage: its icon says so by shape and accent colour, and its spoken name is {'Following the audio chapter'} or {'Estimated position'}
Future<void> itsIconSaysSoByShapeAndAccentColourAndItsSpokenNameIsOr(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  // [followIndicatorText] compares icon and colour with the words.
  final name = followIndicatorText(tester);
  expect(name, anyOf('$param1, on', '$param2, on'));
  expect(tester.getSemantics(find.byKey(followIndicatorKey)).label, name);
}

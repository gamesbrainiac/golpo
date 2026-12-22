import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:material_ui/material_ui.dart';

import '../support/follow_harness.dart';

/// Usage: it shows {'Following the audio chapter'} or {'Estimated position'} as a text label, not colour alone
Future<void> itShowsOrAsATextLabelNotColourAlone(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final text = followIndicatorText(tester);
  expect(text.startsWith(param1) || text.startsWith(param2), isTrue);
  // The label is text next to an icon, never only a colour.
  expect(
    find.descendant(
      of: find.byKey(followIndicatorKey),
      matching: find.byType(Icon),
    ),
    findsOneWidget,
  );
}

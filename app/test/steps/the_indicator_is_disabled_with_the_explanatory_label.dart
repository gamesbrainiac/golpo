import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';

import '../support/follow_harness.dart';

/// Usage: the indicator is disabled with the explanatory label
Future<void> theIndicatorIsDisabledWithTheExplanatoryLabel(
  WidgetTester tester,
) async {
  final handle = tester.ensureSemantics();
  expect(
    followIndicatorText(tester),
    'No matching text for this audio chapter',
  );
  final node = tester.getSemantics(find.byKey(followIndicatorKey));
  expect(node.label, 'No matching text for this audio chapter');
  expect(node.flagsCollection.isEnabled.name, 'isFalse');
  handle.dispose();
}

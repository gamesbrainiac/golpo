import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: both copies are named and one is preselected
Future<void> bothCopiesAreNamedAndOneIsPreselected(WidgetTester tester) async {
  expect(find.text('M4B, 3 MB, 53 min'), findsOneWidget);
  expect(find.text('M4B, 2 MB, 53 min'), findsOneWidget);
  expect(
    tester.widget<RadioGroup<int>>(find.byType(RadioGroup<int>)).groupValue,
    0,
  );
  expect(find.textContaining('Suggested: the larger one'), findsOneWidget);
}

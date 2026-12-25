import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/sleep_timer_sheet.dart';

/// Usage: the presets scroll and the cancel control stays visible
Future<void> thePresetsScrollAndTheCancelControlStaysVisible(
  WidgetTester tester,
) async {
  expect(tester.takeException(), isNull);
  expect(find.byKey(sleepCancelKey).hitTestable(), findsOneWidget);
  final last = find.byKey(sleepCustomStartKey);
  await tester.ensureVisible(last);
  await tester.pumpAndSettle();
  expect(
    last.hitTestable(),
    findsOneWidget,
    reason: 'presets scroll into view',
  );
  expect(
    find.byKey(sleepCancelKey).hitTestable(),
    findsOneWidget,
    reason: 'Cancel stays visible after scrolling',
  );
}

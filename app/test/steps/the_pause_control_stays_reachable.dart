import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_a11y_harness.dart';
import '../support/downloads_harness.dart';

/// Usage: the pause control stays reachable
Future<void> thePauseControlStaysReachable(WidgetTester tester) async {
  final id = downloadsScenario.controller.current.first.id;
  final pause = find.byKey(pauseKey(id));
  expect(pause, findsOneWidget);
  await tester.ensureVisible(pause);
  await tester.pump();
  expect(isReachable(tester, pause), isTrue);
}

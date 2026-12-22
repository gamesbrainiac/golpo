import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_row.dart';

import '../support/downloads_harness.dart';

/// Usage: the row shows a progress bar, {'126 MB of 300 MB'} and {'12 min left'}
Future<void> theRowShowsAProgressBarAnd(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final id = downloadsScenario.controller.current.single.id;
  expect(find.byKey(downloadProgressKey(id)), findsOneWidget);
  expect(find.text(param1), findsOneWidget);
  expect(find.text(param2), findsOneWidget);
}

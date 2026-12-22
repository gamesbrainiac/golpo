import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/downloads_harness.dart';

/// Usage: the in-progress figure drops by {500} MB
///
/// The footer's in-progress figure is the figure before the delete less
/// the megabytes of the deleted entry.
Future<void> theInprogressFigureDropsByMb(
  WidgetTester tester,
  num param1,
) async {
  final s = downloadsScenario;
  final after =
      s.controller.inProgressBeforeDelete - (param1 * 1000000).round();
  await tester.pumpAndSettle();
  expect(
    find.textContaining('${formatDownloadBytes(after)} in progress'),
    findsOneWidget,
  );
}

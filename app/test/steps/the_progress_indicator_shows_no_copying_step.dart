import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_progress_sheet.dart';

/// Usage: the progress indicator shows no copying step
///
/// The linked stages ("Reading details" here) are shown and nothing says
/// "Copying".
Future<void> theProgressIndicatorShowsNoCopyingStep(WidgetTester tester) async {
  expect(find.byKey(importSheetStageKey), findsOneWidget);
  expect(find.text('Reading details'), findsOneWidget);
  expect(find.textContaining('Copying'), findsNothing);
}

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';

import '../support/reader_harness.dart';

/// Usage: the sheet dismisses on tap outside
Future<void> theSheetDismissesOnTapOutside(WidgetTester tester) async {
  await tester.tapAt(const Offset(180, 20));
  await readerScenario.open.settle(tester);
  expect(find.byKey(readerHearingThisKey), findsNothing);
}

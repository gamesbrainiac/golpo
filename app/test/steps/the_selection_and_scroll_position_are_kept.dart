import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/selection/selection_bar.dart';

import '../support/landscape_harness.dart';

/// Usage: the selection and scroll position are kept
Future<void> theSelectionAndScrollPositionAreKept(WidgetTester tester) async {
  expect(find.byKey(selectionBarKey), findsOneWidget);
  expect(find.text('2 selected'), findsOneWidget);
  expect(visibleListScrollOffset(tester), closeTo(scrollBeforeRotation!, 0.5));
}

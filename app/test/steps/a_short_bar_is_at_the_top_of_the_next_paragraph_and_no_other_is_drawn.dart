import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_marker.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: a short bar is at the top of the next paragraph and no other is drawn
Future<void> aShortBarIsAtTheTopOfTheNextParagraphAndNoOtherIsDrawn(
  WidgetTester tester,
) async {
  final f = followScenario;
  final next = f.markedBlock! + 1;
  expect(find.byKey(readerMarkerKey), findsOneWidget);
  expect(f.markerBlock(tester), next);
  final text = f.textRect(tester, next);
  expect(f.markerRect(tester)!.top, closeTo(text.top, 0.01));
  expect(f.markerLength(tester), lessThan(text.height / 5));
}

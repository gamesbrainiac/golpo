import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: the book screen then shows {'Added to downloads'}
Future<void> theBookScreenThenShows(WidgetTester tester, String param1) async {
  await passTime(tester, const Duration(seconds: 2));
  await tester.pumpAndSettle();
  expect(find.text(param1), findsOneWidget);
  expect(preparingWorld.sink.entries, hasLength(1));
}

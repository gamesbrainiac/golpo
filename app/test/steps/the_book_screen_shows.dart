import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: the book screen shows {'LibriVox could not prepare this download. Its activity log says why.'}
///
/// As a Given ("Preparing download" already shown) it taps Download first.
Future<void> theBookScreenShows(WidgetTester tester, String param1) async {
  final world = preparingWorld;
  if (!world.downloadTapped && param1 == 'Preparing download') {
    await tapBookButton(tester, 'Download');
  }
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  expect(find.text(param1), findsOneWidget);
}

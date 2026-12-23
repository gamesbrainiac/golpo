import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the reader is following
///
/// The reader follows the audio of text chapter 2, a few minutes in, with its
/// estimate and marker.
Future<void> theReaderIsFollowing(WidgetTester tester) async {
  final f = await openAutoScroll(tester);
  await f.tick(tester, 3);
}

import 'package:flutter_test/flutter_test.dart';

import '../support/follow_harness.dart';

/// Usage: the reader is following
Future<void> theReaderIsFollowing(WidgetTester tester) async {
  await openFollow(tester);
}

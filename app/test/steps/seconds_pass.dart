import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: {60} seconds pass
///
/// Then one more second, so a list that redraws at most twice a second shows
/// what the last poll changed.
Future<void> secondsPass(WidgetTester tester, num param1) async {
  await passTime(
    tester,
    Duration(seconds: param1.toInt()),
    step: const Duration(seconds: 10),
  );
  await passTime(tester, const Duration(seconds: 1));
}

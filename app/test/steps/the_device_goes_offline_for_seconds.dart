import 'package:flutter_test/flutter_test.dart';

import '../support/book_detail_harness.dart' show bookScenario;
import '../support/preparing_world.dart';
import '../support/search_harness.dart' show searchScenario;

/// Usage: the device goes offline for {60} seconds
Future<void> theDeviceGoesOfflineForSeconds(
  WidgetTester tester,
  num param1,
) async {
  searchScenario.connectivity.isOnline = false;
  bookScenario.connectivity.isOnline = false;
  await tester.pump();
  await passTime(
    tester,
    Duration(seconds: param1.toInt()),
    step: const Duration(seconds: 10),
  );
}

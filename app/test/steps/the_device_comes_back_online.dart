import 'package:flutter_test/flutter_test.dart';

import '../support/book_detail_harness.dart' show bookScenario;
import '../support/search_harness.dart' show searchScenario;

/// Usage: the device comes back online
Future<void> theDeviceComesBackOnline(WidgetTester tester) async {
  bookScenario.connectivity.isOnline = true;
  searchScenario.connectivity.isOnline = true;
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: nothing has been downloaded
Future<void> nothingHasBeenDownloaded(WidgetTester tester) async {
  downloadsScenario.controller.set(const []);
}

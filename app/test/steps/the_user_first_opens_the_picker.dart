import 'package:flutter_test/flutter_test.dart';

import '../support/play_on_harness.dart';

/// Usage: the user first opens the picker
Future<void> theUserFirstOpensThePicker(WidgetTester tester) =>
    openPlayOnPicker(tester);

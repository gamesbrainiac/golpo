import 'package:flutter_test/flutter_test.dart';

import '../support/listening_attempts_harness.dart';

/// Usage: a recognition failed with a technical cause
Future<void> aRecognitionFailedWithATechnicalCause(WidgetTester tester) =>
    failOneRecognition(tester);

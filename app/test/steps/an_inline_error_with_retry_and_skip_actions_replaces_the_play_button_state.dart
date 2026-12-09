import 'package:flutter_test/flutter_test.dart';

/// Usage: an inline error with retry and skip actions replaces the play button state
Future<void> anInlineErrorWithRetryAndSkipActionsReplacesThePlayButtonState(
  WidgetTester tester,
) async {
  throw UnimplementedError();
}

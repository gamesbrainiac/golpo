import 'package:flutter_test/flutter_test.dart';

/// Usage: I see no error message
Future<void> iSeeNoErrorMessage(WidgetTester tester) async {
  throw UnimplementedError('I see no error message');
}

import 'package:flutter_test/flutter_test.dart';

/// Usage: I see the message {'This format is not supported'}
Future<void> iSeeTheMessage(WidgetTester tester, String param1) async {
  throw UnimplementedError('I see the message {This format is not supported}');
}

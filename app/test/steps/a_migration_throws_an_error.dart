import 'package:flutter_test/flutter_test.dart';

/// Usage: a migration throws an error
Future<void> aMigrationThrowsAnError(WidgetTester tester) async {
  throw UnimplementedError();
}

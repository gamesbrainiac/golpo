import 'package:flutter_test/flutter_test.dart';

/// Usage: a file error occurs
Future<void> aFileErrorOccurs(WidgetTester tester) async {
  throw UnimplementedError();
}

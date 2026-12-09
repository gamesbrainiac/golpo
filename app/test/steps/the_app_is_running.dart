import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/main.dart';

/// Usage: the app is running
Future<void> theAppIsRunning(WidgetTester tester) async {
  await tester.pumpWidget(const MyApp());
}

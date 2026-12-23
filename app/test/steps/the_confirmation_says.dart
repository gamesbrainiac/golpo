import 'package:flutter_test/flutter_test.dart';

/// Usage: the confirmation says {'3 downloads from this plugin are in progress and will be cancelled.'}
Future<void> theConfirmationSays(WidgetTester tester, String param1) async {
  expect(find.text(param1), findsOneWidget);
}

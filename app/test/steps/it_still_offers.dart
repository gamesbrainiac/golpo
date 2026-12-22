import 'package:flutter_test/flutter_test.dart';

/// Usage: it still offers {'Choose a file'}
Future<void> itStillOffers(WidgetTester tester, String param1) async {
  expect(find.text(param1), findsWidgets);
}

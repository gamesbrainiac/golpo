import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: the book screen enters {'Preparing download'}
Future<void> theBookScreenEnters(WidgetTester tester, String param1) async {
  await tapBookButton(tester, 'Download');
  expect(find.text(param1), findsOneWidget);
}

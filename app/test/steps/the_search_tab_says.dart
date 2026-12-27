import 'package:flutter_test/flutter_test.dart';

/// Usage: the Search tab says {'Search looks in your library. Add a plugin to search catalogues too.'}
Future<void> theSearchTabSays(WidgetTester tester, String param1) async {
  expect(find.text(param1), findsOneWidget);
}

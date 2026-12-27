import 'package:flutter_test/flutter_test.dart';

/// Usage: a screen reader reads {'Search looks in your library. Add a plugin to search catalogues too.'}
Future<void> aScreenReaderReads(WidgetTester tester, String param1) async {
  expect(find.bySemanticsLabel(param1), findsOneWidget);
}

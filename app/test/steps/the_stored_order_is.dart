import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';

/// Usage: the stored order is {'Ulysses, Anna, Dune, Emma'}
Future<void> theStoredOrderIs(WidgetTester tester, String param1) async {
  final items = await testLibrary.repository.listChildren(null);
  expect([for (final i in items) i.title], param1.split(', '));
}

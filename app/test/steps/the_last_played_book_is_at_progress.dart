import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';

/// Usage: the last played book is {'Dune'} at {42}% progress
Future<void> theLastPlayedBookIsAtProgress(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  await testLibrary.addBook(param1, percent: param2.round());
  await testLibrary.markPlayed(param1);
}

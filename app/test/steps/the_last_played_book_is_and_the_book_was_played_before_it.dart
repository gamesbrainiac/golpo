import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';

/// Usage: the last played book is {'Dune'} and the book {'Emma'} was played before it
Future<void> theLastPlayedBookIsAndTheBookWasPlayedBeforeIt(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await testLibrary.addBook(param2, percent: 10);
  await testLibrary.markPlayed(param2);
  await testLibrary.addBook(param1, percent: 42);
  await testLibrary.markPlayed(param1);
}

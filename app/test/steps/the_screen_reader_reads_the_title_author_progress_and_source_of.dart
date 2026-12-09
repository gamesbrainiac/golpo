import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';
import '../support/library_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the screen reader reads the title, author, progress and source of {'Dune'}
Future<void> theScreenReaderReadsTheTitleAuthorProgressAndSourceOf(
  WidgetTester tester,
  String param1,
) async {
  final seeded = testLibrary.seeded[param1]!;
  final label = tester.getSemantics(bookRowFinder(param1)).label;
  expect(label, contains(param1));
  expect(label, contains(seeded.author!));
  expect(label, contains('${seeded.percent} percent played'));
  expect(label, contains(seeded.source!));
  screenReaderHandle?.dispose();
  screenReaderHandle = null;
}

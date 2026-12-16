import 'package:flutter_test/flutter_test.dart';

import '../support/linked_relocate_harness.dart';

/// Usage: the user chooses {'Find the file'} for {'Dune'} and picks the file at its new place
///
/// The file moved: a new document with the same name and size, covered by a
/// grant the picker took.
Future<void> theUserChoosesForAndPicksTheFileAtItsNewPlace(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(param1, 'Find the file');
  testDocuments
    ..addDocument(newLinkedUri, displayName: 'dune.m4b', sizeBytes: 1000)
    ..seedGrant(newLinkedUri);
  await chooseLocateLinked(tester, param2, [newLinkedUri]);
}

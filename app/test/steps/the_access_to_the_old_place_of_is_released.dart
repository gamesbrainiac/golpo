import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';
import '../support/linked_relocate_harness.dart';

/// Usage: the access to the old place of {'Dune'} is released
Future<void> theAccessToTheOldPlaceOfIsReleased(
  WidgetTester tester,
  String param1,
) async {
  final grants = [for (final g in await testDocuments.persistedGrants()) g.uri];
  expect(grants, isNot(contains(oldLinkedUri)));
  expect(grants, contains(newLinkedUri));
  expect(await testLibrary.repository.referencedGrantUris(), {newLinkedUri});
  expect(await testLibrary.repository.pendingGrantReleases(), isEmpty);
}

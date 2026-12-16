import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';

import '../support/linked_relocate_harness.dart';
import '../support/relocate_harness.dart';

/// Usage: the user picks the file for {'Dune'} and its access grant is still being checked
///
/// "Find the file" on the row; the picker closes with the file at its new
/// place and the grant check is held open.
Future<void> theUserPicksTheFileForAndItsAccessGrantIsStillBeingChecked(
  WidgetTester tester,
  String title,
) async {
  testDocuments
    ..addDocument(newLinkedUri, displayName: 'dune.m4b', sizeBytes: 1000)
    ..seedGrant(newLinkedUri);
  linkedPicker
    ..holdGrants = Completer<void>()
    ..nextDocuments = [newLinkedUri];
  await openRowActions(tester, title);
  await tester.tap(find.byKey(rowLocateKey));
  // Not pumpAndSettle: the "Getting ready" bar animates.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

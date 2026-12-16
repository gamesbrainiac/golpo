import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_widgets.dart';

import '../support/import_harness.dart';

/// Usage: {2} files are picked and their access grants are still being checked
///
/// The picker closes with that many documents to link; the grant check of
/// the gateway is held open and the importer is scripted, so nothing reads a
/// file. Listens to what is announced.
Future<void> filesArePickedAndTheirAccessGrantsAreStillBeingChecked(
  WidgetTester tester,
  num count,
) async {
  final rig = importRig();
  final names = [for (var i = 1; i <= count; i++) 'chapter-$i.mp3'];
  final held = HeldImporter();
  rig.scripted = held;
  bddBatch = BddBatch(held, names);
  addTearDown(() => bddBatch = null);
  bddAnnounced = captureAnnouncements(tester);
  addTearDown(() => bddAnnounced = null);
  for (final name in names) {
    rig.documents
      ..addDocument('content://docs/$name', displayName: name)
      ..seedGrant('content://docs/$name');
  }
  rig.picker.holdGrants = Completer<void>();

  await tester.tap(find.byKey(importAddButtonKey));
  await tester.pump();
  await chooseFiles(tester);
  rig.picker.nextLinked = names;
  rig.picker.choose(const []);
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  expect(rig.picker.pickedCalls, 1);
}

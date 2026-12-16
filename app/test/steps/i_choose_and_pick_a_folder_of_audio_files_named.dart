import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:path/path.dart' as p;

import '../support/import_harness.dart';

/// Usage: I choose {'Folder'} and pick a folder of audio files named {'Dune'}
///
/// The folder holds two real audio fixtures; the import links or copies it as
/// one book named after the folder.
Future<void> iChooseAndPickAFolderOfAudioFilesNamed(
  WidgetTester tester,
  String choice,
  String name,
) async {
  expect(choice, 'Folder');
  final folder = Directory(p.join(tempDir('golpo-folder-').path, name))
    ..createSync();
  for (final (i, fixture) in ['albumartist-only.mp3', 'untagged.mp3'].indexed) {
    File(fixturePath(fixture))
        .copySync(p.join(folder.path, 'Part ${i + 1}.mp3'));
  }
  await tester.tap(find.byKey(importChooseFolderKey));
  await tester.pumpAndSettle();
  final picker = importRig().picker;
  expect(picker.isFolderOpen, isTrue, reason: 'the folder picker is not open');
  await runImport(tester, () async => picker.chooseFolder(folder.path));
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/import_harness.dart';

/// Usage: I pick the file {'story.mp3'} in the file picker
///
/// The open picker answers with a real audio file of that name: the tagged
/// fixture `app/test/fixtures/<name>` when there is one (`story.m4b`, titled
/// "story"), else the untagged mp3 fixture.
Future<void> iPickTheFileInTheFilePicker(
  WidgetTester tester,
  String fileName,
) async {
  await chooseFiles(tester);
  final picker = importRig().picker;
  expect(picker.isOpen, isTrue, reason: 'the file picker is not open');
  final tagged = File(
    p.join(Directory.current.path, 'test', 'fixtures', fileName),
  ).existsSync();
  await runImport(
    tester,
    () async => picker.choose([(tagged ? fileName : 'untagged.mp3', fileName)]),
  );
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../features/player/text/reader_fixtures.dart';
import '../support/chrome_harness.dart';
import '../support/reader_a11y_harness.dart';

/// Usage: the Text tab shows an image without alternative text as the 2nd image
Future<void> theTextTabShowsAnImageWithoutAlternativeTextAsThe2ndImage(
  WidgetTester tester,
) async {
  final dir = Directory.systemTemp.createTempSync('golpo-a11y-steps');
  addTearDown(() => dir.deleteSync(recursive: true));
  Directory('${dir.path}/img').createSync();
  for (final f in ['a', 'b']) {
    File('${dir.path}/img/$f.png').writeAsBytesSync(onePixelPng);
  }
  final rig = ChromeRig(
    FakeReaderSource(imageBook(), imageDirectory: dir.path),
  );
  chromeScenario.rig = rig;
  await rig.pump(tester);
}

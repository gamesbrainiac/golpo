import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';

/// Usage: {'Play on'} lists each with icon, name and kind and marks the current one
Future<void> listsEachWithIconNameAndKindAndMarksTheCurrentOne(
  WidgetTester tester,
  String param1,
) async {
  expect(find.text(param1), findsOneWidget);
  expectRow('This phone', OutputKind.phoneSpeaker, current: true);
  expectRow('AirPods', OutputKind.bluetooth, current: false);
  expectRow('Kitchen', OutputKind.cast, current: false);
  expect(find.byKey(playOnCurrentKey), findsOneWidget);
}

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../support/play_on_harness.dart';

/// Usage: the {'Play on'} picker lists the other outputs and shows no Cast entries or error dialog
Future<void> thePickerListsTheOtherOutputsAndShowsNoCastEntriesOrErrorDialog(
  WidgetTester tester,
  String param1,
) async {
  await openPlayOnPicker(tester);
  expect(find.text(param1), findsOneWidget);
  expectRow('This phone', OutputKind.phoneSpeaker, current: true);
  expectRow('AirPods', OutputKind.bluetooth, current: false);
  expectNoCastEntriesOrErrors(tester);
  expect(find.byKey(playOnMessageKey), findsNothing);
}

import 'package:flutter_test/flutter_test.dart';

import '../support/delete_checks.dart';

/// Usage: the confirmation says {'Dune'} is removed from Golpo only and the audio file stays on the device
Future<void>
theConfirmationSaysIsRemovedFromGolpoOnlyAndTheAudioFileStaysOnTheDevice(
  WidgetTester tester,
  String param1,
) async {
  final text = confirmationText(tester);
  expect(
    text,
    contains(
      'This removes "$param1" from Golpo. The audio file stays on your device.',
    ),
  );
  expect(text, isNot(contains('deletes its audio files')));
}

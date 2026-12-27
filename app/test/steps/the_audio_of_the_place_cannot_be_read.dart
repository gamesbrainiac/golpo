import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the audio of the place cannot be read
Future<void> theAudioOfThePlaceCannotBeRead(WidgetTester tester) async {
  final tab = await openListeningTab(tester);
  tab.recogniser.answer = (_) => const SpeechWindowFailed(
    SpeechWindowFailure.audioUnreadable,
    cause: 'open-audio 1685348671',
  );
  await tab.tapText(tester, findMyPlaceLabel);
}

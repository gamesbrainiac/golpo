@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/hearing/word_recogniser_provider.dart';
import 'package:golpo_core/golpo_core.dart';

void main() {
  test('the app gets the recogniser, or the word that there is none', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final recogniser = container.read(wordRecogniserProvider);
    // With and without the library (packages/golpo_speech/hook): never a crash, always a typed failure.
    await expectLater(
      recogniser.open(
        const SpeechDataFiles(recogniser: '/none', voiceDetector: '/none'),
      ),
      throwsA(
        isA<HearingFailure>().having(
          (e) => e.kind,
          'kind',
          recogniser.isSupported
              ? HearingFailureKind.dataMissing
              : HearingFailureKind.unsupported,
        ),
      ),
    );
  });
}

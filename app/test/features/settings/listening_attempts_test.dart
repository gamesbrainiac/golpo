@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';
import 'package:golpo/features/settings/listening_attempts_screen.dart';
import 'package:golpo/features/settings/listening_attempts_text.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/features/settings/listening_section.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/listening_attempts_harness.dart';
import '../../support/listening_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/real_font_harness.dart';
import '../../support/shell_harness.dart';

final _facts = SpeechAudioFacts(
  kind: 'mp4',
  codec: 'aac',
  sampleRate: 44100,
  channels: 2,
  read: const Duration(seconds: 15),
  megabytes: 450,
  minutes: 620,
  opened: const Duration(milliseconds: 210),
  waited: const Duration(milliseconds: 400),
  cut: const Duration(milliseconds: 260),
  recognised: const Duration(milliseconds: 480),
);

/// An attempt at a fixed local time, so that a picture of it does not change.
ListeningAttempt _attempt({
  ListeningAttemptResult result = ListeningAttemptResult.notAvailable,
  ListeningProblem? problem,
  ListeningDoubt? doubt,
  List<ListeningFault> faults = const [],
  ListeningTrigger trigger = ListeningTrigger.request,
  int? words,
}) => ListeningAttempt(
  at: DateTime(2026, 12, 27, 21, 4, 5),
  trigger: trigger,
  result: result,
  problem: problem,
  doubt: doubt,
  faults: faults,
  system: 'SpeechTranscriber',
  audio: _facts,
  words: words,
  confidence: words == null ? null : 0.62,
  agreeing: words == null ? null : 9,
  window: const Duration(seconds: 15),
  took: const Duration(milliseconds: 840),
);

final _unreadable = _attempt(
  problem: ListeningProblem.audioUnreadable,
  faults: [
    ListeningFault('open-audio 1685348671', system: 'SpeechTranscriber'),
  ],
);

final _notSure = _attempt(
  result: ListeningAttemptResult.notSure,
  doubt: ListeningDoubt.tooLittleAgreement,
  trigger: ListeningTrigger.pause,
  words: 34,
);

void main() {
  setUpAll(useRealFonts);

  test('each cause has its own message, and says what helps', () {
    final texts = [
      for (final problem in ListeningProblem.values)
        listeningProblemText(problem),
    ];
    expect(texts.toSet(), hasLength(ListeningProblem.values.length));
    for (final (problem, help) in [
      (ListeningProblem.audioUnreadable, 'Another place or a new copy'),
      (ListeningProblem.recognitionFailed, 'Try again'),
      (ListeningProblem.textUnsearchable, 'Opening it again'),
    ]) {
      expect(listeningProblemText(problem), contains(help));
    }
  });

  test('each reason has its own words in the list', () {
    final said = {
      for (final problem in ListeningProblem.values)
        attemptLines(_attempt(problem: problem)).first,
      for (final doubt in ListeningDoubt.values)
        attemptLines(_attempt(doubt: doubt)).first,
    };
    expect(
      said,
      hasLength(ListeningProblem.values.length + ListeningDoubt.values.length),
    );
  });

  test('the copied text', () {
    expect(
      attemptsCopyText([_unreadable, _notSure], app: testAppInfo, system: 'OS'),
      '''
Golpo 1.2.3 (45), OS

2026-12-27 21:04:05, asked for: Did not work
Reason: the audio file could not be read
Cause: open-audio 1685348671 (SpeechTranscriber)
Recogniser: SpeechTranscriber
Audio: mp4, aac, 44100 Hz, 2 channels, 15.0 s read
File: about 450 MB, about 620 min
Wanted: 15.0 s. Took: 0.8 s.
Steps: 0.4 s waiting for a cancelled attempt, 0.2 s to open, 0.3 s to cut, 0.5 s to recognise

2026-12-27 21:04:05, by itself after a pause: Not sure
Reason: a place is similar, but too many words differ
Heard: 34 words, 9 agree with the text, confidence 62 %
Recogniser: SpeechTranscriber
Audio: mp4, aac, 44100 Hz, 2 channels, 15.0 s read
File: about 450 MB, about 620 min
Wanted: 15.0 s. Took: 0.8 s.
Steps: 0.4 s waiting for a cancelled attempt, 0.2 s to open, 0.3 s to cut, 0.5 s to recognise''',
    );
  });

  testWidgets('the entry is there with the switch, and empty at first', (
    tester,
  ) async {
    await openListeningSettings(tester);
    expect(find.byKey(listeningAttemptsRowKey), findsNothing);
    await tapListeningSwitch(tester);
    await openListeningAttempts(tester);
    expect(find.text(listeningAttemptsSentence), findsOneWidget);
    expect(find.text(listeningAttemptsEmpty), findsOneWidget);
    expect(find.byKey(listeningAttemptsCopyKey), findsNothing);
    await tester.tap(find.byKey(listeningAttemptsBackKey));
    await tester.pumpAndSettle();
    expect(find.byKey(listeningSwitchKey), findsOneWidget);
  });

  testWidgets('copies what a real run left, without the book', (tester) async {
    await failOneRecognition(
      tester,
      answer: SpeechWindowWords(
        [for (var i = 0; i < 12; i++) RecognisedWord('secretword$i')],
        system: 'SpeechTranscriber',
        audio: _facts,
      ),
    );
    // After the app is pumped: its harness answers this channel too.
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await openListeningAttempts(tester);
    expect(find.text('Not sure'), findsOneWidget);
    await tester.tap(find.byKey(listeningAttemptsCopyKey));
    await tester.pumpAndSettle();
    expect(find.text(listeningAttemptsCopied), findsOneWidget);
    expect(copied, startsWith('Golpo 1.2.3 (45), '));
    expect(copied, contains('Heard: 12 words, 9 agree with the text'));
    for (final secret in attemptSecrets) {
      expect(copied, isNot(contains(secret)));
      expect(find.textContaining(secret), findsNothing);
    }
  });

  testWidgets('a new attempt shows at once; the switch forgets all', (
    tester,
  ) async {
    await failOneRecognition(tester);
    final log = appContainer(tester).read(listeningAttemptLogProvider);
    await openListeningAttempts(tester);
    expect(find.text('Did not work'), findsOneWidget);
    log.add(_notSure);
    await tester.pumpAndSettle();
    expect(find.text('Not sure'), findsOneWidget);
    await tester.tap(find.byKey(listeningAttemptsBackKey));
    await tester.pumpAndSettle();
    // The page is still scrolled to the entry.
    await tester.ensureVisible(find.byKey(listeningSwitchKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(listeningSwitchKey));
    await tester.pumpAndSettle();
    expect(log.attempts, isEmpty);
    expect(find.byKey(listeningAttemptsRowKey), findsNothing);
  });

  testWidgets('screen reader: one node an attempt, and named buttons', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await openListeningSettings(tester);
    await tapListeningSwitch(tester);
    expect(
      tester.getSemantics(find.byKey(listeningAttemptsRowKey)).label,
      listeningAttemptsLabel,
    );
    await openListeningAttempts(tester);
    appContainer(tester).read(listeningAttemptLogProvider).add(_unreadable);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(listeningAttemptsCopySpoken), findsOneWidget);
    final node = tester.getSemantics(find.text('Did not work'));
    expect(node.label, contains('open-audio 1685348671'));
    expect(node.label, contains('2026-12-27 21:04:05, asked for'));
    handle.dispose();
  });

  testWidgets('keyboard: the entry, Copy and Back can be reached', (
    tester,
  ) async {
    await openListeningSettings(tester);
    await tapListeningSwitch(tester);
    Focus.of(
      tester.element(
        find.descendant(
          of: find.byKey(listeningAttemptsRowKey),
          matching: find.byType(Row),
        ),
      ),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    appContainer(tester).read(listeningAttemptLogProvider).add(_unreadable);
    await tester.pumpAndSettle();
    final reached = <Key>{};
    for (var i = 0; i < 12; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus?.context;
      focused?.visitAncestorElements((element) {
        final key = element.widget.key;
        if (key == listeningAttemptsCopyKey ||
            key == listeningAttemptsBackKey) {
          reached.add(key!);
        }
        return true;
      });
    }
    expect(reached, {listeningAttemptsCopyKey, listeningAttemptsBackKey});
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets(
      'Last attempts ${brightness.name}, 320 points at 200%',
      tags: ['golden'],
      (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        useDevice(tester, phone, size: const Size(320, 2000), textScale: 2);
        await openListeningSettings(tester);
        await tapListeningSwitch(tester);
        await openListeningAttempts(tester);
        appContainer(tester).read(listeningAttemptLogProvider)
          ..add(_unreadable)
          ..add(_notSure);
        await tester.pumpAndSettle();
        for (final key in [
          listeningAttemptsBackKey,
          listeningAttemptsCopyKey,
        ]) {
          final size = tester.getSize(find.byKey(key));
          expect(size.height, greaterThanOrEqualTo(48));
          expect(tester.getRect(find.byKey(key)).right, lessThan(320));
        }
        await expectLater(
          find.byType(Scaffold).first,
          matchesGoldenFile(
            'goldens/listening_attempts_${brightness.name}.png',
          ),
        );
      },
    );
  }
}

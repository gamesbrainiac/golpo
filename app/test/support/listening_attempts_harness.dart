import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/widgets.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_attempts_screen.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo_core/golpo_core.dart';

import 'library_harness.dart';
import 'listening_harness.dart';
import 'paragraph_actions_harness.dart' show driven;
import 'player_ui_harness.dart';
import 'shell_harness.dart';

/// What no list of attempts may show: the book, its file, its chapter and the
/// words that were heard.
const attemptSecrets = [
  'Hidden Title',
  'hidden-file',
  '.m4b',
  '/books',
  'Hidden Chapter',
  'secretword',
];

/// Turns the switch on and asks the listening service for the place in a book:
/// the recognition answers [answer] each time, by default a failure with a
/// technical cause.
Future<void> failOneRecognition(
  WidgetTester tester, {
  SpeechWindowResult answer = const SpeechWindowFailed(
    SpeechWindowFailure.failed,
    cause: 'SFSpeechErrorDomain 1',
    system: 'SpeechTranscriber',
  ),
}) async {
  showListeningSwitch();
  if (!golpoAppPumped) {
    await openListeningSettings(tester);
    await tapListeningSwitch(tester);
  }
  final container = appContainer(tester);
  testRecogniser.answer = (_) => answer;
  // Pumps between the steps: the database under the app needs the frames.
  await driven(tester, () async {
    final book = await testLibrary.addBook('Hidden Title');
    final db = testLibrary.db;
    await db
        .into(db.companionTexts)
        .insert(
          CompanionTextsCompanion.insert(
            id: 'text-${book.id}',
            bookId: Value(book.id),
            format: 'epub',
            title: 'Hidden Title',
            sourceKind: 'device',
            size: 1,
            sha256: 'x${book.id}',
            convertedVersion: 1,
            importedAt: DateTime.utc(2026),
          ),
        );
    const length = Duration(minutes: 20);
    final service = ListeningService(
      bookId: book.id,
      recogniser: testRecogniser,
      database: db,
      sleepTimer: () => SleepTimerState.idle,
      attempts: container.read(listeningAttemptLogProvider),
    );
    service
      ..enabled = true
      ..textChanged(
        ListeningText(
          textId: 'text-${book.id}',
          language: 'en',
          index: WordIndex(
            converterVersion: 1,
            chapters: [
              ChapterWordIndex(
                id: 'Hidden Chapter',
                totalWords: 3000,
                matter: MatterPlacement.body,
                blockStarts: Int32List.fromList([0]),
              ),
            ],
          ),
          matches: const FollowMatches([0]),
          search: (_, _, _) async => const ListeningUnsure(
            ListeningUnsureReason.tooLittleAgreement,
            agreeing: 9,
          ),
        ),
      )
      ..playbackChanged(
        PlaybackState(
          status: PlaybackStatus.paused,
          bookId: book.id,
          book: PlayableBook(
            id: book.id,
            title: 'Hidden Title',
            files: const [
              PlayableFile(
                index: 0,
                location: '/books/hidden-file.m4b',
                duration: length,
              ),
            ],
          ),
          timeline: BookTimeline(
            fileDurations: const [length],
            chapters: const [
              PlayableChapter(
                index: 0,
                title: 'Hidden Chapter',
                start: Duration.zero,
                end: length,
              ),
            ],
          ),
          position: const Duration(minutes: 5),
          availability: FileAvailability(1, const {0}),
        ),
      )
      ..textShown = true;
    await service.settled;
    // Opening the text listened too: only what was asked for stays.
    container.read(listeningAttemptLogProvider).clear();
    await service.findMyPlace();
    await service.dispose();
  });
  await tester.pumpAndSettle();
}

/// Settings > Last attempts.
Future<void> openListeningAttempts(WidgetTester tester) async {
  await openListeningSettings(tester);
  await tester.scrollUntilVisible(
    find.byKey(listeningAttemptsRowKey),
    100,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(find.byKey(listeningAttemptsRowKey));
  await tester.pumpAndSettle();
}

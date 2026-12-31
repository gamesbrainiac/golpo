// A running summary over the app's real companion texts, listening history and
// library (add-book-summaries task 3.5): it stops when the text of the book is
// unlinked and when the book is deleted. Only the AI server is an object.
@Timeout(Duration(seconds: 60))
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/recap/recap_jobs.dart';
import 'package:golpo/features/player/recap/recap_reading.dart';
import 'package:golpo/features/settings/ai_server/ai_server_connection.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/ai_server_harness.dart';
import '../../../support/companion_text_wiring_rig.dart';
import '../../../support/recap_harness.dart';

const _halfMs = 1800000;

void main() {
  for (final (name, remove) in [
    (
      'its text is unlinked',
      (CompanionWiringRig rig, String id) =>
          rig.card.unlink(id, UnlinkChoice.keepFile) as Future<Object?>,
    ),
    (
      'the book is deleted',
      (CompanionWiringRig rig, String id) =>
          rig.deleteBook(id) as Future<Object?>,
    ),
  ]) {
    testWidgets('a running job stops when $name', (tester) async {
      final world = recapWorld;
      // Never answered: only the removal can end the request.
      world.reply = (_) => Completer<String>().future;
      final rig = (await tester.runAsync(CompanionWiringRig.start))!;
      addTearDown(() => tester.runAsync(rig.close));

      final id = (await tester.runAsync(() async {
        await rig.launch(
          overrides: [
            aiServerSecureStoreProvider.overrideWithValue(world.secure),
            localNetworkAccessProvider.overrideWithValue(world.network),
            aiServerResolverProvider.overrideWithValue(FakeNames({})),
            aiServerConnectorProvider.overrideWithValue((_, _) => world),
          ],
        );
        await seedAiServer(world.secure);
        await AiServerRecord(DriftSettingsStore(await rig.database)).markKept();
        final library = await rig.container.read(
          libraryRepositoryProvider.future,
        );
        final book = await library.createBook(
          const NewBook(
            title: wiringEpubTitle,
            files: [
              NewBookFile(relativePath: 'a.mp3', durationMs: 2 * _halfMs),
            ],
            chapters: [
              NewBookChapter(title: 'Chapter One', startMs: 0, endMs: _halfMs),
              NewBookChapter(
                title: 'Chapter Two',
                startMs: _halfMs,
                endMs: 2 * _halfMs,
              ),
            ],
          ),
        );
        await addThroughCard(rig, book.id);
        final progress = await rig.container.read(progressStoreProvider.future);
        await progress.setPosition(
          book.id,
          _halfMs,
          played: const [PlayedSpan(0, _halfMs)],
        );
        await progress.flush();
        return book.id;
      }))!;

      late BuildContext page;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: rig.container,
          child: MaterialApp(
            home: Builder(
              builder: (context) {
                page = context;
                return const SizedBox();
              },
            ),
          ),
        ),
      );

      Future<void> until(bool Function() ready) async {
        for (var i = 0; i < 200 && !ready(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(ready(), isTrue);
      }

      final subject = SummarySubject.chapter(0);
      RecapWork? work() => rig.container.read(recapJobsProvider)[(id, subject)];
      unawaited(
        rig.container
            .read(recapJobsProvider.notifier)
            .ask(page, id, subject, isShown: () => true),
      );
      await until(() => world.asked.isNotEmpty);
      expect(world.asked.single.text, contains('Golpo wiring tests'));
      expect(work(), isA<RecapRunning>());

      await tester.runAsync(() => remove(rig, id));
      await until(() => work() is! RecapRunning);
      expect((work() as RecapEnded?)?.why, isA<SummaryStopped>());
      expect(world.asked, hasLength(1));
      final stored = await tester.runAsync(
        () async => SummaryStore(await rig.database).all(id),
      );
      expect(stored, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a summary is read in the language of the text, or of the app', (
    tester,
  ) async {
    final rig = (await tester.runAsync(CompanionWiringRig.start))!;
    addTearDown(() => tester.runAsync(rig.close));
    await tester.runAsync(() async {
      await rig.launch(
        overrides: [listeningLanguageProvider.overrideWithValue('de-AT')],
      );
      final library = await rig.container.read(
        libraryRepositoryProvider.future,
      );
      final book = await library.createBook(
        const NewBook(
          title: wiringEpubTitle,
          files: [NewBookFile(relativePath: 'a.mp3', durationMs: _halfMs)],
        ),
      );
      await addThroughCard(rig, book.id);
      final languageOf = rig.container.read(recapLanguageProvider);
      for (final (raw, language) in [
        ('fr', 'fr'),
        ('en_US', 'en-US'),
        ('und', 'de-AT'),
        ('', 'de-AT'),
        ('English', 'de-AT'),
        (null, 'de-AT'),
      ]) {
        await (await rig.database).customStatement(
          'UPDATE companion_texts SET language = ?',
          [raw],
        );
        expect(await languageOf(book.id), language, reason: '$raw');
      }
    });
  });
}

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart' show Brightness;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/delete_book.dart';
import 'package:golpo/features/library/open_book.dart';
import 'package:golpo/features/library/widgets/continue_card.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;
import 'package:golpo_core/library/testing.dart';

import '../../support/device_fixtures.dart';
import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/shell_harness.dart';

Future<void> _pump(WidgetTester tester) => pumpGolpoApp(
  tester,
  overrides: [bookLauncherProvider.overrideWithValue(testLauncher)],
);

Finder _inCard(Finder matching) =>
    find.descendant(of: find.byKey(continueCardKey), matching: matching);

Future<LibraryBook> _played(
  String title, {
  int? percent,
  bool finished = false,
}) async {
  final book = await testLibrary.addBook(
    title,
    author: 'Author of $title',
    percent: percent,
    finished: finished,
  );
  await testLibrary.markPlayed(title);
  return book;
}

void main() {
  group('which book', () {
    testWidgets('shows the last played book with progress and time left', (
      tester,
    ) async {
      await _played('Emma', percent: 10);
      await _played('Dune', percent: 42);
      await _pump(tester);

      expect(find.byKey(continueCardKey), findsOneWidget);
      expect(_inCard(find.text('Dune')), findsOneWidget);
      expect(_inCard(find.text('Emma')), findsNothing);
      expect(_inCard(find.text('Author of Dune')), findsOneWidget);
      expect(_inCard(find.text('42%')), findsOneWidget);
      // 58 percent of the hour is left, rounded up to the minute.
      expect(_inCard(find.text('35 min left')), findsOneWidget);
      expect(find.byKey(continueResumeKey), findsOneWidget);
    });

    testWidgets('is hidden when nothing was played', (tester) async {
      await testLibrary.addBook('Dune', percent: 42);
      await _pump(tester);
      expect(find.byKey(continueCardKey), findsNothing);
    });

    testWidgets('is hidden in an empty library', (tester) async {
      await _pump(tester);
      expect(find.byKey(continueCardKey), findsNothing);
    });

    testWidgets('is hidden when the only played book is finished', (
      tester,
    ) async {
      await _played('Dune', percent: 100, finished: true);
      await _pump(tester);
      expect(find.byKey(continueCardKey), findsNothing);
    });

    testWidgets('falls back to the next played book when the last one '
        'is finished', (tester) async {
      await _played('Emma', percent: 10);
      await _played('Dune', percent: 42);
      await testLibrary.progress.markFinished(testLibrary.bookIds['Dune']!);
      await _pump(tester);

      expect(_inCard(find.text('Emma')), findsOneWidget);
      expect(_inCard(find.text('Dune')), findsNothing);
    });

    testWidgets('follows a book being played and finished while open', (
      tester,
    ) async {
      await _played('Emma', percent: 10);
      await _pump(tester);
      expect(_inCard(find.text('Emma')), findsOneWidget);

      await _played('Dune', percent: 42);
      await tester.pumpAndSettle();
      expect(_inCard(find.text('Dune')), findsOneWidget);

      await testLibrary.progress.markFinished(testLibrary.bookIds['Dune']!);
      await testLibrary.progress.markFinished(testLibrary.bookIds['Emma']!);
      await tester.pumpAndSettle();
      expect(find.byKey(continueCardKey), findsNothing);
    });

    testWidgets('updates when the progress of the book changes', (
      tester,
    ) async {
      await _played('Dune', percent: 42);
      await _pump(tester);
      expect(_inCard(find.text('42%')), findsOneWidget);

      await testLibrary.progress.setPosition(
        testLibrary.bookIds['Dune']!,
        3600000 * 60 ~/ 100,
      );
      await testLibrary.progress.flush();
      await tester.pumpAndSettle();

      expect(_inCard(find.text('60%')), findsOneWidget);
      expect(_inCard(find.text('24 min left')), findsOneWidget);
    });

    testWidgets('is not shown inside a folder', (tester) async {
      final folder = await testLibrary.addFolder('Sci-fi');
      final dune = await testLibrary.addBook('Dune', parentId: folder.id);
      await testLibrary.progress.setPosition(dune.id, 1000);
      await testLibrary.markPlayed('Dune');
      await _pump(tester);
      expect(find.byKey(continueCardKey), findsOneWidget);

      await tester.tap(folderRowFinder('Sci-fi'));
      await tester.pumpAndSettle();
      expect(find.byKey(continueCardKey), findsNothing);
      expect(bookRowFinder('Dune'), findsOneWidget);
    });

    testWidgets('shows the initials of the title without a cover', (
      tester,
    ) async {
      await _played('Dune', percent: 42);
      await _pump(tester);
      expect(_inCard(find.text('D')), findsOneWidget);
    });
  });

  group('deleted books', () {
    testWidgets('the card moves to the next book when the last is deleted '
        'while the screen is open', (tester) async {
      await _played('Emma', percent: 10);
      final dune = await _played('Dune', percent: 42);
      await _pump(tester);
      expect(_inCard(find.text('Dune')), findsOneWidget);

      await appContainer(tester).read(deleteBookProvider)(dune.id);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(_inCard(find.text('Emma')), findsOneWidget);
      expect(_inCard(find.text('Dune')), findsNothing);
      expect(bookRowFinder('Dune'), findsNothing);
    });

    testWidgets('the card hides when the only played book is deleted', (
      tester,
    ) async {
      final dune = await _played('Dune', percent: 42);
      await testLibrary.addBook('Emma');
      await _pump(tester);
      expect(find.byKey(continueCardKey), findsOneWidget);

      await appContainer(tester).read(deleteBookProvider)(dune.id);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(continueCardKey), findsNothing);
      expect(bookRowFinder('Emma'), findsOneWidget);
    });

    testWidgets('a book deleted before the library opens is never shown', (
      tester,
    ) async {
      final dune = await _played('Dune', percent: 42);
      await testLibrary.repository.delete(dune.id);
      await _pump(tester);
      expect(find.byKey(continueCardKey), findsNothing);
    });
  });

  group('resume', () {
    testWidgets('asks the launcher once to resume that book and opens the '
        'player', (tester) async {
      await _played('Emma', percent: 10);
      final dune = await _played('Dune', percent: 42);
      await _pump(tester);

      await tester.tap(find.byKey(continueResumeKey));
      await tester.pumpAndSettle();

      expect(testLauncher.calls, [(BookLauncherCallKind.resume, dune.id)]);
      expect(find.byType(FullScreenPlayer), findsOneWidget);
    });

    testWidgets('a double tap resumes and opens the player once', (
      tester,
    ) async {
      final dune = await _played('Dune', percent: 42);
      await _pump(tester);

      await tester.tap(find.byKey(continueResumeKey));
      await tester.tap(find.byKey(continueResumeKey), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(testLauncher.resumed.toSet(), {dune.id});
      expect(find.byType(FullScreenPlayer), findsOneWidget);
    });

    testWidgets('a book whose files are missing shows the recovery and '
        'does not open', (tester) async {
      await _played('Dune', percent: 42);
      testPlayer.missingFiles.add('a.mp3');
      await _pump(tester);

      expect(_inCard(find.text('File missing')), findsOneWidget);
      expect(_inCard(find.text('42%')), findsNothing);

      await tester.tap(find.byKey(continueResumeKey));
      await tester.pumpAndSettle();

      expect(find.byKey(missingFileDialogKey), findsOneWidget);
      expect(testLauncher.calls, isEmpty);
      expect(find.byType(FullScreenPlayer), findsNothing);
    });

    testWidgets('a launcher that finds the files missing shows the recovery '
        'and does not open the player', (tester) async {
      final dune = await _played('Dune', percent: 42);
      testLauncher.results[dune.id] = BookLaunchResult.missingFiles;
      await _pump(tester);

      await tester.tap(find.byKey(continueResumeKey));
      await tester.pumpAndSettle();

      expect(testLauncher.resumed, [dune.id]);
      expect(find.byKey(missingFileDialogKey), findsOneWidget);
      expect(find.byType(FullScreenPlayer), findsNothing);
    });

    testWidgets('a book deleted meanwhile opens nothing', (tester) async {
      final dune = await _played('Dune', percent: 42);
      testLauncher.results[dune.id] = BookLaunchResult.notFound;
      await _pump(tester);

      await tester.tap(find.byKey(continueResumeKey));
      await tester.pumpAndSettle();

      expect(find.byType(FullScreenPlayer), findsNothing);
      expect(find.byKey(missingFileDialogKey), findsNothing);
    });

    testWidgets('with the real player it plays from the saved position and '
        'the mini player shows the book', (tester) async {
      await _played('Dune', percent: 25);
      await pumpGolpoApp(tester);

      await tester.tap(find.byKey(continueResumeKey));
      await settlePlayer(tester);
      await tester.pumpAndSettle();

      final state = appEngine(tester).state;
      expect(state.bookId, testLibrary.bookIds['Dune']);
      expect(state.status, PlaybackStatus.playing);
      expect(state.position, const Duration(minutes: 15));
      expect(find.byType(FullScreenPlayer), findsOneWidget);
    });
  });

  group('layout', () {
    for (final (name, model, landscape) in [
      ('phone', phone, false),
      ('phone landscape', phone, true),
      ('tablet landscape 1280 x 800', tablet, true),
      ('tablet portrait 800 x 1280', tablet, false),
    ]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('$name at text scale $scale', (tester) async {
          useDevice(
            tester,
            model,
            landscape: landscape,
            cutout: true,
            textScale: scale,
          );
          await _played(
            'A very long audiobook title that wraps over several lines',
            percent: 42,
          );
          await testLibrary.addBook('Emma');
          await _pump(tester);

          expect(find.byKey(continueCardKey), findsOneWidget);
          expect(find.byKey(continueResumeKey).hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull, reason: 'layout overflow');
          final card = tester.getRect(find.byKey(continueCardKey));
          final window = tester.view.physicalSize;
          expect(card.left, greaterThanOrEqualTo(0));
          expect(card.right, lessThanOrEqualTo(window.width));
          expect(card.width, lessThanOrEqualTo(continueCardMaxWidth));
          final resume = tester.getRect(find.byKey(continueResumeKey));
          expect(resume.size.shortestSide, greaterThanOrEqualTo(48));
          expect(card.contains(resume.center), isTrue);
        });
      }
    }

    testWidgets('a short window at 200 percent text scrolls the card '
        'instead of overflowing', (tester) async {
      useDevice(tester, phone, landscape: true, cutout: true, textScale: 2);
      await _played('A very long audiobook title that wraps', percent: 42);
      await _pump(tester);

      expect(tester.takeException(), isNull);
      final card = tester.getRect(find.byKey(continueCardKey));
      expect(card.height, lessThanOrEqualTo(tester.view.physicalSize.height));
    });

    for (final mode in ['light', 'dark']) {
      testWidgets('draws in the $mode theme', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = mode == 'dark'
            ? Brightness.dark
            : Brightness.light;
        await _played('Dune', percent: 42);
        await _pump(tester);
        expectAppTheme(tester, mode);
        expect(find.byKey(continueCardKey), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('semantics', () {
    testWidgets('the card is one label and the resume control its own', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _played('Dune', percent: 42);
      await _pump(tester);

      expect(
        find.bySemanticsLabel(
          'Continue listening: Dune, 42 percent played, 35 minutes left',
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Resume Dune'), findsOneWidget);
      // The texts inside the card are not announced a second time.
      expect(find.bySemanticsLabel('Dune'), findsNothing);
      expect(find.bySemanticsLabel('42%'), findsNothing);

      final resume = tester.getSemantics(find.byKey(continueResumeKey));
      expect(resume.label, 'Resume Dune');
      expect(resume.getSemanticsData().flagsCollection.isButton, isTrue);
      expect(resume.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(resume.rect.width, greaterThanOrEqualTo(48));
      expect(resume.rect.height, greaterThanOrEqualTo(48));
      handle.dispose();
    });

    testWidgets('a missing file is announced', (tester) async {
      final handle = tester.ensureSemantics();
      await _played('Dune', percent: 42);
      testPlayer.missingFiles.add('a.mp3');
      await _pump(tester);

      expect(
        find.bySemanticsLabel(
          'Continue listening: Dune, file missing, cannot be played',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  test('the formats of the time left', () {
    expect(shortDuration(Duration.zero), 'under 1 min');
    expect(shortDuration(const Duration(seconds: 20)), '1 min');
    expect(shortDuration(const Duration(minutes: 35)), '35 min');
    expect(shortDuration(const Duration(minutes: 34, seconds: 1)), '35 min');
    expect(shortDuration(const Duration(hours: 2)), '2 h');
    expect(shortDuration(const Duration(hours: 1, minutes: 5)), '1 h 5 min');
    expect(
      spokenShortDuration(const Duration(hours: 1, minutes: 5)),
      '1 hour 5 minutes',
    );
    expect(spokenShortDuration(const Duration(minutes: 1)), '1 minute');
    expect(spokenShortDuration(Duration.zero), 'under 1 minute');
  });
}

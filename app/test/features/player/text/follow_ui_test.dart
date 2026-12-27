// Follow mode in the Text tab (task 3.11): the indicator, automatic chapter
// moves, announcements, leaving and re-entering follow mode, the unmatched
// note, retargeting, goldens, and one case on the real composition.
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/chrome/listen_from_chapter.dart';
import 'package:golpo/features/player/text/chrome/passing_message.dart';
import 'package:golpo/features/player/text/chrome/reader_contents_sheet.dart';
import 'package:golpo/features/player/text/chrome/reader_screen_body.dart';
import 'package:golpo/features/player/text/follow_providers.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/companion_text_wiring_rig.dart';
import '../../../support/follow_harness.dart';

void main() {
  group('the indicator', () {
    testWidgets('says "Following the audio chapter, on" by icon, colour and '
        'tooltip', (tester) async {
      final handle = tester.ensureSemantics();
      final f = FollowRig();
      await f.pump(tester);
      await f.settle(tester);
      expect(followIndicatorText(tester), 'Following the audio chapter, on');
      expect(
        tester.getSize(find.byKey(followIndicatorKey)).height,
        greaterThanOrEqualTo(44),
      );
      final node = tester.getSemantics(find.byKey(followIndicatorKey));
      expect(node.label, 'Following the audio chapter, on');
      expect(node.flagsCollection.isToggled.name, 'isTrue');
      handle.dispose();
    });
  });

  group('following', () {
    testWidgets('the audio entering a chapter moves the reader there and '
        'announces it once, politely', (tester) async {
      final handle = tester.ensureSemantics();
      final f = FollowRig();
      await f.pump(tester);
      await f.settle(tester);
      expect(f.title(tester), 'Title 0');
      expect(f.rig.said, isEmpty, reason: 'opening is not a move');
      f.audio(3);
      await f.settle(tester);
      expect(f.title(tester), 'Title 3');
      expect(f.controller.location!.chapterIndex, 3);
      expect(f.controller.location!.blockIndex, 0);
      expect(f.rig.said, ['Chapter 4, Title 3']);
      await tester.pump(const Duration(seconds: 3));
      expect(f.rig.said, hasLength(1));
      expect(followIndicatorText(tester), 'Following the audio chapter, on');
      handle.dispose();
    });

    testWidgets('scrubbing across many chapters makes one move', (
      tester,
    ) async {
      final f = FollowRig();
      await f.pump(tester);
      await f.settle(tester);
      f.source.loads.clear();
      for (final c in [1, 2, 3, 4, 5]) {
        f.audio(c);
        await tester.pump(const Duration(milliseconds: 60));
      }
      await f.settle(tester);
      expect(f.title(tester), 'Title 5');
      expect(f.source.loads, isNot(contains(2)));
      expect(f.source.loads, isNot(contains(3)));
      expect(f.rig.said, ['Chapter 6, Title 5']);
    });

    testWidgets('matches changing under a following reader retarget it', (
      tester,
    ) async {
      final f = FollowRig();
      await f.pump(tester);
      await f.settle(tester);
      f.matches([4, 1, 2, 3, 4, 5]);
      await f.settle(tester);
      expect(f.title(tester), 'Title 4');
      expect(followIndicatorText(tester), 'Following the audio chapter, on');
    });
  });

  group('leaving follow mode', () {
    testWidgets('a finger drag turns following off and later audio changes '
        'do not move the text', (tester) async {
      final f = FollowRig();
      await f.pump(tester);
      await f.settle(tester);
      await f.userDrag(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(followIndicatorText(tester), 'Estimated position, off');
      final before = f.controller.location;
      f.audio(4);
      await f.settle(tester);
      expect(f.controller.location, before);
      expect(f.title(tester), 'Title 0');
      // Following ended by the scroll is said once (TXT-313); the later audio
      // changes say nothing.
      expect(f.rig.said, ['Estimated position, off']);
    });

    testWidgets('a mouse wheel counts as the user', (tester) async {
      final f = FollowRig();
      await f.pump(tester);
      await f.settle(tester);
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        pointer.hover(tester.getCenter(find.byType(CustomScrollView))),
      );
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 300)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(followIndicatorText(tester), 'Estimated position, off');
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a contents pick leaves follow mode and shows the chapter', (
      tester,
    ) async {
      final f = FollowRig();
      await f.pump(tester);
      await f.settle(tester);
      await f.rig.openContents(tester);
      await tester.tap(find.byKey(readerContentsRowKey(4)));
      await f.settle(tester);
      expect(f.title(tester), 'Title 4');
      expect(followIndicatorText(tester), 'Estimated position, off');
      f.audio(1);
      await f.settle(tester);
      expect(f.title(tester), 'Title 4');
    });

    testWidgets('tapping the indicator turns following on and moves to the '
        'audio chapter; tapping while following turns it off', (tester) async {
      final f = FollowRig();
      await f.pump(tester);
      await f.settle(tester);
      f.audio(2);
      await f.settle(tester);
      await tester.tap(find.byKey(followIndicatorKey));
      await f.settle(tester);
      expect(followIndicatorText(tester), 'Estimated position, off');
      await f.controller.jumpTo(const TextLocation(chapterIndex: 5));
      await f.settle(tester);
      expect(f.title(tester), 'Title 5');
      await tester.tap(find.byKey(followIndicatorKey));
      await f.settle(tester);
      expect(f.title(tester), 'Title 2');
      expect(followIndicatorText(tester), 'Following the audio chapter, on');
      await tester.tap(find.byKey(followIndicatorKey));
      await f.settle(tester);
      expect(f.title(tester), 'Title 2');
      expect(followIndicatorText(tester), 'Estimated position, off');
    });

    testWidgets('switching to Cover and back follows again', (tester) async {
      final f = FollowRig();
      await f.pump(tester);
      await f.settle(tester);
      await f.userDrag(tester);
      await f.controller.jumpTo(const TextLocation(chapterIndex: 5));
      await f.settle(tester);
      f.shownNotifier.value = false;
      await tester.pump();
      f.audio(2);
      await f.settle(tester);
      expect(f.title(tester), 'Title 5', reason: 'nothing moves while closed');
      f.shownNotifier.value = true;
      await f.settle(tester);
      expect(f.title(tester), 'Title 2');
      expect(followIndicatorText(tester), 'Following the audio chapter, on');
    });
  });

  group('the saved position', () {
    testWidgets('records that it was saved while free', (tester) async {
      final f = FollowRig();
      await f.pump(tester);
      await f.settle(tester);
      f.rig.positions.freeWrites.clear();
      await f.userDrag(tester);
      await f.settle(tester);
      expect(f.rig.positions.freeMark, isTrue);
      await tester.tap(find.byKey(followIndicatorKey));
      await f.settle(tester);
      expect(f.rig.positions.freeMark, isFalse);
    });

    testWidgets('a position saved while free in the playing chapter wins on '
        'the first open', (tester) async {
      final f = FollowRig();
      f.rig.positions
        ..freeMark = true
        ..restoredAt = const TextLocation(chapterIndex: 0, blockIndex: 7);
      await f.pump(tester);
      await f.settle(tester);
      expect(f.controller.location!.blockIndex, 7);
    });

    testWidgets('a position saved while following does not', (tester) async {
      final f = FollowRig();
      f.rig.positions.restoredAt = const TextLocation(
        chapterIndex: 0,
        blockIndex: 7,
      );
      await f.pump(tester);
      await f.settle(tester);
      expect(f.controller.location!.blockIndex, 0);
    });
  });

  group('an audio chapter without a text', () {
    testWidgets('disables the indicator, says why and leaves the reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final f = FollowRig(matches: [0, 1, 2, null, 4, 5]);
      await f.pump(tester);
      await f.settle(tester);
      f.audio(2);
      await f.settle(tester);
      expect(f.title(tester), 'Title 2');
      f.audio(3);
      await f.settle(tester);
      expect(f.title(tester), 'Title 2');
      expect(
        followIndicatorText(tester),
        'No matching text for this audio chapter',
      );
      expect(find.text('No matching text for this chapter'), findsOneWidget);
      final node = tester.getSemantics(find.byKey(followIndicatorKey));
      expect(node.label, 'No matching text for this audio chapter');
      expect(node.flagsCollection.isEnabled.name, 'isFalse');
      await tester.tap(find.byKey(followIndicatorKey));
      await f.settle(tester);
      expect(f.title(tester), 'Title 2');
      // The note goes by itself; the red button keeps saying it, and shows
      // the note again on a tap and on a long press.
      final note = find.text('No matching text for this chapter');
      Future<void> gone() async {
        await tester.pump(passingMessageTime);
        expect(note, findsNothing);
      }

      await gone();
      expect(
        f.rig.said.where((s) => s == 'No matching text for this chapter'),
        hasLength(2),
        reason: 'when the chapter began and on the tap',
      );
      await tester.longPress(find.byKey(followIndicatorKey));
      await tester.pump();
      expect(note, findsOneWidget);
      f.audio(4);
      await f.settle(tester);
      expect(find.text('No matching text for this chapter'), findsNothing);
      expect(f.title(tester), 'Title 4');
      handle.dispose();
    });

    testWidgets('with an unmatched text chapter in view: one notice, not '
        'three', (tester) async {
      final handle = tester.ensureSemantics();
      final f = FollowRig(matches: [0, 1, 2, null, 4, 5]);
      await f.pump(tester);
      await f.settle(tester);
      f.audio(3);
      await f.settle(tester);
      await f.readChapter(tester, 3);
      await tester.pump(passingMessageTime);
      expect(f.title(tester), 'Title 3');
      expect(
        followIndicatorText(tester),
        'No matching text for this audio chapter',
      );
      final node = tester.getSemantics(find.byKey(followIndicatorKey));
      expect(node.flagsCollection.isEnabled.name, 'isFalse');
      expect(find.byKey(passingMessageKey), findsNothing);
      expect(find.byKey(noAudioNoteKey), findsNothing);
      // The way out of it stays in reach.
      await f.rig.openContents(tester);
      await tester.tap(find.byKey(readerContentsRowKey(4)));
      await f.settle(tester);
      expect(f.title(tester), 'Title 4');
      handle.dispose();
    });
  });

  group('layout', () {
    testWidgets('200% text at 320 points wraps without overflow', (
      tester,
    ) async {
      final f = FollowRig(
        size: const Size(320, 480),
        textScale: 2,
        matches: [0, 1, 2, null, 4, 5],
      );
      await f.pump(tester);
      await f.settle(tester);
      expect(tester.takeException(), isNull);
      f.audio(3);
      await f.settle(tester);
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byKey(followIndicatorKey)).width,
        lessThanOrEqualTo(320),
      );
    });

    for (final dark in [true, false]) {
      final name = dark ? 'dark' : 'light';
      for (final state in [
        'following',
        'not_following',
        'unmatched',
        'both_unmatched',
      ]) {
        testWidgets('golden: $state, $name', (tester) async {
          final f = FollowRig(dark: dark, matches: [0, 1, 2, null, 4, 5]);
          await f.pump(tester);
          await f.settle(tester);
          if (state == 'not_following') await f.userDrag(tester);
          if (state == 'unmatched' || state == 'both_unmatched') {
            f.audio(3);
            await f.settle(tester);
          }
          if (state == 'both_unmatched') await f.readChapter(tester, 3);
          await tester.pump(const Duration(seconds: 1));
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('goldens/follow_${state}_$name.png'),
          );
        }, tags: ['golden']);
      }
    }
  });

  group('on the real companion composition', () {
    testWidgets('a linked EPUB follows the audio chapter of a multi-file '
        'book', (tester) async {
      final matches = Completer<FollowMatches>();
      final audio = ValueNotifier<int?>(0);
      final rig = await tester.runAsync(CompanionWiringRig.start);
      addTearDown(() => tester.runAsync(rig!.close));
      await tester.runAsync(
        () => rig!.launch(
          overrides: [
            followAudioChapterProvider.overrideWith((ref, id) => audio.value),
            followMatchesProvider.overrideWith(
              (ref, id) => Stream.fromFuture(matches.future),
            ),
          ],
        ),
      );
      final repository = await tester.runAsync(
        () => rig!.container.read(libraryRepositoryProvider.future),
      );
      final bookId = (await tester.runAsync(
        () => repository!.createBook(
          const NewBook(
            title: 'Wiring',
            files: [
              NewBookFile(relativePath: 'one.mp3', durationMs: 60000),
              NewBookFile(relativePath: 'two.mp3', durationMs: 60000),
            ],
          ),
        ),
      ))!.id;
      await tester.runAsync(() => addThroughCard(rig!, bookId));
      // The real matcher over the real chapter lists, answered once.
      final result = await tester.runAsync(
        () => rig!.composition.chapterMatcher.ensure(bookId),
      );
      matches.complete(FollowMatches.fromRows(result!.snapshot!.rows));
      expect(result.snapshot!.rows.map((r) => r.text), [0, 1]);
      tester.view
        ..physicalSize = const Size(360, 640)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      Future<void> until(bool Function() ready) async {
        for (var i = 0; i < 100 && !ready(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(ready(), isTrue);
      }

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: rig!.container,
          child: MaterialApp(
            theme: GolpoTheme.dark(),
            home: Scaffold(body: ReaderScreenBody(bookId: bookId)),
          ),
        ),
      );
      await until(() => find.text('Chapter One').evaluate().isNotEmpty);
      await until(() => find.byKey(followIndicatorKey).evaluate().isNotEmpty);
      expect(followIndicatorText(tester), 'Following the audio chapter, on');
      // The audio enters its second file: the reader moves to chapter two.
      audio.value = 1;
      rig.container.invalidate(followAudioChapterProvider(bookId));
      await until(() => find.text('Chapter Two').evaluate().isNotEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    });

    test('a correction moves the later chapters: the playing one follows at '
        'once, and back again on Undo', () async {
      final rig = await CompanionWiringRig.start();
      addTearDown(rig.close);
      await rig.launch(
        overrides: [followAudioChapterProvider.overrideWith((ref, id) => 1)],
      );
      final repository = await rig.container.read(
        libraryRepositoryProvider.future,
      );
      // The audiobook counts one ahead of the text's Chapter One and Two.
      final book = await repository.createBook(
        const NewBook(
          title: 'Wiring',
          files: [NewBookFile(relativePath: 'a.mp3', durationMs: 120000)],
          chapters: [
            NewBookChapter(title: 'Chapter Two', startMs: 0, endMs: 60000),
            NewBookChapter(
              title: 'Chapter Three',
              startMs: 60000,
              endMs: 120000,
            ),
          ],
        ),
      );
      await addThroughCard(rig, book.id);
      final subscription = rig.container.listen(
        textFollowControllerProvider(book.id),
        (_, _) {},
      );
      addTearDown(subscription.close);
      final controller = subscription.read()..textOpened();
      final jumps = <int?>[];
      final commands = controller.commands.listen(
        (j) => jumps.add(j.textChapter),
      );
      addTearDown(commands.cancel);
      Future<void> untilTarget(int? text) async {
        for (var i = 0; i < 100; i++) {
          if (controller.state.targetTextChapter == text) return;
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        fail('the target stayed ${controller.state.targetTextChapter}');
      }

      final matcher = rig.composition.chapterMatcher;
      await matcher.ensure(book.id);
      expect(controller.state.targetTextChapter, isNull);

      final edit = await matcher.setTextChapter(book.id, 0, 0);
      expect(edit.movedLater, 1);
      await untilTarget(1);
      expect(jumps, [1]);

      await matcher.undo(book.id, edit.undo);
      await untilTarget(null);
    });
  });
}

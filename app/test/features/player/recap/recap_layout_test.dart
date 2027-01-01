// The Recap tab at the sizes, text sizes and themes it has to fit, for a
// screen reader, and its pictures (add-book-summaries task 3.5).
@Timeout(Duration(seconds: 60))
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/recap/recap_jobs.dart';
import 'package:golpo/features/player/recap/recap_providers.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';
import 'package:golpo/features/player/recap/recap_text.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo_core/golpo_core.dart' show VoiceOutcome;
import 'package:material_ui/material_ui.dart';

import '../../../support/keyboard_harness.dart';
import '../../../support/library_harness.dart';
import '../../../support/player_text_harness.dart';
import '../../../support/player_ui_harness.dart';
import '../../../support/real_font_harness.dart';
import '../../../support/recap_harness.dart';

const _tabs = [playerTabCoverKey, playerTabTextKey, playerTabRecapKey];

void main() {
  setUpAll(useRealFonts);

  /// [key] is on screen in full above the controls, or can be brought there.
  Future<void> reach(WidgetTester tester, Key key, String reason) async {
    final found = find.byKey(key, skipOffstage: false);
    if (found.evaluate().isEmpty) {
      // The chapters are built as they come into view. (No drag: it would
      // start on the panel, which may cover the middle of the list.)
      final list = Scrollable.of(
        tester.element(find.byKey(recapListKey, skipOffstage: false)),
      ).position;
      while (found.evaluate().isEmpty && list.extentAfter > 0) {
        list.jumpTo(list.pixels + 100);
        await tester.pump();
      }
    }
    await tester.ensureVisible(found);
    await tester.pump();
    expect(find.byKey(key).hitTestable(), findsOneWidget, reason: reason);
    final size = tester.getSize(find.byKey(key));
    expect(size.shortestSide, greaterThanOrEqualTo(44), reason: reason);
  }

  void expectHeader(WidgetTester tester, Size window, String reason) {
    for (final key in [playerCloseKey, ..._tabs, playerQueueKey]) {
      final rect = tester.getRect(find.byKey(key));
      expect(rect.left, greaterThanOrEqualTo(0), reason: '$reason $key');
      expect(
        rect.right,
        lessThanOrEqualTo(window.width),
        reason: '$reason $key',
      );
      expect(rect.height, greaterThanOrEqualTo(43.9), reason: '$reason $key');
      expect(rect.width, greaterThanOrEqualTo(43.9), reason: '$reason $key');
      expect(find.byKey(key).hitTestable(), findsOneWidget, reason: '$key');
    }
  }

  group('fits', () {
    for (final size in const [
      Size(320, 568),
      Size(568, 320),
      Size(360, 640),
      Size(844, 390),
      Size(800, 1280),
      Size(1280, 800),
    ]) {
      // 3.1 is the largest accessibility size of iOS.
      for (final scale in [1.0, 2.0, 3.1]) {
        testWidgets('${size.width}x${size.height} at $scale', (tester) async {
          useRealFontWindow(tester, size, scale, Brightness.dark);
          await expectNoFrameworkErrors((_) async {
            giveRecapNames();
            await openRecapPlayer(tester);
            expectHeader(tester, size, 'under Cover');
            await openRecapTab(tester);
            expectHeader(tester, size, 'under Recap');
            await tapRecap(tester, recapSomeoneMissingKey);
            for (final key in [
              recapWriteKey,
              recapSomeoneMissingKey,
              recapNameKey,
              recapPersonKey,
              recapPlaceKey,
              recapChapterKey(0),
            ]) {
              await reach(tester, key, '$key');
            }
            expect(
              find.byKey(playerPlayPauseKey).hitTestable(),
              findsOneWidget,
            );
            await tapRecap(tester, recapWriteKey);
            await reach(tester, recapReadAloudKey, 'read aloud');
            await tapRecap(tester, recapAllNamesKey);
            for (var i = 0; i < 9; i++) {
              // At the largest text one can be taller than the room for it.
              final row = find.byKey(recapHeardNameKey(i));
              await Scrollable.ensureVisible(tester.element(row));
              await tester.pump();
              final name = find.descendant(
                of: row,
                matching: find.byType(Text),
              );
              expect(name.first.hitTestable(), findsOneWidget, reason: '$i');
              expect(tester.getSize(row).height, greaterThanOrEqualTo(56));
            }
            await reach(tester, recapAllNamesKey, 'fewer names');
            await tapRecap(tester, recapReadAllKey);
            await reach(tester, recapBackKey, 'back');
            await tapRecap(tester, recapReadAloudKey);
            await reach(tester, recapReadAloudKey, 'stop reading');
            recapWorld.voice.end(VoiceOutcome.noVoice);
            await settleRecap(tester);
            await reach(tester, recapReadAloudKey, 'after a problem');
            await reach(tester, recapAgainKey, 'again');
          });
        });
      }
    }
  });

  testWidgets('three segments fit between the buttons of a small phone', (
    tester,
  ) async {
    useRealFontWindow(tester, const Size(320, 568), 1, Brightness.dark);
    await openRecapPlayer(tester);
    final close = tester.getCenter(find.byKey(playerCloseKey)).dy;
    expect(tester.getCenter(find.byKey(playerTabRecapKey)).dy, close);
    expect(tester.getCenter(find.byKey(playerQueueKey)).dy, close);
  });

  testWidgets('a name can be typed above the keyboard of a small phone', (
    tester,
  ) async {
    useRealFontWindow(tester, const Size(320, 568), 1, Brightness.dark);
    await openRecapPlayer(tester);
    await openRecapTab(tester);
    useOnScreenKeyboard(tester);
    // The field has the focus at once.
    await tapRecap(tester, recapSomeoneMissingKey);
    final field = tester.getRect(find.byKey(recapNameKey));
    final keyboard =
        tester.view.viewInsets.bottom / tester.view.devicePixelRatio;
    expect(keyboard, greaterThan(0));
    expect(field.bottom, lessThanOrEqualTo(568 - keyboard));
    expect(field.top, greaterThan(0));
  });

  for (final brightness in Brightness.values) {
    testWidgets('for a screen reader and to see, ${brightness.name}', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      useRealFontWindow(tester, const Size(390, 844), 1, brightness);
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }

      giveRecapNames();
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      await check();
      expect(
        tester.getSemantics(find.byKey(recapChapterKey(1))).label,
        '${recapChapterTitles[1]}, $recapChapterNone',
      );
      for (final heading in [
        recapStoryTitle,
        recapNamesTitle,
        recapChaptersTitle,
      ]) {
        expect(
          tester.getSemantics(find.text(heading)),
          isSemantics(isHeader: true),
        );
      }
      await tapRecap(tester, recapWriteKey);
      await check();
      final jim = tester.getSemantics(find.byKey(recapHeardNameKey(0)));
      expect(jim.label, 'Jim Hawkins, person, the boy who tells the story');
      expect(jim, isSemantics(isButton: true));
      for (final isOpen in [false, true]) {
        expect(
          tester.getSemantics(find.text(recapSomeoneMissing)),
          isSemantics(
            isButton: true,
            hasExpandedState: true,
            isExpanded: isOpen,
          ),
        );
        await tapRecap(tester, recapSomeoneMissingKey);
        await check();
      }
      await tapRecap(tester, recapReadAllKey);
      await check();
      handle.dispose();
    });
  }

  group('pictures', () {
    Future<void> shoot(WidgetTester tester, String name) => expectLater(
      find.byType(FullScreenPlayer),
      matchesGoldenFile('goldens/recap_$name.png'),
    );

    Future<void> open(
      WidgetTester tester,
      Size size, {
      Brightness brightness = Brightness.dark,
      double scale = 1,
      bool text = true,
    }) async {
      useRealFontWindow(tester, size, scale, brightness);
      recapWorld.chapters[0][6] = 'c1p7 Here ben gunn came to the stockade.';
      giveRecapNames();
      await openRecapPlayer(tester, text: text);
      await openRecapTab(tester);
    }

    /// The heading of the people and places comes to the top.
    Future<void> showNames(WidgetTester tester) async {
      await Scrollable.ensureVisible(
        tester.element(find.text(recapNamesTitle, skipOffstage: false)),
      );
      await settleRecap(tester);
    }

    /// With a story, its people and places, and two names the user asked for.
    Future<void> openFull(
      WidgetTester tester,
      Size size, {
      Brightness brightness = Brightness.dark,
      double scale = 1,
    }) async {
      await open(tester, size, brightness: brightness, scale: scale);
      await tapRecap(tester, recapWriteKey);
      for (final (name, key) in [
        ('stockade', recapPlaceKey),
        ('Ben Gunn', recapPersonKey),
      ]) {
        await askRecapName(tester, name, key);
        await tapRecap(tester, recapBackKey);
      }
      FocusManager.instance.primaryFocus?.unfocus();
      Scrollable.of(tester.element(find.byKey(recapListKey))).position
          .jumpTo(0);
      await settleRecap(tester);
    }

    const phone = Size(390, 844);
    for (final brightness in Brightness.values) {
      final mode = brightness.name;
      testWidgets('list, $mode', tags: ['golden'], (tester) async {
        await openFull(tester, phone, brightness: brightness);
        await shoot(tester, 'list_$mode');
        await showNames(tester);
        await shoot(tester, 'names_$mode');
      });

      testWidgets('page, $mode', tags: ['golden'], (tester) async {
        await openFull(tester, phone, brightness: brightness);
        await tapRecap(tester, recapReadAllKey);
        await shoot(tester, 'page_$mode');
        await tapRecap(tester, recapReadAloudKey);
        await shoot(tester, 'reading_$mode');
        recapWorld.voice.end(VoiceOutcome.noVoice);
        await settleRecap(tester);
        await shoot(tester, 'no_voice_$mode');
      });

      testWidgets('tablet landscape, $mode', tags: ['golden'], (tester) async {
        await openFull(tester, const Size(1280, 800), brightness: brightness);
        await shoot(tester, 'tablet_landscape_$mode');
        await showNames(tester);
        await shoot(tester, 'names_tablet_$mode');
      });
    }

    testWidgets('new, and under Cover', tags: ['golden'], (tester) async {
      await open(tester, phone);
      await shoot(tester, 'new_dark');
      await tapRecap(tester, playerTabCoverKey);
      await shoot(tester, 'cover_dark');
    });

    testWidgets('small phone', tags: ['golden'], (tester) async {
      await openFull(tester, const Size(320, 568));
      await shoot(tester, 'small_dark');
    });

    testWidgets('small phone, 200 percent', tags: ['golden'], (tester) async {
      await openFull(tester, const Size(320, 568), scale: 2);
      await shoot(tester, 'small_text_200_dark');
      await showNames(tester);
      await shoot(tester, 'names_small_text_200_dark');
    });

    testWidgets('phone on its side', tags: ['golden'], (tester) async {
      await openFull(tester, const Size(844, 390));
      await shoot(tester, 'phone_landscape_dark');
    });

    testWidgets('all names, and someone missing', tags: ['golden'], (
      tester,
    ) async {
      await openFull(tester, phone, brightness: Brightness.light);
      await tapRecap(tester, recapAllNamesKey);
      await showNames(tester);
      await shoot(tester, 'names_all_light');
      await tapRecap(tester, recapSomeoneMissingKey);
      await shoot(tester, 'names_missing_light');
    });

    testWidgets(
      'looking for names, stopped, and a story without them',
      tags: ['golden'],
      (tester) async {
        await open(tester, phone);
        final names = recapWorld.replyNames;
        final never = Completer<String>();
        recapWorld.replyNames = (request) =>
            recapWorld.askedNames.length < 2 ? names(request) : never.future;
        await tapRecap(tester, recapWriteKey);
        await showNames(tester);
        await shoot(tester, 'names_looking_dark');
        await tapRecap(tester, recapNamesStopKey);
        await showNames(tester);
        await shoot(tester, 'names_stopped_dark');
        await testLibrary.db.customStatement('DELETE FROM chapter_names');
        appContainer(tester)
          ..invalidate(recapJobsProvider)
          ..invalidate(recapProvider(recapWorld.bookId));
        await settleRecap(tester);
        await showNames(tester);
        await shoot(tester, 'names_find_dark');
      },
    );

    testWidgets('earlier summary', tags: ['golden'], (tester) async {
      await openFull(tester, phone);
      await tapRecap(tester, playerTabCoverKey);
      await recapWorld.play(4.5);
      await openRecapTab(tester);
      await shoot(tester, 'earlier_dark');
    });

    testWidgets('being made', tags: ['golden'], (tester) async {
      await open(tester, phone);
      var answers = 0;
      final never = Completer<String>();
      recapWorld.reply = (_) => ++answers < 2 ? 'One.' : never.future;
      await tapRecap(tester, recapWriteKey);
      await shoot(tester, 'running_dark');
      await tapRecap(tester, recapStopKey);
      await shoot(tester, 'stopped_dark');
    });

    testWidgets('no text', tags: ['golden'], (tester) async {
      await open(tester, phone, text: false);
      await shoot(tester, 'no_text_dark');
    });

    testWidgets('the question', tags: ['golden'], (tester) async {
      useRealFontWindow(tester, phone, 1, Brightness.light);
      await openRecapPlayer(tester, heard: 0);
      await testLibrary.progress.setPosition(
        recapWorld.bookId,
        (3.5 * recapChapterMs).round(),
      );
      await testLibrary.progress.flush();
      await openRecapTab(tester);
      expect(tabLabel(tester, playerTabRecapKey), 'Recap, selected');
      await shoot(tester, 'question_light');
    });
  });
}

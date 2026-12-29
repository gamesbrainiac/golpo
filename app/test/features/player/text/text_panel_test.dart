// The player controls over the text (add-companion-texts tasks 2.33 and 2.34):
// with Text on every control stands on one frosted panel, one slim row on a
// phone on its side; the text goes on under it, and what is under it does not
// count as visible.
//
// Goldens (macOS-recorded) are regenerated from `app/` with:
//   fvm flutter test --update-goldens --tags golden \
//     test/features/player/text/text_panel_test.dart
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';
import 'package:golpo/features/player/chapter_list_sheet.dart';
import 'package:golpo/features/player/frosted_panel.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo/features/player/text/chrome/passing_message.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';
import 'package:golpo/features/player/text/reader/reader_highlight.dart';
import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart'
    show contrastRatio;
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/auto_scroll_harness.dart';
import '../../../support/device_fixtures.dart';
import '../../../support/listening_tab_harness.dart';
import '../../../support/player_harness.dart';
import '../../../support/player_text_harness.dart';
import '../../../support/player_text_layout_harness.dart';
import '../../../support/player_ui_harness.dart';
import '../../../support/reader_highlight_checks.dart';
import '../../../support/sleep_timer_harness.dart';
import '../../../support/text_panel_checks.dart';
import '../../../theme/font_loader.dart';

const _sizes = <(String, Size)>[
  ('phone', Size(390, 844)),
  ('small phone', Size(320, 568)),
  ('tablet', Size(800, 1280)),
  ('tablet on its side', Size(1280, 800)),
  ..._low,
];

/// Phones on their side: too low for two rows.
const _low = <(String, Size)>[
  ('phone on its side', Size(844, 390)),
  ('small phone on its side', Size(568, 320)),
];

/// The first word of paragraph 14 of the open chapter, which is below the
/// page on a phone.
const _below = ReaderHighlightTarget(
  chapter: 1,
  block: 14,
  word: 1,
  sentence: true,
);

void main() {
  setUpAll(loadGolpoFonts);

  group('geometry', () {
    for (final (name, size) in _sizes) {
      for (final scale in [1.0, 2.0]) {
        final at = '$name at ${(scale * 100).round()} percent';

        testWidgets('$at: every control is on the panel over the text', (
          tester,
        ) async {
          await openTextTabAt(tester, size, scale: scale);
          final window = tester.view.physicalSize;
          final panel = panelRect(tester);
          expect(panel.left, 0);
          expect(panel.right, window.width);
          expect(panel.bottom, window.height);
          expect(panel.height, lessThanOrEqualTo(window.height / 2 + 7));
          // The text goes on to the lower edge of the screen.
          final reader = tester.getRect(find.byType(ReaderView));
          expect(reader.bottom, window.height);
          expect(panel.top - reader.top, greaterThan(60), reason: 'text left');
          await expectControlsOnPanel(tester);
          expect(tester.takeException(), isNull);
        });

        testWidgets('$at: the last line scrolls clear of the panel', (
          tester,
        ) async {
          await openTextTabAt(tester, size, scale: scale);
          await scrollToTextEnd(tester);
          expect(
            panelRect(tester).top - paragraphRect(tester, 'C3P29S1').bottom,
            closeTo(readerBottomPadding, 1),
          );
        });

        testWidgets('$at: a place is put on the part above the panel', (
          tester,
        ) async {
          await openTextTabAt(tester, size, scale: scale);
          final reader = readerController(tester);
          final view = tester.getRect(find.byType(CustomScrollView).first);
          final page = panelRect(tester).top - view.top;
          // On screen already, and in a chapter that is not loaded.
          for (final (chapter, block) in [(1, 13), (3, 20)]) {
            unawaited(
              reader.placeAt(
                chapter: chapter,
                block: block,
                fraction: 1,
                anchor: 0.65,
                animated: false,
              ),
            );
            await settleText(tester);
            final end = paragraphRect(tester, 'C${chapter}P${block}S1').bottom;
            expect(end, closeTo(view.top + 0.65 * page, 1.5));
            final facts = reader.viewportFacts(chapter, block, 1);
            expect(facts.markerFraction, closeTo(0.65, 0.01));
          }
        });
      }
    }

    testWidgets('text under the panel does not count as visible', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(390, 844));
      final panel = panelRect(tester);
      // Paragraph 13 starts under the panel, still on the screen.
      await tester.dragFrom(
        tester.getCenter(find.byType(ReaderView)),
        Offset(0, panel.top + 70 - paragraphRect(tester, 'C1P13S1').top),
      );
      await settleText(tester);
      final top = paragraphRect(tester, 'C1P13S1').top;
      expect(top, inExclusiveRange(panel.top, panel.bottom));
      final facts = readerController(tester).viewportFacts(1, 13, 0);
      expect(facts.blockInView, isFalse);
      expect(facts.markerFraction, greaterThan(1));
    });

    testWidgets('a found place is brought above the panel and marked', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(390, 844));
      final reader = readerController(tester);
      final under = paragraphRect(tester, 'C1P14S1');
      expect(under.bottom, greaterThan(panelRect(tester).top));
      expect(reader.highlight(_below), isTrue);
      await settleText(tester);
      await settleText(tester);
      final lines = markedLines(tester);
      expect(lines, isNotEmpty);
      for (final line in lines) {
        expect(line.bottom, lessThanOrEqualTo(panelRect(tester).top + 0.5));
      }
    });
  });

  group('what appears over the text', () {
    testWidgets('snack bars and the Back control stand above the panel', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(390, 844));
      ScaffoldMessenger.of(tester.element(find.byType(ReaderView)))
          .showSnackBar(const SnackBar(content: Text('Said')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final panel = panelRect(tester);
      final bar = find.text('Said').hitTestable();
      expect(tester.getRect(bar).bottom, lessThanOrEqualTo(panel.top));

      await readerController(tester).followLink(const InternalLinkTarget('c2'));
      await settleText(tester);
      final back = tester.getRect(find.byKey(readerBackKey));
      expect(back.bottom, lessThanOrEqualTo(panel.top));
    });

    // The reader is told the panel's height as the bottom padding.
    testWidgets('a message stands above what is covered', (tester) async {
      tester.view.padding = const FakeViewPadding(bottom: 160);
      final f = await openAutoScroll(tester);
      f.matches([null, null, null, null, null, null]);
      await f.settle(tester);
      final message = tester.getRect(find.byKey(passingMessageKey));
      expect(message.bottom, lessThanOrEqualTo(640 - 160));
    });

    testWidgets('a question stands above what is covered, the text above it', (
      tester,
    ) async {
      tester.view.padding = const FakeViewPadding(bottom: 160);
      final tab = await openListeningTab(
        tester,
        support: SpeechSupport.needsDownload,
      );
      await tab.pause(tester);
      await tab.tap(tester, findMyPlaceKey);
      final question = tester.getRect(find.byKey(listeningQuestionKey));
      expect(question.bottom, lessThanOrEqualTo(640 - 160));
      final reader = tester.getRect(find.byType(ReaderView));
      expect(reader.bottom, lessThanOrEqualTo(question.top));
    });
  });

  // The reader as the player gives it to a 568 by 320 phone: what the header
  // leaves, with the slim row over its lower edge.
  group('listening in the lowest window', () {
    const covered = 58.0;
    const height = 256.0;
    for (final scale in [1.0, 2.0]) {
      testWidgets('ear, question and text have room at ${scale}x', (
        tester,
      ) async {
        tester.view.padding = const FakeViewPadding(bottom: covered);
        final tab = await openListeningTab(
          tester,
          support: SpeechSupport.needsDownload,
          size: const Size(528, height),
          textScale: scale,
        );
        await tab.pause(tester);
        expect(find.byKey(findMyPlaceKey).hitTestable(), findsOneWidget);
        await tab.tap(tester, findMyPlaceKey);
        final question = find.byKey(listeningQuestionKey);
        final box = find
            .ancestor(
              of: question,
              matching: find.byType(SingleChildScrollView),
            )
            .first;
        expect(tester.getRect(box).bottom, lessThanOrEqualTo(height - covered));
        final reader = tester.getRect(find.byType(ReaderView));
        expect(reader.bottom, lessThanOrEqualTo(tester.getRect(box).top));
        expect(reader.height, greaterThan(28 * scale), reason: 'a line left');
        final buttons = find.descendant(
          of: question,
          matching: find.bySubtype<ButtonStyleButton>(),
        );
        expect(buttons, findsWidgets);
        for (var i = 0; i < buttons.evaluate().length; i++) {
          await tester.ensureVisible(buttons.at(i));
          await tester.pump();
          expect(buttons.at(i).hitTestable(), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('one slim row in a low window', () {
    for (final (name, size) in [..._low, ('notch', phone.portrait.flipped)]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('$name at ${(scale * 100).round()} percent', (
          tester,
        ) async {
          await openTextTabAt(
            tester,
            size,
            scale: scale,
            cutout: name == 'notch',
          );
          expectOneSlimRow(tester);
          await expectControlsOnPanel(tester);
          final insets = device.insets;
          for (final key in [playerPreviousChapterKey, playerScrubberKey]) {
            expect(
              tester.getRect(find.byKey(key)).left,
              greaterThanOrEqualTo(insets.left),
            );
          }
          for (final key in [playerOutputKey, playerMoreKey]) {
            if (find.byKey(key).evaluate().isEmpty) continue;
            final r = tester.getRect(find.byKey(key));
            expect(r.right, lessThanOrEqualTo(size.width - insets.right));
            expect(r.bottom, lessThanOrEqualTo(size.height - insets.bottom));
          }
          final bar = tester.getSize(find.byKey(playerScrubberKey));
          expect(bar.width, greaterThanOrEqualTo(72));
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('a wide phone shows every control at once', (tester) async {
      await openTextTabAt(tester, phone.portrait.flipped, cutout: true);
      expect(find.byKey(playerMoreKey), findsNothing);
      expect(foldedControls(), isEmpty);
    });

    for (final (name, size) in const [
      ('tablet', Size(1280, 800)),
      ('split window', Size(600, 480)),
    ]) {
      testWidgets('a $name keeps the two rows', (tester) async {
        await openTextTabAt(tester, size);
        expect(find.byKey(playerMoreKey), findsNothing);
        expect(
          tester.getRect(find.byKey(playerScrubberKey)).bottom,
          lessThanOrEqualTo(tester.getRect(find.byKey(playerSpeedKey)).top),
        );
        expect(
          tester.getRect(find.byKey(playerScrubberKey)).center.dx,
          closeTo(size.width / 2, 30),
          reason: 'centred over the text',
        );
      });
    }

    testWidgets('what the menu holds opens with one more tap, also after the '
        'device was turned under it', (tester) async {
      await openTextTabAt(tester, const Size(568, 320));
      await openMoreControls(tester);
      await tester.tap(find.text('Bookmarks'));
      await settleText(tester);
      expect(find.byType(BookmarkSheet), findsOneWidget);
      await tester.tapAt(const Offset(4, 4));
      await settleText(tester);

      await openMoreControls(tester);
      await resizeWindow(tester, const Size(320, 568));
      await tester.tap(find.text('Bookmarks'));
      await settleText(tester);
      expect(find.byType(BookmarkSheet), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a running sleep timer keeps its place on the row', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(640, 360));
      (await appSleepTimer(tester)).startPreset(30);
      await settlePlayer(tester);
      expect(foldedControls(), isNot(contains(playerSleepTimerKey)));
      expectOneSlimRow(tester);
      await expectControlsOnPanel(tester, sleepRunning: true);
    });

    testWidgets('a screen reader goes along the row, after the text', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openTextTabAt(tester, phone.portrait.flipped);
      final said = tester.semantics
          .simulatedAccessibilityTraversal()
          .map((node) => node.label)
          .toList();
      final order = [
        for (final start in [
          'Previous chapter',
          'Skip back',
          'Pause',
          'Skip forward',
          'Next chapter',
          'Position, ',
          'Chapter 1 of',
          'Speed, ',
          'Sleep timer',
          'Bookmarks',
          'Output: ',
        ])
          said.indexWhere((label) => label.startsWith(start)),
      ];
      expect(order, isNot(contains(-1)), reason: '$said');
      expect(order, List.of(order)..sort(), reason: '$said');
      expect(order.last - order.first, order.length - 1, reason: '$said');
      handle.dispose();
    });
  });

  group('the controls', () {
    testWidgets('work, and the chapter name opens the chapter list', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(390, 844));
      final playing = testPlayer.backend.status.isSounding;
      await tester.tap(find.byKey(playerPlayPauseKey));
      await settlePlayer(tester);
      expect(testPlayer.backend.status.isSounding, !playing);
      await tester.tap(find.byKey(playerChapterButtonKey));
      await settleText(tester);
      expect(find.byKey(chapterListKey), findsOneWidget);
    });

    testWidgets('a tap on the panel never reaches the text under it', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(390, 844));
      final panel = panelRect(tester);
      await tester.tapAt(Offset(3, panel.center.dy));
      await settleText(tester);
      expect(find.byKey(readerHearingThisKey), findsNothing);
    });

    testWidgets('are icons without words, the speed its value', (tester) async {
      await openTextTabAt(tester, const Size(390, 844));
      Finder on(Finder f) =>
          find.descendant(of: find.byKey(playerTextPanelKey), matching: f);
      for (final word in ['Sleep', 'Bookmarks', 'Phone']) {
        expect(on(find.text(word)), findsNothing, reason: word);
      }
      expect(on(find.textContaining('×')), findsOneWidget);
      expect(on(find.textContaining('left in book')), findsNothing);
    });

    for (final size in [
      const Size(390, 844),
      const Size(320, 568),
      const Size(844, 390),
      const Size(1280, 800),
    ]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('a running sleep timer shows its time left at '
            '${size.width.round()} points, ${scale}x', (tester) async {
          await openTextTabAt(tester, size, scale: scale);
          (await appSleepTimer(tester)).startPreset(30);
          await settlePlayer(tester);
          await expectControlsOnPanel(tester, sleepRunning: true);
          final clock = find.descendant(
            of: find.byKey(playerSleepTimerKey),
            matching: find.textContaining(':'),
          );
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: clock, matching: find.byType(RichText)),
          );
          expect(paragraph.didExceedMaxLines, isFalse, reason: 'all of it');
          expect(tester.takeException(), isNull);
        });
      }
    }

    for (final (size, scale) in [
      (const Size(390, 844), 1.0),
      (const Size(320, 568), 2.0),
      (const Size(844, 390), 1.0),
      (const Size(1280, 800), 2.0),
    ]) {
      testWidgets('an error stands on the panel and the controls stay in reach '
          'at ${size.width.round()} points, ${scale}x', (tester) async {
        playerScenario.fileError = true;
        await openTextTabAt(tester, size, scale: scale);
        expect(
          find.descendant(
            of: find.byType(FrostedPanel),
            matching: find.byKey(playerErrorKey),
          ),
          findsOneWidget,
        );
        expect(
          panelRect(tester).height,
          lessThanOrEqualTo(size.height / 2 + 7),
        );
        for (final key in [
          playerPlayPauseKey,
          playerSpeedKey,
          playerOutputKey,
        ]) {
          expect(find.byKey(key).hitTestable(), findsOneWidget, reason: '$key');
        }
        await tester.ensureVisible(find.byKey(playerErrorMessageKey));
        await tester.pump();
        expect(find.byKey(playerErrorMessageKey).hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a drag on the scrubber survives turning the device', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(390, 844));
      final bar = tester.getRect(find.byKey(playerScrubberKey));
      final gesture = await tester.startGesture(bar.center);
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      final shown = tester.widget<Text>(find.byKey(playerElapsedKey)).data;
      await resizeWindow(tester, const Size(844, 390));
      expect(
        tester.widget<Text>(find.byKey(playerElapsedKey)).data,
        shown,
        reason: 'the preview is still on',
      );
      final seeks = _seeks();
      await gesture.up();
      await settlePlayer(tester);
      expect(_seeks(), seeks + 1);
    });
  });

  group('the glass', () {
    testWidgets('is one clipped blur with a tint', (tester) async {
      await openTextTabAt(tester, const Size(390, 844));
      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(tester.widget<BackdropFilter>(_blur).enabled, isTrue);
      expect(panelTint(tester).a, closeTo(frostedPanelTint, 0.01));
      expect(
        find.ancestor(of: _blur, matching: find.byType(ClipRRect)),
        findsWidgets,
      );
    });

    testWidgets('is there in landscape and not under Cover', (tester) async {
      await openTextTabAt(tester, const Size(390, 844));
      await tapTab(tester, playerTabCoverKey);
      expect(find.byKey(playerTextPanelKey), findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);
      await tapTab(tester, playerTabTextKey);
      await resizeWindow(tester, const Size(844, 390));
      expect(find.byType(BackdropFilter), findsOneWidget);
      await tapTab(tester, playerTabCoverKey);
      expect(find.byType(BackdropFilter), findsNothing);
    });

    for (final (name, palette) in [
      ('dark', GolpoPalette.dark),
      ('light', GolpoPalette.light),
    ]) {
      test('$name: text 4.5:1 and icons 3:1 over anything', () {
        final tint = palette.surface.withValues(alpha: frostedPanelTint);
        for (final behind in const [Color(0xFFFFFFFF), Color(0xFF000000)]) {
          final ground = Color.alphaBlend(tint, behind);
          for (final text in [palette.text, palette.textSecondary]) {
            expect(contrastRatio(text, ground), greaterThanOrEqualTo(4.5));
          }
          // The disabled steps, the chapter's arrow and the scrubber's track;
          // then its filled part and the play button.
          for (final icon in [palette.muted, palette.accent]) {
            expect(contrastRatio(icon, ground), greaterThanOrEqualTo(3));
          }
        }
      });
    }
  });

  group('goldens', () {
    for (final dark in [true, false]) {
      final theme = dark ? 'dark' : 'light';
      testWidgets('text_panel_$theme', tags: ['golden'], (tester) async {
        await openTextTabAt(tester, phone.portrait, dark: dark, cutout: true);
        await _golden('text_panel_$theme');
      });

      testWidgets('text_panel_timer_$theme', tags: ['golden'], (tester) async {
        await openTextTabAt(tester, phone.portrait, dark: dark, cutout: true);
        (await appSleepTimer(tester)).startPreset(30);
        await settlePlayer(tester);
        await scrollToTextEnd(tester);
        await _golden('text_panel_timer_$theme');
      });
    }

    testWidgets('text_panel_small_text_200', tags: ['golden'], (tester) async {
      await openTextTabAt(tester, const Size(320, 568), scale: 2);
      await _golden('text_panel_small_text_200');
    });

    for (final (name, size, cutout) in [
      ('phone_landscape', phone.portrait.flipped, true),
      ('small_landscape', const Size(568, 320), false),
    ]) {
      for (final dark in [true, false]) {
        final file = 'text_panel_${name}_${dark ? 'dark' : 'light'}';
        testWidgets(file, tags: ['golden'], (tester) async {
          await openTextTabAt(tester, size, dark: dark, cutout: cutout);
          await _golden(file);
        });
      }
      testWidgets('text_panel_${name}_text_200', tags: ['golden'], (
        tester,
      ) async {
        await openTextTabAt(tester, size, scale: 2, cutout: cutout);
        await _golden('text_panel_${name}_text_200');
      });
    }

    testWidgets('text_panel_small_landscape_menu', tags: ['golden'], (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(568, 320));
      await openMoreControls(tester);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/text_panel_small_landscape_menu.png'),
      );
    });

    testWidgets('text_panel_phone_landscape_timer_end', tags: ['golden'], (
      tester,
    ) async {
      await openTextTabAt(tester, phone.portrait.flipped, cutout: true);
      (await appSleepTimer(tester)).startPreset(30);
      await settlePlayer(tester);
      await scrollToTextEnd(tester);
      await _golden('text_panel_phone_landscape_timer_end');
    });

    testWidgets('text_panel_phone_landscape_error', tags: ['golden'], (
      tester,
    ) async {
      playerScenario.fileError = true;
      await openTextTabAt(tester, phone.portrait.flipped, cutout: true);
      await _golden('text_panel_phone_landscape_error');
    });

    testWidgets('text_panel_high_contrast', tags: ['golden'], (tester) async {
      askForHighContrast(tester);
      await openTextTabAt(tester, phone.portrait, cutout: true);
      await _golden('text_panel_high_contrast');
    });
  });
}

final _blur = find.byType(BackdropFilter);

int _seeks() => testPlayer.backend.calls
    .where((call) => '$call'.toLowerCase().contains('seek'))
    .length;

Future<void> _golden(String name) => expectLater(
  find.byType(FullScreenPlayer),
  matchesGoldenFile('goldens/$name.png'),
);

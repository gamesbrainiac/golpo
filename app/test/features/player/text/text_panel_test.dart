// The player controls over the text (add-companion-texts task 2.33): with Text
// on in portrait every control stands on one frosted panel, the text goes on
// under it, and what is under it does not count as visible.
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

    for (final size in [const Size(390, 844), const Size(320, 568)]) {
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

    testWidgets('is not there under Cover and in landscape', (tester) async {
      await openTextTabAt(tester, const Size(390, 844));
      await tapTab(tester, playerTabCoverKey);
      expect(find.byKey(playerTextPanelKey), findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);
      await tapTab(tester, playerTabTextKey);
      await resizeWindow(tester, const Size(844, 390));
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

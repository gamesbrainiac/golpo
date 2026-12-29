// The Text tab at every window size and text scale (add-companion-texts task
// 2.17): phone portrait, landscape phone, small and split windows, tablets in
// both orientations; rotation, resizing and text-scale changes keep the
// reading position, do not open the reader again and leave playback alone.
//
// Goldens are regenerated from the `app/` directory with:
//   fvm flutter test --update-goldens --tags golden \
//     test/features/player/text/layout_test.dart
@Tags(['text-reader'])
@Timeout(Duration(seconds: 60))
library;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/chapter_list_sheet.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo/features/player/text/chrome/reader_contents_sheet.dart';
import 'package:golpo/features/player/text/chrome/reader_screen_body.dart';
import 'package:golpo/features/player/text/chrome/reader_top_row.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo/features/player/text/reader/reader_column.dart';
import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/chrome_harness.dart';
import '../../../support/device_fixtures.dart';
import '../../../support/player_harness.dart';
import '../../../support/player_text_harness.dart';
import '../../../support/player_text_layout_harness.dart';
import '../../../support/player_ui_harness.dart';
import '../../../support/text_panel_checks.dart';
import '../../../theme/font_loader.dart';
import 'reader_fixtures.dart';

/// The windows the Text tab is checked at: portrait phone, small portrait
/// phone, landscape phone, short landscape phone, split-screen window, tablet
/// portrait and tablet landscape.
const _sizes = <(String, Size)>[
  ('phone portrait 360x640', Size(360, 640)),
  ('small phone 320x568', Size(320, 568)),
  ('phone landscape 844x390', Size(844, 390)),
  ('short landscape phone 640x360', Size(640, 360)),
  ('split window 600x480', Size(600, 480)),
  ('tablet portrait 800x1280', Size(800, 1280)),
  ('tablet landscape 1280x800', Size(1280, 800)),
];

const _scales = [1.0, 1.3, 2.0];

const _portraitSizes = <(String, Size)>[
  ('phone 360x640', Size(360, 640)),
  ('small phone 320x568', Size(320, 568)),
  ('tablet 800x1280', Size(800, 1280)),
];

/// Every label in the semantics tree.
List<String> _semanticsLabels(WidgetTester tester) {
  final labels = <String>[];
  void walk(SemanticsNode node) {
    labels.add(node.label);
    node.visitChildren((child) {
      walk(child);
      return true;
    });
  }

  walk(tester.getSemantics(find.byType(FullScreenPlayer)));
  return labels;
}

/// The rectangles of everything in the player under Cover.
Future<Map<Key, Rect>> _partRects(WidgetTester tester) async {
  final keys = <Key>[
    playerCloseKey,
    playerTabSwitchKey,
    playerChapterButtonKey,
    playerPreviousChapterKey,
    playerSkipBackKey,
    playerPlayPauseKey,
    playerSkipForwardKey,
    playerNextChapterKey,
    playerSpeedKey,
    playerSleepTimerKey,
    playerBookmarksKey,
    playerOutputKey,
  ];
  return {
    for (final key in keys) key: tester.getRect(find.byKey(key)),
    const ValueKey('scrubber'): tester.getRect(find.byType(PlayerScrubber)),
  };
}

void main() {
  setUpAll(loadGolpoFonts);

  group('geometry at every size and text scale', () {
    for (final (name, size) in _sizes) {
      for (final scale in _scales) {
        testWidgets('$name at ${(scale * 100).round()} percent', (
          tester,
        ) async {
          await openTextTabAt(tester, size, scale: scale);
          expect(tester.takeException(), isNull);
          final window = tester.view.physicalSize;
          final slot = tester.getRect(find.byKey(playerTextSlotKey));
          expect(slot.left, greaterThanOrEqualTo(0), reason: 'slot in window');
          expect(slot.right, lessThanOrEqualTo(window.width));
          expect(slot.top, greaterThanOrEqualTo(0));
          expect(slot.height, greaterThan(100), reason: 'the text has room');
          expect(slot.width, greaterThan(100));
          expect(slot.center.dx, closeTo(window.width / 2, 0.5));
          expect(slot.bottom, window.height, reason: 'to the lower edge');
          // The reader and its chrome fill the slot; nothing sticks out.
          expect(tester.getRect(find.byType(ReaderScreenBody)), slot);
          // The panel lies over the lower part of it.
          final open = Rect.fromLTRB(
            slot.left,
            slot.top,
            slot.right,
            panelRect(tester).top,
          );
          for (final key in [
            readerContentsButtonKey,
            readerAppearanceButtonKey,
          ]) {
            final r = tester.getRect(find.byKey(key));
            expect(open.contains(r.center), isTrue, reason: '$key');
            expect(r.width, greaterThanOrEqualTo(44));
            expect(r.height, greaterThanOrEqualTo(44));
            expect(find.byKey(key).hitTestable(), findsOneWidget);
          }
          // The switch and every control stay reachable.
          expect(find.byKey(playerTabTextKey).hitTestable(), findsOneWidget);
          await expectControlsOnPanel(tester);
          expect(
            tester.getRect(find.byKey(playerPlayPauseKey)).bottom,
            greaterThan(0),
          );
        });
      }
    }

    testWidgets('the text area scrolls at 200 percent on a small phone', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(320, 568), scale: 2);
      final before = readerTop(tester);
      final reader = tester.getRect(find.byType(ReaderView));
      final middle = (reader.top + panelRect(tester).top) / 2;
      await tester.flingFrom(
        Offset(reader.center.dx, middle),
        const Offset(0, -300),
        1500,
      );
      await settleText(tester);
      expect(
        readerTop(tester),
        isNot(before),
        reason: 'a swipe scrolls the text',
      );
      expect(find.byType(FullScreenPlayer), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('safe areas are kept in landscape with a display cutout', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(844, 390), cutout: true);
      final slot = tester.getRect(find.byKey(playerTextSlotKey));
      final insets = phone.landscapeInsets;
      expect(slot.left, greaterThanOrEqualTo(insets.left));
      for (final key in playerTappableKeys) {
        final r = tester.getRect(find.byKey(key));
        expect(r.right, lessThanOrEqualTo(844 - insets.right), reason: '$key');
        expect(r.left, greaterThanOrEqualTo(insets.left), reason: '$key');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('safe areas are kept in portrait with a notch', (tester) async {
      await openTextTabAt(tester, const Size(390, 844), cutout: true);
      final slot = tester.getRect(find.byKey(playerTextSlotKey));
      expect(slot.top, greaterThanOrEqualTo(phone.portraitInsets.top));
      final controls = tester.getRect(find.byKey(playerOutputKey));
      expect(
        controls.bottom,
        lessThanOrEqualTo(844 - phone.portraitInsets.bottom),
      );
    });
  });

  group('the text and the cover', () {
    for (final (name, size) in _portraitSizes) {
      for (final scale in _scales) {
        testWidgets(
          'portrait $name at ${(scale * 100).round()} percent: the text goes '
          'from the header to the lower edge, and Cover stays as it was',
          (tester) async {
            // Cover before Text was ever chosen.
            setWindow(tester, size, scale: scale);
            await openPlayerOnLongText(tester);
            final cover = await _partRects(tester);

            await tapTab(tester, playerTabTextKey);
            final slot = tester.getRect(find.byKey(playerTextSlotKey));
            final header = tester.getRect(find.byKey(playerTabSwitchKey));
            expect(slot.top, greaterThanOrEqualTo(header.bottom));
            expect(slot.bottom, size.height, reason: 'to the lower edge');
            expect(
              slot.width,
              closeTo(cover[const ValueKey('scrubber')]!.width, 1),
              reason: 'the whole content width',
            );
            expect(slot.center.dx, closeTo(size.width / 2, 0.5));
            for (final key in [playerCloseKey, playerTabSwitchKey]) {
              expect(tester.getRect(find.byKey(key)), cover[key]);
            }

            await tapTab(tester, playerTabCoverKey);
            expect(await _partRects(tester), cover);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets('a portrait tablet: the whole area, the column centred', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(800, 1280));
      final slot = tester.getRect(find.byKey(playerTextSlotKey));
      expect(slot.width, 560);
      expect(slot.height, greaterThan(400), reason: 'down to the lower edge');
      final paragraph = paragraphRect(tester, 'C1P12S1');
      expect((paragraph.center.dx - slot.center.dx).abs(), lessThan(30));
      expect(paragraph.right, lessThanOrEqualTo(slot.right));
    });

    testWidgets('portrait: title and author are hidden while Text is on', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(360, 640));
      final handle = tester.ensureSemantics();
      await tester.pump(const Duration(milliseconds: 50));
      for (final key in [playerTitleKey, playerAuthorKey]) {
        expect(find.byKey(key).hitTestable(), findsNothing, reason: '$key');
      }
      expect(
        _semanticsLabels(tester),
        isNot(contains('Dune')),
        reason: 'not in the semantics tree',
      );
      expect(find.byKey(readerChapterTitleKey), findsOneWidget);
      expect(
        tester.getSemantics(find.byKey(readerChapterTitleKey)).label,
        'Title 1',
        reason: 'the reader title row carries the chapter',
      );
      await tapTab(tester, playerTabCoverKey);
      for (final key in [playerTitleKey, playerAuthorKey]) {
        expect(find.byKey(key).hitTestable(), findsOneWidget, reason: '$key');
      }
      expect(_semanticsLabels(tester), contains('Dune'));
      handle.dispose();
    });

    testWidgets('landscape: title and author are hidden while Text is on', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(844, 390));
      for (final key in [playerTitleKey, playerAuthorKey]) {
        expect(find.byKey(key), findsNothing, reason: '$key');
      }
      await tapTab(tester, playerTabCoverKey);
      expect(find.byKey(playerTitleKey).hitTestable(), findsOneWidget);
    });

    for (final (name, size) in const [
      ('phone', Size(844, 390)),
      ('tablet', Size(1280, 800)),
    ]) {
      testWidgets('landscape $name: Cover stays as it was, and choosing Text '
          'does not move the place', (tester) async {
        setWindow(tester, size);
        await openPlayerOnLongText(tester);
        final cover = await _partRects(tester);
        await tapTab(tester, playerTabTextKey);
        await settleText(tester);
        final top = readerTop(tester);
        await tapTab(tester, playerTabCoverKey);
        expect(await _partRects(tester), cover);
        await expectPlayerUsable(tester, name);
        await tapTab(tester, playerTabTextKey);
        await settleText(tester);
        expect(readerTop(tester), top);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('portrait: the chapter list stays reachable in Text', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(360, 640));
      await tester.tap(find.byKey(playerChapterButtonKey));
      await settleText(tester);
      expect(find.byKey(chapterListKey), findsOneWidget);
    });

    testWidgets('reduced motion: the switch is immediate', (tester) async {
      await openTextTabAt(tester, const Size(360, 640));
      await tapTab(tester, playerTabCoverKey);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.tap(find.byKey(playerTabTextKey));
      await tester.pump();
      await tester.pump();
      final opacity = tester.widget<Opacity>(
        find
            .descendant(
              of: find.byKey(playerTextSlotKey),
              matching: find.byType(Opacity),
            )
            .first,
      );
      expect(opacity.opacity, 1);
    });

    testWidgets('landscape: the text is in the middle, the controls under it', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(844, 390));
      final text = paragraphRect(tester, 'C1P12S1');
      expect((text.center.dx - 422).abs(), lessThan(30));
      expect(text.width, greaterThan(422), reason: 'wider than half');
      expectOneSlimRow(tester);
    });

    testWidgets('the Cover tab is unchanged: the cover keeps its size', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(360, 640));
      await tapTab(tester, playerTabCoverKey);
      final slot = tester.getRect(find.byKey(playerTextSlotKey));
      final cover = tester.getRect(find.byKey(playerCoverKey));
      expect(cover.width, closeTo(slot.width, 1.5));
      expect(cover.center.dx, closeTo(slot.center.dx, 1));
    });
  });

  group('rotation and resizing keep the place', () {
    testWidgets('phone: portrait to landscape and back', (tester) async {
      await openTextTabAt(tester, const Size(360, 640));
      expect(readerTop(tester).blockIndex, 12);
      expectTopHolds(tester, layoutStart, 'on opening');
      final first = readerTop(tester);
      final calls = List.of(testPlayer.backend.calls);
      final state = tester.state(find.byType(ReaderView));
      final opens = playerTextScenario.opens;

      await resizeWindow(tester, const Size(640, 360));
      expect(find.byKey(playerTabTextKey), findsOneWidget);
      expectTopHolds(tester, layoutStart, 'in landscape');
      expect(tester.state(find.byType(ReaderView)), same(state));
      expect(
        tester.getRect(find.byKey(playerTextSlotKey)).center.dx,
        320,
        reason: 'the middle of the window',
      );

      await resizeWindow(tester, const Size(360, 640));
      expect(
        readerTop(tester),
        first,
        reason: 'back in portrait the same line is at the top again',
      );
      await resizeWindow(tester, const Size(640, 360));
      await resizeWindow(tester, const Size(360, 640));
      expect(readerTop(tester), first, reason: 'and after more turns');

      expect(tester.state(find.byType(ReaderView)), same(state));
      expect(playerTextScenario.opens, opens, reason: 'not opened again');
      expect(testPlayer.backend.calls, calls, reason: 'playback untouched');
      expect(testPlayer.backend.status.isSounding, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tablet: portrait to landscape', (tester) async {
      await openTextTabAt(tester, const Size(800, 1280));
      final state = tester.state(find.byType(ReaderView));
      final calls = List.of(testPlayer.backend.calls);
      await resizeWindow(tester, const Size(1280, 800));
      expectTopHolds(tester, layoutStart, 'tablet landscape');
      await resizeWindow(tester, const Size(800, 1280));
      expectTopHolds(tester, layoutStart, 'tablet portrait');
      expect(tester.state(find.byType(ReaderView)), same(state));
      expect(testPlayer.backend.calls, calls);
    });

    testWidgets('a window resized to a split screen and back', (tester) async {
      await openTextTabAt(tester, const Size(800, 1280));
      await resizeWindow(tester, const Size(600, 480));
      expectTopHolds(tester, layoutStart, 'split');
      await resizeWindow(tester, const Size(300, 600));
      expectTopHolds(tester, layoutStart, 'narrow');
      await resizeWindow(tester, const Size(800, 1280));
      expectTopHolds(tester, layoutStart, 'back');
    });

    testWidgets('the system text scale changing keeps the place', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(360, 640));
      final state = tester.state(find.byType(ReaderView));
      for (final scale in [1.3, 2.0, 1.0]) {
        await resizeWindow(tester, const Size(360, 640), scale: scale);
        expectTopHolds(tester, layoutStart, 'text scale $scale');
      }
      await resizeWindow(tester, const Size(640, 360), scale: 2);
      expectTopHolds(tester, layoutStart, 'landscape at 200 percent');
      expect(tester.state(find.byType(ReaderView)), same(state));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a scrolled position survives a turn too', (tester) async {
      await openTextTabAt(tester, const Size(360, 640));
      await tester.fling(find.byType(ReaderView), const Offset(0, -600), 1500);
      await settleText(tester);
      final here = readerTop(tester);
      expect(here.blockIndex, greaterThan(12));
      await resizeWindow(tester, const Size(640, 360));
      expectAnchorOnTopLine(tester, here, 'scrolled, in landscape');
      await resizeWindow(tester, const Size(360, 640));
      expectAnchorOnTopLine(tester, here, 'scrolled, back in portrait');
      expect(readerTop(tester), here, reason: 'the very same line again');
    });

    testWidgets('a turn while Cover shows keeps the place for Text', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(360, 640));
      await tapTab(tester, playerTabCoverKey);
      await resizeWindow(tester, const Size(640, 360));
      await tapTab(tester, playerTabTextKey);
      expectTopHolds(tester, layoutStart, 'Cover, turn, Text');
      expect(playerTextScenario.opens, 1);
    });

    testWidgets('the Cover or Text choice survives a turn', (tester) async {
      await openTextTabAt(tester, const Size(360, 640));
      await resizeWindow(tester, const Size(640, 360));
      expect(tabLabel(tester, playerTabTextKey), 'Text, selected');
      await tapTab(tester, playerTabCoverKey);
      await resizeWindow(tester, const Size(360, 640));
      expect(tabLabel(tester, playerTabCoverKey), 'Cover, selected');
      expect(find.byKey(playerCoverKey).hitTestable(), findsOneWidget);
    });

    testWidgets('the Contents sheet stays open through a turn', (tester) async {
      await openTextTabAt(tester, const Size(360, 640));
      await tester.tap(find.byKey(readerContentsButtonKey));
      await settleText(tester);
      expect(find.byKey(readerContentsListKey), findsOneWidget);
      await resizeWindow(tester, const Size(640, 360));
      expect(find.byKey(readerContentsListKey), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Closing it shows the text where it was.
      await tester.tapAt(const Offset(10, 10));
      await settleText(tester);
      expect(find.byKey(readerContentsListKey), findsNothing);
      expectTopHolds(tester, layoutStart, 'after the sheet closed');
      expect(testPlayer.backend.status.isSounding, isTrue);
    });
  });

  group('gestures stay on the header in every layout', () {
    for (final (name, size) in [
      ('landscape phone', const Size(844, 390)),
      ('tablet portrait', const Size(800, 1280)),
      ('tablet landscape', const Size(1280, 800)),
    ]) {
      testWidgets('$name: a drag on the text scrolls it', (tester) async {
        await openTextTabAt(tester, size);
        final before = readerTop(tester);
        await tester.fling(find.byType(ReaderView), const Offset(0, 300), 2000);
        await tester.fling(
          find.byType(ReaderView),
          const Offset(0, -400),
          1500,
        );
        await settleText(tester);
        await tester.fling(find.byType(ReaderView), const Offset(0, 300), 2000);
        await settleText(tester);
        expect(find.byType(FullScreenPlayer), findsOneWidget);
        expect(before.blockIndex, 12);
        expect(tester.takeException(), isNull);
      });

      testWidgets('$name: a swipe down on the header closes the player', (
        tester,
      ) async {
        await openTextTabAt(tester, size);
        final close = tester.getRect(playerHeader);
        final sw = tester.getRect(tabSwitch);
        final x = sw.left > close.right
            ? (close.right + sw.left) / 2
            : close.right + 2;
        await tester.flingFrom(
          Offset(x, close.center.dy),
          const Offset(0, 300),
          1500,
        );
        await tester.pumpAndSettle();
        expect(find.byType(FullScreenPlayer), findsNothing);
      });
    }
  });

  group('the column', () {
    for (final (name, size) in [
      ('12-inch tablet landscape', const Size(1366, 1024)),
      ('12-inch tablet portrait', const Size(1024, 1366)),
      ('11-inch tablet landscape', const Size(1280, 800)),
    ]) {
      testWidgets('$name: at most $layoutMaxLineChars characters, centred', (
        tester,
      ) async {
        await openTextTabAt(tester, size);
        final paragraph = paragraphNamed(tester, 'C1P12S1');
        // The first line ends where the far edge of the first row points.
        final chars = paragraph
            .getPositionForOffset(Offset(paragraph.size.width - 0.5, 4))
            .offset;
        expect(chars, lessThanOrEqualTo(layoutMaxLineChars));
        expect(chars, greaterThan(20), reason: 'a real line');
        final slot = tester.getRect(find.byKey(playerTextSlotKey));
        final box = paragraph.localToGlobal(Offset.zero) & paragraph.size;
        final styles = ReaderTextStyles.of(
          tester.element(find.byType(ReaderView)),
          const ReaderAppearance(typeface: ReaderTypeface.sans),
        );
        expect(
          box.width,
          lessThanOrEqualTo(readerMaxColumn(styles, TextScaler.noScaling) + 1),
        );
        expect(
          ((box.left + box.right) / 2 - slot.center.dx).abs(),
          lessThanOrEqualTo(readerGutterWidth),
          reason: 'centred in the text area',
        );
        expect(box.left, greaterThanOrEqualTo(slot.left));
        expect(box.right, lessThanOrEqualTo(slot.right));
      });
    }

    testWidgets('a wide pane: the chrome sits over the column, centred', (
      tester,
    ) async {
      final rig = ChromeRig(
        FakeReaderSource(layoutChapters()),
        size: const Size(1280, 800),
      );
      await rig.pump(tester);
      final title = tester.getRect(find.byKey(readerChapterTitleKey));
      final contents = tester.getRect(find.byKey(readerContentsButtonKey));
      final appearance = tester.getRect(find.byKey(readerAppearanceButtonKey));
      final styles = ReaderTextStyles.of(
        tester.element(find.byType(ReaderView)),
        const ReaderAppearance(typeface: ReaderTypeface.sans),
      );
      final column = readerMaxColumn(styles, TextScaler.noScaling);
      expect(column, lessThan(1280), reason: 'the pane is wider than a column');
      final row = title.expandToInclude(contents).expandToInclude(appearance);
      expect(row.width, lessThanOrEqualTo(column));
      expect((row.center.dx - 640).abs(), lessThanOrEqualTo(30));
      expect(appearance.right, lessThanOrEqualTo(640 + column / 2));
      final box = paragraphRect(tester, 'C0P0S1');
      expect((box.center.dx - 640).abs(), lessThanOrEqualTo(30));
      expect(box.left, greaterThan(row.left - 1), reason: 'under the title');
    });

    testWidgets('a narrow pane is filled: the chrome keeps its edges', (
      tester,
    ) async {
      final rig = ChromeRig(
        FakeReaderSource(layoutChapters()),
        size: const Size(360, 640),
      );
      await rig.pump(tester);
      final appearance = tester.getRect(find.byKey(readerAppearanceButtonKey));
      expect(appearance.right, greaterThan(360 - 16));
    });
  });

  group('goldens', () {
    final cases = <(String, Size, double)>[
      ('phone_portrait', const Size(360, 640), 1),
      ('phone_landscape', const Size(640, 360), 1),
      ('split_window', const Size(600, 480), 1),
      ('tablet_portrait', const Size(800, 1280), 1),
      ('tablet_landscape', const Size(1280, 800), 1),
    ];
    for (final (name, size, scale) in cases) {
      for (final dark in [true, false]) {
        testWidgets(
          'layout_${name}_${dark ? 'dark' : 'light'}',
          tags: ['golden'],
          (tester) async {
            await openTextTabAt(tester, size, scale: scale, dark: dark);
            await expectLater(
              find.byType(FullScreenPlayer),
              matchesGoldenFile(
                'goldens/layout_${name}_${dark ? 'dark' : 'light'}.png',
              ),
            );
          },
        );
      }
    }
    for (final (name, size) in [
      ('phone_portrait', const Size(360, 640)),
      ('phone_landscape', const Size(640, 360)),
    ]) {
      testWidgets('layout_${name}_text_200', tags: ['golden'], (tester) async {
        await openTextTabAt(tester, size, scale: 2);
        await expectLater(
          find.byType(FullScreenPlayer),
          matchesGoldenFile('goldens/layout_${name}_text_200.png'),
        );
      });
    }
  });
}

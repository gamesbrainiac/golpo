// The Cover / Text switch in the player header and the text slot (task 2.15):
// the switch shows only with a linked text, Text replaces the cover area only,
// playback is untouched, the text owns every vertical drag inside it, and the
// tab is remembered per book. Over a fake reader; the last group uses the real
// companion compositions.
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo/features/player/text/chrome/reader_screen_body.dart';
import 'package:golpo/features/player/text/companion_link_watcher.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/companion_text_wiring_rig.dart';
import '../../../support/device_fixtures.dart';
import '../../../support/player_harness.dart';
import '../../../support/player_text_harness.dart';
import '../../../support/player_ui_harness.dart';
import '../../../theme/font_loader.dart';

void main() {
  setUpAll(loadGolpoFonts);

  group('the switch', () {
    testWidgets('shows with Cover selected when the book has a text', (
      tester,
    ) async {
      await openPlayerWithText(tester);
      expect(tabSwitch, findsOneWidget);
      expect(tabLabel(tester, playerTabCoverKey), 'Cover, selected');
      expect(tabLabel(tester, playerTabTextKey), 'Text');
      expect(find.byKey(playerCoverKey), findsOneWidget);
      expect(readerShowing, isFalse);
      for (final key in [playerTabCoverKey, playerTabTextKey]) {
        expect(
          tester.getSize(find.byKey(key)).height,
          greaterThanOrEqualTo(44),
        );
        expect(tester.getSize(find.byKey(key)).width, greaterThanOrEqualTo(44));
      }
    });

    testWidgets('is absent for a book without a text', (tester) async {
      playerTextScenario.linked = false;
      await openPlayerWithText(tester);
      expect(tabSwitch, findsNothing);
      expect(find.byKey(playerCoverKey), findsOneWidget);
    });

    testWidgets('does not move the close control when it appears', (
      tester,
    ) async {
      playerTextScenario.linked = false;
      await openPlayerWithText(tester);
      final before = tester.getRect(playerHeader);
      final titleBefore = tester.getRect(find.byKey(playerTitleKey));
      setLinked(true);
      await settleText(tester);
      expect(tabSwitch, findsOneWidget);
      expect(tester.getRect(playerHeader), before);
      expect(tester.getRect(find.byKey(playerTitleKey)), titleBefore);
    });

    testWidgets('Text replaces the cover only and playback is untouched', (
      tester,
    ) async {
      await openPlayerWithText(tester);
      final calls = List.of(testPlayer.backend.calls);
      final playing = testPlayer.backend.status.isSounding;
      final rects = {
        for (final k in [
          playerTitleKey,
          playerScrubberKey,
          playerPlayPauseKey,
          playerSpeedKey,
          playerChapterButtonKey,
        ])
          k: tester.getRect(find.byKey(k)),
      };
      final cover = tester.getRect(find.byKey(playerCoverKey));
      await tapTab(tester, playerTabTextKey);
      expect(readerShowing, isTrue);
      expect(find.byKey(playerCoverKey), findsNothing);
      expect(tabLabel(tester, playerTabTextKey), 'Text, selected');
      for (final e in rects.entries) {
        expect(tester.getRect(find.byKey(e.key)), e.value, reason: '${e.key}');
      }
      final slot = tester.getRect(find.byKey(playerTextSlotKey));
      expect(
        slot.width,
        closeTo(rects[playerScrubberKey]!.width, 1),
        reason: 'the whole content width',
      );
      expect(slot.width, greaterThan(cover.width));
      expect(slot.top, closeTo(cover.top, 1), reason: 'from the cover top');
      expect(
        slot.bottom,
        greaterThanOrEqualTo(rects[playerTitleKey]!.bottom),
        reason: 'the reader gets the cover area and the titles area',
      );
      expect(tester.getRect(find.byType(ReaderScreenBody)), slot);
      expect(testPlayer.backend.calls, calls, reason: 'no engine command');
      expect(testPlayer.backend.status.isSounding, playing);
      // The controls still work with Text showing.
      await tester.tap(find.byKey(playerPlayPauseKey));
      await settlePlayer(tester);
      expect(testPlayer.backend.status.isSounding, !playing);
      expect(readerShowing, isTrue);
    });

    testWidgets('switching keeps the reader position and the cover', (
      tester,
    ) async {
      await openPlayerWithText(tester);
      await tapTab(tester, playerTabTextKey);
      await tester.drag(find.byType(ReaderView), const Offset(0, -300));
      await settleText(tester);
      final scrolled = readerScroll(tester);
      expect(scrolled, greaterThan(100));
      await tapTab(tester, playerTabCoverKey);
      expect(find.byKey(playerCoverKey), findsOneWidget);
      expect(readerShowing, isFalse);
      await tapTab(tester, playerTabTextKey);
      expect(readerScroll(tester), scrolled);
    });

    testWidgets('is operable by keyboard and announced once', (tester) async {
      final said = <String>[];
      tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (
            message,
          ) async {
            final map = message as Map<Object?, Object?>;
            if (map['type'] == 'announce') {
              said.add(
                (map['data']! as Map<Object?, Object?>)['message']! as String,
              );
            }
            return null;
          });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler<dynamic>(
              SystemChannels.accessibility,
              null,
            ),
      );
      await openPlayerWithText(tester);
      // Walk the focus to the Text segment and press Enter.
      bool inTextSegment() {
        var found = false;
        FocusManager.instance.primaryFocus?.context?.visitAncestorElements((e) {
          if (e.widget.key == playerTabTextKey) found = true;
          return !found;
        });
        return found;
      }

      for (var i = 0; i < 40 && !inTextSegment(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(inTextSegment(), isTrue, reason: 'the segment takes focus');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settleText(tester);
      expect(readerShowing, isTrue);
      expect(
        said.where((s) => s == tabAnnouncement(PlayerTab.text)),
        hasLength(1),
      );
    });
  });

  group('gestures', () {
    testWidgets('a drag on the text scrolls it and never closes the player', (
      tester,
    ) async {
      await openPlayerWithText(tester);
      await tapTab(tester, playerTabTextKey);
      final view = find.byType(ReaderView);
      // Down at the top: an over-scroll, not a dismissal.
      await tester.fling(view, const Offset(0, 300), 2000);
      await settleText(tester);
      expect(find.byType(FullScreenPlayer), findsOneWidget);
      expect(readerScroll(tester), 0);
      // Scroll below the top, then swipe down inside the text.
      await tester.fling(view, const Offset(0, -400), 1500);
      await settleText(tester);
      final below = readerScroll(tester);
      expect(below, greaterThan(0));
      await tester.fling(view, const Offset(0, 200), 2000);
      await settleText(tester);
      expect(find.byType(FullScreenPlayer), findsOneWidget);
      expect(readerScroll(tester), lessThan(below), reason: 'the text scrolls');
      // And to the far end.
      await tester.fling(view, const Offset(0, -20000), 20000);
      await settleText(tester);
      await tester.fling(view, const Offset(0, 500), 3000);
      await settleText(tester);
      expect(find.byType(FullScreenPlayer), findsOneWidget);
    });

    testWidgets('horizontal swipes on the text do nothing to the player', (
      tester,
    ) async {
      await openPlayerWithText(tester);
      await tapTab(tester, playerTabTextKey);
      final calls = List.of(testPlayer.backend.calls);
      await tester.fling(find.byType(ReaderView), const Offset(300, 0), 2000);
      await tester.fling(find.byType(ReaderView), const Offset(-300, 0), 2000);
      await settleText(tester);
      expect(find.byType(FullScreenPlayer), findsOneWidget);
      expect(readerShowing, isTrue);
      expect(testPlayer.backend.calls, calls);
    });

    testWidgets('a swipe down that starts on the header closes the player', (
      tester,
    ) async {
      await openPlayerWithText(tester);
      await tapTab(tester, playerTabTextKey);
      // Start in the empty part of the header, between close and the switch.
      final close = tester.getRect(playerHeader);
      final sw = tester.getRect(tabSwitch);
      final x = (close.right + sw.left) / 2;
      await tester.flingFrom(
        Offset(x, close.center.dy),
        const Offset(0, 300),
        1500,
      );
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenPlayer), findsNothing);
      expect(find.byKey(miniPlayerOpenKey), findsOneWidget);
    });

    testWidgets('with Cover showing a swipe down closes as before', (
      tester,
    ) async {
      await openPlayerWithText(tester);
      await tester.fling(
        find.byKey(playerTitleKey),
        const Offset(0, 300),
        1500,
      );
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenPlayer), findsNothing);
    });

    testWidgets('Back closes the player (nothing inside the reader to pop)', (
      tester,
    ) async {
      await openPlayerWithText(tester);
      await tapTab(tester, playerTabTextKey);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenPlayer), findsNothing);
    });
  });

  group('remembered per book', () {
    testWidgets('the player reopens on Text, unlinking falls back to Cover', (
      tester,
    ) async {
      await openPlayerWithText(tester);
      await tapTab(tester, playerTabTextKey);
      await tester.tap(find.byKey(playerCloseKey));
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenPlayer), findsNothing);
      await tester.tap(find.byKey(miniPlayerOpenKey));
      await tester.pumpAndSettle();
      await settleText(tester);
      expect(readerShowing, isTrue);
      expect(tabLabel(tester, playerTabTextKey), 'Text, selected');
      setLinked(false);
      await settleText(tester);
      expect(tabSwitch, findsNothing);
      expect(readerShowing, isFalse);
      expect(find.byKey(playerCoverKey), findsOneWidget);
      // Linked again: the tab stays on Cover (the reset was stored).
      setLinked(true);
      await settleText(tester);
      expect(tabLabel(tester, playerTabCoverKey), 'Cover, selected');
    });
  });

  group('layout', () {
    testWidgets('200 percent text at 320 points wraps without clipping', (
      tester,
    ) async {
      useDevice(tester, phone, size: const Size(320, 640), textScale: 2);
      await openPlayerWithText(tester);
      await tapTab(tester, playerTabTextKey);
      expect(tester.takeException(), isNull);
      final window = tester.view.physicalSize;
      final r = tester.getRect(tabSwitch);
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(window.width));
    });

    testWidgets('reading order is header, switch, text, controls', (
      tester,
    ) async {
      await openPlayerWithText(tester);
      await tapTab(tester, playerTabTextKey);
      final close = tester.getTopLeft(playerHeader);
      final sw = tester.getTopLeft(tabSwitch);
      final text = tester.getTopLeft(find.byKey(playerTextSlotKey));
      final play = tester.getTopLeft(find.byKey(playerPlayPauseKey));
      expect(close.dx, lessThan(sw.dx));
      expect(sw.dy, lessThan(text.dy));
      expect(text.dy, lessThan(play.dy));
    });

    testWidgets('landscape gives the reader the left pane', (tester) async {
      useDevice(tester, tablet, landscape: true);
      await openPlayerWithText(tester);
      await tapTab(tester, playerTabTextKey);
      final slot = tester.getRect(find.byKey(playerTextSlotKey));
      final window = tester.view.physicalSize;
      expect(slot.right, lessThanOrEqualTo(window.width / 2));
      expect(slot.height, greaterThan(300));
      expect(tester.getRect(find.byType(ReaderScreenBody)), slot);
    });

    for (final dark in [true, false]) {
      for (final landscape in [false, true]) {
        final name =
            'golden: Text showing, ${dark ? 'dark' : 'light'}, '
            '${landscape ? 'landscape' : 'portrait'}';
        testWidgets(name, tags: ['golden'], (tester) async {
          tester.platformDispatcher.platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
          useDevice(tester, tablet, landscape: landscape);
          await openPlayerWithText(tester);
          await tapTab(tester, playerTabTextKey);
          await expectLater(
            find.byType(FullScreenPlayer),
            matchesGoldenFile(
              'goldens/player_text_${dark ? 'dark' : 'light'}_'
              '${landscape ? 'landscape' : 'portrait'}.png',
            ),
          );
        });
      }
    }

    testWidgets('the reader follows the app theme', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await openPlayerWithText(tester);
      await tapTab(tester, playerTabTextKey);
      Color ground() =>
          Theme.of(tester.element(find.byType(ReaderScreenBody)))
              .scaffoldBackgroundColor;
      final dark = ground();
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(ground(), isNot(dark));
      expect(readerShowing, isTrue);
    });
  });

  group('on the real compositions', () {
    testWidgets('link, switch, scroll, switch back, reopen, unlink', (
      tester,
    ) async {
      final rig = await tester.runAsync(CompanionWiringRig.start);
      addTearDown(() => tester.runAsync(rig!.close));
      await tester.runAsync(rig!.launch);
      final bookId = (await tester.runAsync(() => rig.addBook('Wiring')))!;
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

      // The player's header and cover area over the real providers: the tab
      // store on the real settings table, the real card port and reader.
      Future<void> open() => tester.pumpWidget(
        UncontrolledProviderScope(
          container: rig.container,
          child: MaterialApp(
            theme: GolpoTheme.dark(),
            home: Scaffold(body: _PlayerHost(bookId: bookId)),
          ),
        ),
      );

      // Link a generated EPUB through the card, then open the player.
      await tester.runAsync(() => addThroughCard(rig, bookId));
      await open();
      await until(() => tabSwitch.evaluate().isNotEmpty);
      expect(tabLabel(tester, playerTabCoverKey), 'Cover, selected');

      // Text: the real reader opens the EPUB; scroll it.
      await tester.tap(find.byKey(playerTabTextKey));
      await until(() => find.byType(ReaderView).evaluate().isNotEmpty);
      await until(() => find.text('Chapter One').evaluate().isNotEmpty);
      await until(
        () => find
            .descendant(
              of: find.byType(ReaderView),
              matching: find.byType(Scrollable),
            )
            .evaluate()
            .isNotEmpty,
      );
      await tester.drag(find.byType(ReaderView), const Offset(0, -300));
      await tester.pump(const Duration(milliseconds: 300));
      final scrolled = readerScroll(tester);
      expect(scrolled, greaterThan(100));

      // Cover and back: the position is kept.
      await tester.tap(find.byKey(playerTabCoverKey));
      await tester.pump(const Duration(milliseconds: 300));
      await until(
        () => find.byType(ReaderView).hitTestable().evaluate().isEmpty,
      );
      await tester.tap(find.byKey(playerTabTextKey));
      await until(
        () => find.byType(ReaderView).hitTestable().evaluate().isNotEmpty,
      );
      expect(readerScroll(tester), scrolled);

      // Close and reopen: the tab is remembered.
      await tester.pumpWidget(const SizedBox());
      await open();
      await until(() => find.byType(ReaderView).evaluate().isNotEmpty);
      expect(tabLabel(tester, playerTabTextKey), 'Text, selected');

      // Unlink: back to Cover, no switch.
      await tester.runAsync(
        () => rig.card.unlink(bookId, UnlinkChoice.keepFile),
      );
      await until(() => tabSwitch.evaluate().isEmpty);
      expect(find.byType(ReaderView), findsNothing);
      expect(find.text('COVER'), findsOneWidget);
    });
  });
}

/// The header switch and the cover area of the player, wired like
/// `FullScreenPlayer` wires them (the real player needs an audio engine).
class _PlayerHost extends ConsumerWidget {
  const _PlayerHost({required this.bookId});

  final String bookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(companionLinkWatcherProvider(bookId));
    final tab = ref.watch(effectivePlayerTabProvider(bookId));
    return Column(
      children: [
        if (ref.watch(textSwitchVisibleProvider(bookId)))
          PlayerTabSwitch(
            selected: tab,
            onSelect: (next) => unawaited(
              ref.read(playerTabControllerProvider).select(bookId, next),
            ),
          ),
        SizedBox(
          width: 320,
          height: 320,
          child: PlayerCoverTextSlot(
            bookId: bookId,
            showText: tab == PlayerTab.text,
            cover: const Center(child: Text('COVER')),
          ),
        ),
      ],
    );
  }
}

// The states of the Text slot and the error boundary around it (task 2.16):
// loading, converting, downloading again, file missing, failure with Retry
// and Unlink; a converter that throws, hangs or answers garbage while the
// book plays; Back inside the player; announcements; the small slot at 200
// percent text; goldens. The failure tests run in the real full-screen
// player over the fake audio backend and prove that the backend is called
// with nothing by the failure.
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo/features/player/text/reader/reader_boundary.dart';
import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo/features/player/text/reader/reader_source.dart';
import 'package:golpo/features/player/text/reader/reader_states.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/player_harness.dart';
import '../../../support/player_text_harness.dart';
import '../../../support/player_ui_harness.dart';
import '../../../theme/font_loader.dart';
import 'reader_fixtures.dart';

/// A text whose manifest cannot be read: what a converter answering garbage
/// looks like to the reader.
final class _GarbageSource implements ReaderTextSource {
  @override
  TextManifest get manifest => throw StateError('garbage manifest');

  @override
  Future<TextChapter?> loadChapter(int index) async => null;

  @override
  String? imageFile(String path) => null;
}

void main() {
  setUpAll(() async {
    await loadGolpoFonts();
    installReaderErrorHook();
  });

  const unlinkable = ReaderFailed();

  Widget slot(
    ReaderSlotState state, {
    bool dark = true,
    double scale = 1,
    Size size = const Size(320, 320),
    VoidCallback? onFix,
    VoidCallback? onRetry,
    VoidCallback? onUnlink,
  }) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: Scaffold(
      body: Center(
        child: SizedBox.fromSize(
          size: size,
          child: ReaderStateView(
            state: state,
            onFix: onFix ?? () {},
            onRetry: onRetry ?? () {},
            onUnlink: onUnlink ?? () {},
          ),
        ),
      ),
    ),
  );

  final states = <String, ReaderSlotState>{
    'loading': const ReaderLoading(),
    'converting': const ReaderConverting(0.4),
    'downloading': const ReaderDownloading(fraction: 0.25),
    'missing': const ReaderMissing('Download again'),
    'failed': unlinkable,
  };

  group('the state views', () {
    testWidgets('each says a plain sentence with its actions', (tester) async {
      await tester.pumpWidget(slot(const ReaderConverting(0.4)));
      expect(find.text('Preparing the text, 40 percent'), findsOneWidget);
      expect(find.byKey(readerProgressKey), findsOneWidget);
      await tester.pumpWidget(slot(const ReaderDownloading(fraction: 0.5)));
      expect(find.text('Downloading the text, 50 percent'), findsOneWidget);
      await tester.pumpWidget(slot(const ReaderMissing('Add the file again')));
      expect(find.text('Text file missing'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(readerFixMissingKey),
          matching: find.text('Add the file again'),
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(slot(unlinkable));
      expect(find.text('This text could not be opened'), findsOneWidget);
      expect(find.text('Playback is not affected.'), findsOneWidget);
      expect(find.byKey(readerRetryOpenKey), findsOneWidget);
      expect(find.byKey(readerUnlinkKey), findsOneWidget);
    });

    testWidgets('the headers are semantic headers, the actions 44 points', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(slot(unlinkable));
      expect(
        tester.getSemantics(find.text('This text could not be opened')),
        matchesSemantics(
          label: 'This text could not be opened',
          isHeader: true,
        ),
      );
      for (final key in [readerRetryOpenKey, readerUnlinkKey]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.height, greaterThanOrEqualTo(44));
        expect(size.width, greaterThanOrEqualTo(44));
      }
      handle.dispose();
    });

    for (final entry in states.entries) {
      testWidgets('${entry.key} scrolls instead of overflowing at 200 percent '
          'text on a 320 point phone in a small slot', (tester) async {
        await tester.pumpWidget(
          slot(entry.value, scale: 2, size: const Size(240, 160)),
        );
        expect(tester.takeException(), isNull);
        if (entry.value is! ReaderLoading) {
          expect(find.byType(SingleChildScrollView), findsOneWidget);
        }
      });
    }

    testWidgets('a state change is announced once, progress is not', (
      tester,
    ) async {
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
      await tester.pumpWidget(slot(const ReaderLoading()));
      await tester.pumpWidget(slot(const ReaderConverting(0.1)));
      await tester.pump();
      await tester.pumpWidget(slot(const ReaderConverting(0.5)));
      await tester.pumpWidget(slot(const ReaderConverting(0.9)));
      await tester.pump();
      await tester.pumpWidget(slot(unlinkable));
      await tester.pump();
      expect(said, ['Preparing the text', 'This text could not be opened']);
    });

    for (final dark in [true, false]) {
      for (final entry in states.entries) {
        testWidgets('golden: ${entry.key}, ${dark ? 'dark' : 'light'}', (
          tester,
        ) async {
          await tester.pumpWidget(slot(entry.value, dark: dark));
          await tester.pump(const Duration(milliseconds: 100));
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(
              'goldens/state_${entry.key}_${dark ? 'dark' : 'light'}.png',
            ),
          );
        }, tags: ['golden']);
      }
    }
  });

  group('the boundary', () {
    testWidgets('a build that throws becomes the failure state, Retry builds '
        'again', (tester) async {
      var builds = 0;
      var unlinks = 0;
      var throwNow = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReaderErrorBoundary(
              onUnlink: () => unlinks++,
              child: Builder(
                builder: (context) {
                  builds++;
                  if (throwNow) throw StateError('broken build');
                  return const Text('fine');
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isA<StateError>());
      expect(find.byKey(readerOpenFailedKey), findsOneWidget);
      expect(find.byKey(readerUnlinkKey), findsOneWidget);
      await tester.tap(find.byKey(readerUnlinkKey));
      expect(unlinks, 1);
      final before = builds;
      throwNow = false;
      await tester.tap(find.byKey(readerRetryOpenKey));
      await tester.pump();
      expect(builds, before + 1);
      expect(find.text('fine'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  Future<void> openText(WidgetTester tester) async {
    await openPlayerWithText(tester);
    await tapTab(tester, playerTabTextKey);
  }

  Future<List<Object>> expectPlayerAlive(
    WidgetTester tester,
    List<Object> calls,
  ) async {
    expect(testPlayer.backend.calls, calls, reason: 'no engine command');
    expect(testPlayer.backend.status.isSounding, isTrue);
    // The controls still answer.
    await tester.tap(find.byKey(playerPlayPauseKey));
    await settlePlayer(tester);
    expect(testPlayer.backend.status.isSounding, isFalse);
    await tester.tap(find.byKey(playerPlayPauseKey));
    await settlePlayer(tester);
    expect(testPlayer.backend.status.isSounding, isTrue);
    expect(find.byKey(playerScrubberKey), findsOneWidget);
    return List.of(testPlayer.backend.calls);
  }

  group('failures in the real player, audio playing', () {
    testWidgets('a converter that throws: failure state, audio untouched', (
      tester,
    ) async {
      playerTextScenario.openWith = (_) async => throw StateError('converter');
      await openPlayerWithText(tester);
      final calls = List.of(testPlayer.backend.calls);
      await tapTab(tester, playerTabTextKey);
      expect(find.byKey(readerOpenFailedKey), findsOneWidget);
      expect(find.text('This text could not be opened'), findsOneWidget);
      await tester.pump(const Duration(seconds: 30));
      expect(playerTextScenario.opens, 1, reason: 'no automatic retry loop');
      await expectPlayerAlive(tester, calls);
    });

    testWidgets('a converter that answers with an exception object is the '
        'same', (tester) async {
      playerTextScenario.openWith = (_) async => const ReaderOpenFailed('x');
      await openPlayerWithText(tester);
      final calls = List.of(testPlayer.backend.calls);
      await tapTab(tester, playerTabTextKey);
      expect(find.byKey(readerOpenFailedKey), findsOneWidget);
      await expectPlayerAlive(tester, calls);
    });

    testWidgets('a converter that hangs: converting, then failure after the '
        'stall limit, controls answer throughout', (tester) async {
      final never = Completer<ReaderOpenOutcome>();
      playerTextScenario.openWith = (progress) {
        progress(0.2);
        return never.future;
      };
      await openPlayerWithText(tester);
      List<Object> calls = List.of(testPlayer.backend.calls);
      await tapTab(tester, playerTabTextKey);
      expect(find.text('Preparing the text, 20 percent'), findsOneWidget);
      calls = await expectPlayerAlive(tester, calls);
      await tester.pump(readerOpenStallLimit + const Duration(seconds: 1));
      expect(find.byKey(readerOpenFailedKey), findsOneWidget);
      await expectPlayerAlive(tester, calls);
    });

    testWidgets('a converter that returns garbage: the boundary shows the '
        'failure state', (tester) async {
      playerTextScenario.openWith = (_) async => ReaderOpened(_GarbageSource());
      await openPlayerWithText(tester);
      final calls = List.of(testPlayer.backend.calls);
      await tapTab(tester, playerTabTextKey);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.takeException(), isNotNull);
      expect(find.byKey(readerOpenFailedKey), findsOneWidget);
      expect(find.byKey(readerUnlinkKey), findsOneWidget);
      await expectPlayerAlive(tester, calls);
    });

    testWidgets('playback keeps ticking while the reader fails', (
      tester,
    ) async {
      playerTextScenario.openWith = (_) async => throw StateError('converter');
      await openText(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(FullScreenPlayer)),
      );
      final before = container.read(playbackStateProvider).value!.position;
      testPlayer.clock.advance(const Duration(seconds: 5));
      await settlePlayer(tester);
      final after = container.read(playbackStateProvider).value!.position;
      expect(after, greaterThan(before));
    });
  });

  group('Retry', () {
    testWidgets('opens again once per tap and shows the text on success', (
      tester,
    ) async {
      var fail = true;
      playerTextScenario.openWith = (_) async => fail
          ? throw StateError('converter')
          : ReaderOpened(playerTextScenario.source);
      await openText(tester);
      expect(playerTextScenario.opens, 1);
      await tester.tap(find.byKey(readerRetryOpenKey));
      await settleText(tester);
      expect(playerTextScenario.opens, 2);
      expect(find.byKey(readerOpenFailedKey), findsOneWidget);
      fail = false;
      await tester.tap(find.byKey(readerRetryOpenKey));
      await settleText(tester);
      expect(playerTextScenario.opens, 3);
      expect(readerShowing, isTrue);
    });
  });

  group('Unlink', () {
    setUp(() {});

    testWidgets('asks Keep or Delete, then the slot falls back to Cover', (
      tester,
    ) async {
      playerTextScenario.openWith = (_) async => throw StateError('converter');
      await openText(tester);
      await tester.tap(find.byKey(readerUnlinkKey));
      await tester.pumpAndSettle();
      expect(find.byKey(companionUnlinkDialogKey), findsOneWidget);
      await tester.tap(find.byKey(companionUnlinkKeepKey));
      await tester.pumpAndSettle();
      expect(playerTextScenario.port.calls, ['unlink:keepFile']);
      setLinked(false);
      await settleText(tester);
      expect(find.byKey(playerCoverKey), findsOneWidget);
      expect(tabSwitch, findsNothing);
      expect(testPlayer.backend.status.isSounding, isTrue);
    });

    testWidgets('Cancel unlinks nothing', (tester) async {
      playerTextScenario.openWith = (_) async => throw StateError('converter');
      await openText(tester);
      await tester.tap(find.byKey(readerUnlinkKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(companionUnlinkCancelKey));
      await tester.pumpAndSettle();
      expect(playerTextScenario.port.calls, isEmpty);
      expect(find.byKey(readerOpenFailedKey), findsOneWidget);
    });
  });

  group('file missing', () {
    testWidgets('the fix shows the download, then the text opens', (
      tester,
    ) async {
      final s = playerTextScenario..fileMissing = true;
      var missing = true;
      s.openWith = (_) async =>
          missing ? const ReaderFileMissing() : ReaderOpened(s.source);
      await openText(tester);
      expect(find.text('Text file missing'), findsOneWidget);
      s.port.hold = Completer<void>();
      await tester.tap(find.byKey(readerFixMissingKey));
      await tester.pump();
      s.port.emit(const CardDownloading(fraction: 0.3));
      await settleText(tester);
      s.port.hold!.complete();
      await settleText(tester);
      expect(s.port.calls, ['fix']);
      expect(find.byKey(readerDownloadingKey), findsOneWidget);
      expect(find.text('Downloading the text, 30 percent'), findsOneWidget);
      missing = false;
      s.fileMissing = false;
      setLinked(true);
      await settleText(tester);
      expect(readerShowing, isTrue);
    });
  });

  group('Back inside the player', () {
    testWidgets('with a footnote jump, Back returns inside the reader and the '
        'second Back closes the player', (tester) async {
      playerTextScenario.source = FakeReaderSource(linkBook());
      await openText(tester);
      expect(readerShowing, isTrue);
      await tester.tapOnText(find.textRange.ofSubstring('[7]'));
      await settleText(tester);
      expect(find.byKey(readerBackKey), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settleText(tester);
      expect(find.byType(FullScreenPlayer), findsOneWidget);
      expect(find.byKey(readerBackKey), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenPlayer), findsNothing);
      expect(testPlayer.backend.status.isSounding, isTrue);
    });

    testWidgets('the reader PopScope works inside the player: the Back '
        'control returns the same way', (tester) async {
      playerTextScenario.source = FakeReaderSource(linkBook());
      await openText(tester);
      await tester.tapOnText(find.textRange.ofSubstring('[7]'));
      await settleText(tester);
      await tester.tap(find.byKey(readerBackKey));
      await settleText(tester);
      expect(find.byKey(readerBackKey), findsNothing);
      expect(find.byType(FullScreenPlayer), findsOneWidget);
    });
  });
}

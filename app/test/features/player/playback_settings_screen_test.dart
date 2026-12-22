// The playback settings screen: what each control stores, how it reaches the
// live engine and sessions, and how it reads, at every size.
@Tags(['player-ui'])
library;

import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/playback_settings_screen.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/sleep_timer_providers.dart';
import 'package:golpo/features/player/sleep_timer_text.dart';
import 'package:golpo/features/settings/settings_screen.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/shell_harness.dart';
import '../../theme/font_loader.dart';

Future<void> _pump(
  WidgetTester tester, {
  PlaybackCapabilities capabilities = PlaybackCapabilities.android,
  FakeAudioSessionPort? session,
}) => pumpGolpoApp(
  tester,
  overrides: [
    playbackCapabilitiesProvider.overrideWithValue(capabilities),
    if (session != null) audioSessionPortProvider.overrideWithValue(session),
  ],
);

PlaybackSettingsStore _store(WidgetTester tester) =>
    appContainer(tester).read(playbackSettingsStoreProvider).requireValue;

String _label(WidgetTester tester, Key key) =>
    tester.getSemantics(find.byKey(key)).label;

Future<void> _toggle(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadGolpoFonts);

  group('shake to extend', () {
    testWidgets('is hidden while the app has no shake sensor', (tester) async {
      await _pump(tester);
      await openPlaybackSettings(tester);
      expect(find.byKey(sleepFadeSwitchKey), findsOneWidget);
      expect(find.byKey(shakeToExtendSwitchKey), findsNothing);
      expect(find.text('Shake to extend'), findsNothing);
    });

    testWidgets('is shown when shake is available', (tester) async {
      await pumpGolpoApp(
        tester,
        overrides: [shakeAvailableProvider.overrideWithValue(true)],
      );
      await openPlaybackSettings(tester);
      expect(
        spokenText(nodeOf(tester, shakeToExtendSwitchKey)),
        endsWith('Shake to extend, on'),
      );
    });
  });

  group('reaching the screen', () {
    testWidgets('the Settings tab opens it and back returns', (tester) async {
      await _pump(tester);
      await tester.tap(navDestination('Settings'));
      await tester.pumpAndSettle();
      expect(find.byKey(playbackSettingsRowKey), findsOneWidget);
      await tester.tap(find.byKey(playbackSettingsRowKey));
      await tester.pumpAndSettle();
      expect(find.byKey(skipBackRowKey), findsOneWidget);
      await tester.tap(find.byKey(playbackSettingsBackKey));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
    });
  });

  group('defaults and the step table', () {
    testWidgets('show the defaults and the recorded rewind steps', (
      tester,
    ) async {
      await _pump(tester);
      await openPlaybackSettings(tester);
      expect(_label(tester, skipBackRowKey), 'Skip back, 15 seconds');
      expect(_label(tester, skipForwardRowKey), 'Skip forward, 30 seconds');
      expect(spokenText(nodeOf(tester, smartRewindSwitchKey)), contains('on'));
      expect(spokenText(nodeOf(tester, autoPlaySwitchKey)), endsWith(', on'));
      expect(
        spokenText(nodeOf(tester, mixWithOthersSwitchKey)),
        endsWith('off'),
      );
      expect(spokenText(nodeOf(tester, volumeBoostSwitchKey)), endsWith('off'));
      expect(
        spokenText(nodeOf(tester, bookmarkOnPlaySwitchKey)),
        endsWith(', on'),
      );
      expect(
        spokenText(nodeOf(tester, bookmarkOnSkipSwitchKey)),
        endsWith(', on'),
      );
      expect(
        spokenText(nodeOf(tester, sleepFadeSwitchKey)),
        endsWith('Fade out, on'),
      );
      expect(
        [for (var i = 0; i < 5; i++) _label(tester, smartRewindStepKey(i))],
        [
          'Paused under 10 seconds: no rewind',
          'Paused under 1 minute: 5 seconds',
          'Paused under 10 minutes: 10 seconds',
          'Paused under 1 hour: 15 seconds',
          'Paused longer: 30 seconds',
        ],
      );
      expect(find.byKey(smartRewindStepKey(5)), findsNothing);
    });

    testWidgets('the picker offers every allowed interval', (tester) async {
      await _pump(tester);
      await openPlaybackSettings(tester);
      await tester.tap(find.byKey(skipBackRowKey));
      await tester.pumpAndSettle();
      for (final seconds in allowedSkipSeconds) {
        expect(find.byKey(skipOptionKey(seconds)), findsOneWidget);
      }
      expect(
        tester
            .getSemantics(find.byKey(skipOptionKey(15)))
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
    });
  });

  group('with a book playing, every change reaches the live engine', () {
    testWidgets('skip intervals: engine, store and both players follow', (
      tester,
    ) async {
      await _pump(tester);
      await ensureBookLoaded(tester);
      final engine = appEngine(tester);
      expect(find.byKey(miniPlayerSkipForwardKey), findsOneWidget);

      await openPlaybackSettings(tester);
      await chooseSkipInterval(tester, skipBackRowKey, 20);
      await chooseSkipInterval(tester, skipForwardRowKey, 45);
      expect(engine.skipBackInterval, const Duration(seconds: 20));
      expect(engine.skipForwardInterval, const Duration(seconds: 45));
      expect(await _store(tester).skipBack(), const Duration(seconds: 20));
      expect(await _store(tester).skipForward(), const Duration(seconds: 45));
      expect(_label(tester, skipBackRowKey), 'Skip back, 20 seconds');
      expect(_label(tester, skipForwardRowKey), 'Skip forward, 45 seconds');

      // The mini player sits under the screen and already follows it.
      expect(
        _label(tester, miniPlayerSkipForwardKey),
        'Skip forward 45 seconds',
      );
      expect(
        find.descendant(
          of: find.byKey(miniPlayerSkipForwardKey),
          matching: find.text('45'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(playbackSettingsBackKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(miniPlayerOpenKey));
      await tester.pumpAndSettle();
      expect(_label(tester, playerSkipBackKey), 'Skip back 20 seconds');
      expect(_label(tester, playerSkipForwardKey), 'Skip forward 45 seconds');
      final before = engine.state.position;
      await tester.tap(find.byKey(playerSkipForwardKey));
      await settlePlayer(tester);
      expect(
        engine.state.position - before,
        greaterThanOrEqualTo(const Duration(seconds: 45)),
      );
    });

    testWidgets('the mini player shows the matching icon or number', (
      tester,
    ) async {
      await _pump(tester);
      await ensureBookLoaded(tester);
      final mini = find.byKey(miniPlayerSkipForwardKey);
      IconData? icon() => tester
          .widget<Icon>(find.descendant(of: mini, matching: find.byType(Icon)))
          .icon;
      expect(icon(), Icons.forward_30);
      await appEngine(tester)
          .setSkipForwardInterval(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(icon(), Icons.forward_10);
      expect(
        _label(tester, miniPlayerSkipForwardKey),
        'Skip forward 10 seconds',
      );
      await appEngine(tester)
          .setSkipForwardInterval(const Duration(seconds: 90));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: mini, matching: find.text('90')),
        findsOneWidget,
      );
      expect(
        _label(tester, miniPlayerSkipForwardKey),
        'Skip forward 90 seconds',
      );
    });

    testWidgets('smart rewind switch: engine and store', (tester) async {
      await _pump(tester);
      await ensureBookLoaded(tester);
      await openPlaybackSettings(tester);
      await _toggle(tester, smartRewindSwitchKey);
      expect(appEngine(tester).smartRewind.enabled, isFalse);
      expect((await _store(tester).smartRewind()).enabled, isFalse);
      expect(
        (await _store(tester).smartRewind()).steps,
        SmartRewindPolicy.standard().steps,
      );
      expect(spokenText(nodeOf(tester, smartRewindSwitchKey)), endsWith('off'));
      await _toggle(tester, smartRewindSwitchKey);
      expect(appEngine(tester).smartRewind.enabled, isTrue);
    });

    testWidgets('volume boost: backend volume and store', (tester) async {
      await _pump(tester);
      await ensureBookLoaded(tester);
      await openPlaybackSettings(tester);
      await _toggle(tester, volumeBoostSwitchKey);
      expect(appEngine(tester).volumeBoost, isTrue);
      expect(testPlayer.backend.volume, PlaybackEngine.volumeBoostGain);
      expect(await _store(tester).volumeBoost(), isTrue);
      await _toggle(tester, volumeBoostSwitchKey);
      expect(testPlayer.backend.volume, 1.0);
      expect(await _store(tester).volumeBoost(), isFalse);
    });

    testWidgets('mixing reconfigures the audio session', (tester) async {
      final session = FakeAudioSessionPort();
      await _pump(tester, session: session);
      await ensureBookLoaded(tester);
      expect(session.settings.mixWithOthers, isFalse);
      await openPlaybackSettings(tester);
      await _toggle(tester, mixWithOthersSwitchKey);
      expect(session.settings.mixWithOthers, isTrue);
      expect(await _store(tester).mixWithOthers(), isTrue);
      await _toggle(tester, mixWithOthersSwitchKey);
      expect(session.settings.mixWithOthers, isFalse);
    });
  });

  group('before any book is played', () {
    testWidgets('changes are stored and still hold when the first book loads', (
      tester,
    ) async {
      await _pump(tester);
      await openPlaybackSettings(tester);
      await chooseSkipInterval(tester, skipForwardRowKey, 60);
      await _toggle(tester, autoPlaySwitchKey);
      await _toggle(tester, mixWithOthersSwitchKey);
      await _toggle(tester, volumeBoostSwitchKey);
      await _toggle(tester, smartRewindSwitchKey);
      final store = _store(tester);
      expect(await store.skipForward(), const Duration(seconds: 60));
      expect(await store.autoPlayNext(), isFalse);
      expect(await store.mixWithOthers(), isTrue);
      expect(await store.volumeBoost(), isTrue);
      expect((await store.smartRewind()).enabled, isFalse);

      await tester.tap(find.byKey(playbackSettingsBackKey));
      await tester.pumpAndSettle();
      await tester.tap(navDestination('Library'));
      await tester.pumpAndSettle();
      await ensureBookLoaded(tester);
      final engine = appEngine(tester);
      expect(engine.loadRequested, isTrue);
      expect(engine.skipForwardInterval, const Duration(seconds: 60));
      expect(engine.volumeBoost, isTrue);
      expect(engine.smartRewind.enabled, isFalse);
    });

    testWidgets('the auto-activate window: switch, pickers, restart', (
      tester,
    ) async {
      await _pump(tester);
      await openPlaybackSettings(tester);
      expect(
        spokenText(nodeOf(tester, sleepAutoSwitchKey)),
        contains('Start timer automatically, off'),
      );
      expect(_label(tester, sleepAutoStartRowKey), 'From, 10:00 PM');
      expect(_label(tester, sleepAutoEndRowKey), 'Until, 6:00 AM');
      // Disabled while the switch is off: a tap opens nothing.
      await tester.ensureVisible(find.byKey(sleepAutoStartRowKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(sleepAutoStartRowKey));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);

      await _toggle(tester, sleepAutoSwitchKey);
      expect((await _store(tester).sleepAutoWindow()).enabled, isTrue);
      await tester.tap(find.byKey(sleepAutoStartRowKey));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect((await _store(tester).sleepAutoWindow()).startMinute, 22 * 60);

      await _store(tester).setSleepAutoWindow(
        const SleepTimerWindow(
          enabled: true,
          startMinute: 21 * 60,
          endMinute: 5 * 60,
          duration: Duration(minutes: 45),
        ),
      );
      await restartGolpoApp(tester);
      await openPlaybackSettings(tester);
      expect(_label(tester, sleepAutoStartRowKey), 'From, 9:00 PM');
      expect(_label(tester, sleepAutoEndRowKey), 'Until, 5:00 AM');
      expect(
        spokenText(nodeOf(tester, sleepAutoSwitchKey)),
        contains('Start timer automatically, on'),
      );
    });

    testWidgets('the auto-start length: disabled, validated, saved, followed', (
      tester,
    ) async {
      ensureScreenReader(tester);
      await _pump(tester);
      await openPlaybackSettings(tester);
      expect(
        _label(tester, sleepAutoDurationRowKey),
        'Timer length, 30 minutes',
      );
      final off = nodeOf(tester, sleepAutoDurationRowKey).getSemanticsData();
      expect(off.flagsCollection.isEnabled, Tristate.isFalse);
      await tester.ensureVisible(find.byKey(sleepAutoDurationRowKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(sleepAutoDurationRowKey));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);

      await _toggle(tester, sleepAutoSwitchKey);
      expect(
        nodeOf(
          tester,
          sleepAutoDurationRowKey,
        ).getSemanticsData().flagsCollection.isEnabled,
        Tristate.isTrue,
      );
      Future<void> enter(String text) async {
        await tester.enterText(find.byKey(sleepAutoDurationFieldKey), text);
        await tester.tap(find.byKey(sleepAutoDurationOkKey));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.byKey(sleepAutoDurationRowKey));
      await tester.pumpAndSettle();
      await enter('0');
      expect(find.text('Enter at least 1 minute.'), findsOneWidget);
      await enter('721');
      expect(find.text('Enter at most 720 minutes.'), findsOneWidget);
      await enter('');
      expect(find.text(sleepCustomNotANumber), findsOneWidget);
      expect((await _store(tester).sleepAutoWindow()).duration.inMinutes, 30);
      await enter('45');
      expect(find.byType(Dialog), findsNothing);
      expect((await _store(tester).sleepAutoWindow()).duration.inMinutes, 45);
      expect(
        _label(tester, sleepAutoDurationRowKey),
        'Timer length, 45 minutes',
      );
      final timer = await appContainer(tester).read(sleepTimerProvider.future);
      expect(timer.autoWindow?.duration, const Duration(minutes: 45));
      releaseScreenReader();
    });

    testWidgets('every sleep timer value survives a restart', (tester) async {
      await _pump(tester);
      await openPlaybackSettings(tester);
      await _store(tester).setSleepAutoWindow(
        const SleepTimerWindow(
          enabled: true,
          startMinute: 21 * 60 + 30,
          endMinute: 5 * 60,
          duration: Duration(minutes: 45),
        ),
      );
      await _toggle(tester, sleepFadeSwitchKey);
      await restartGolpoApp(tester);
      await openPlaybackSettings(tester);
      expect(_label(tester, sleepAutoStartRowKey), 'From, 9:30 PM');
      expect(_label(tester, sleepAutoEndRowKey), 'Until, 5:00 AM');
      expect(
        _label(tester, sleepAutoDurationRowKey),
        'Timer length, 45 minutes',
      );
      expect(
        spokenText(nodeOf(tester, sleepAutoSwitchKey)),
        contains('Start timer automatically, on'),
      );
      expect(spokenText(nodeOf(tester, sleepFadeSwitchKey)), 'Fade out, off');
    });

    testWidgets('values survive a restart of the app', (tester) async {
      await _pump(tester);
      await openPlaybackSettings(tester);
      await chooseSkipInterval(tester, skipBackRowKey, 5);
      await _toggle(tester, autoPlaySwitchKey);
      await _toggle(tester, mixWithOthersSwitchKey);
      await _toggle(tester, bookmarkOnPlaySwitchKey);
      await _toggle(tester, sleepFadeSwitchKey);
      expect(await _store(tester).sleepFadeOut(), isFalse);
      expect(await _store(tester).autoBookmarkOnPlay(), isFalse);
      expect(await _store(tester).autoBookmarkOnSkip(), isTrue);
      await restartGolpoApp(tester);
      await openPlaybackSettings(tester);
      expect(
        spokenText(nodeOf(tester, bookmarkOnPlaySwitchKey)),
        endsWith(', off'),
      );
      expect(
        spokenText(nodeOf(tester, bookmarkOnSkipSwitchKey)),
        endsWith(', on'),
      );
      expect(
        spokenText(nodeOf(tester, sleepFadeSwitchKey)),
        endsWith('Fade out, off'),
      );
      expect(_label(tester, skipBackRowKey), 'Skip back, 5 seconds');
      expect(spokenText(nodeOf(tester, autoPlaySwitchKey)), endsWith(', off'));
      expect(
        spokenText(nodeOf(tester, mixWithOthersSwitchKey)),
        endsWith(', on'),
      );
    });
  });

  group('platforms', () {
    testWidgets('volume boost is shown on Android', (tester) async {
      await _pump(tester);
      await openPlaybackSettings(tester);
      expect(find.byKey(volumeBoostSwitchKey), findsOneWidget);
    });

    testWidgets('volume boost is absent on iOS, not disabled', (tester) async {
      await _pump(tester, capabilities: PlaybackCapabilities.ios);
      await openPlaybackSettings(tester);
      expect(find.byKey(volumeBoostSwitchKey), findsNothing);
      expect(find.textContaining('boost'), findsNothing);
      expect(find.byKey(mixWithOthersSwitchKey), findsOneWidget);
    });
  });

  group('layout and accessibility', () {
    final sizes = <(String, Size, bool, double)>[
      ('phone', const Size(390, 844), false, 1.0),
      ('320 wide', const Size(320, 568), false, 1.0),
      ('320 wide at 200 percent text', const Size(320, 568), false, 2.0),
      ('phone at 200 percent text', const Size(390, 844), false, 2.0),
      ('tablet landscape', const Size(1280, 800), true, 1.0),
    ];
    for (final (name, size, landscape, scale) in sizes) {
      testWidgets('$name: nothing overflows and the rows can be reached', (
        tester,
      ) async {
        useDevice(
          tester,
          phone,
          landscape: landscape,
          textScale: scale,
          size: size,
        );
        await _pump(tester);
        await openPlaybackSettings(tester);
        for (final key in [
          skipBackRowKey,
          skipForwardRowKey,
          smartRewindSwitchKey,
          autoPlaySwitchKey,
          bookmarkOnPlaySwitchKey,
          bookmarkOnSkipSwitchKey,
          mixWithOthersSwitchKey,
          volumeBoostSwitchKey,
          sleepFadeSwitchKey,
          sleepAutoSwitchKey,
          sleepAutoStartRowKey,
          sleepAutoEndRowKey,
          sleepAutoDurationRowKey,
        ]) {
          await tester.ensureVisible(find.byKey(key));
          await tester.pump();
          expect(find.byKey(key).hitTestable(), findsOneWidget, reason: '$key');
          expect(
            tester.getSize(find.byKey(key)).height,
            greaterThanOrEqualTo(48),
            reason: '$key',
          );
        }
        await tester.ensureVisible(find.byKey(smartRewindStepKey(4)));
        await tester.pump();
        final last = tester.getRect(find.byKey(smartRewindStepKey(4)));
        expect(last.bottom, lessThanOrEqualTo(size.height));
        expect(last.top, greaterThanOrEqualTo(0));
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.byKey(skipBackRowKey));
        await tester.pump();
        await tester.tap(find.byKey(skipBackRowKey));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final seconds in allowedSkipSeconds) {
          await tester.ensureVisible(find.byKey(skipOptionKey(seconds)));
          await tester.pump();
        }
        expect(tester.takeException(), isNull);
      });
    }

    for (final brightness in Brightness.values) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('guidelines, ${brightness.name} theme at $scale', (
          tester,
        ) async {
          ensureScreenReader(tester);
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          useDevice(tester, phone, textScale: scale);
          await _pump(tester);
          await openPlaybackSettings(tester);
          // The shell's navigation bar items are 44 points (the project's
          // standard), so the 48 point check of the screen's own controls is
          // the size test above; the 44 point guideline covers the whole app.
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          releaseScreenReader();
        });
      }
    }

    testWidgets('switches expose their state and toggle from semantics', (
      tester,
    ) async {
      ensureScreenReader(tester);
      await _pump(tester);
      await openPlaybackSettings(tester);
      final data = nodeOf(tester, autoPlaySwitchKey).getSemanticsData();
      expect(data.label, 'Auto-play next book');
      expect(data.flagsCollection.isToggled, Tristate.isTrue);
      performSemantics(tester, autoPlaySwitchKey, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(
        spokenText(nodeOf(tester, autoPlaySwitchKey)),
        'Auto-play next book, off',
      );
      expect(await _store(tester).autoPlayNext(), isFalse);
      releaseScreenReader();
    });

    testWidgets('tooltips stay out of the semantics', (tester) async {
      ensureScreenReader(tester);
      await _pump(tester);
      await openPlaybackSettings(tester);
      final back = tester
          .getSemantics(find.byKey(playbackSettingsBackKey))
          .getSemanticsData();
      // The control is read once: the tooltip is its one name, not a second
      // label on top of it.
      expect('${back.label}|${back.tooltip}'.split('Back').length, 2);
      releaseScreenReader();
    });
  });
}

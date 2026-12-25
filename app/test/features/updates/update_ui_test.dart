// The open edition's update controls (add-open-distribution task 2.9): the
// banner, the About rows, the Download action and the "Check for updates"
// switch. Every request goes to a fake transport; nothing touches the
// network, a browser or a device.
//
// Regenerate the goldens from `app/` with:
//   fvm flutter test --update-goldens test/features/updates/update_ui_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'dart:ui' show Size, Tristate;

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo/features/settings/about/about_section.dart';
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/features/updates/release_version.dart';
import 'package:golpo/features/updates/releases_transport.dart';
import 'package:golpo/features/updates/update_banner.dart';
import 'package:golpo/features/updates/update_check_policy.dart';
import 'package:golpo/features/updates/update_controller.dart';
import 'package:golpo/features/updates/update_download.dart';
import 'package:golpo/features/updates/update_providers.dart';
import 'package:golpo/features/updates/update_rows.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo/platform/device_abis/device_abis.dart';
import 'package:golpo/platform/external_links/external_link_providers.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/outbound_requests.dart';
import '../../support/shell_harness.dart';
import '../../support/update_check_harness.dart';
import '../../theme/font_loader.dart';

const _download150 =
    'https://github.com/$testReleasesRepo/releases/download/v1.5.0/';

final class _Launcher implements ExternalLinkLauncher {
  final opened = <Uri>[];
  bool answer = true;

  @override
  Future<bool> open(Uri address) async {
    opened.add(address);
    return answer;
  }
}

final class _Abis implements DeviceAbis {
  _Abis(this.abis);
  final List<String> abis;

  @override
  Future<List<String>> supportedAbis() async => abis;
}

/// One app run: the fakes of the update check and what they recorded.
final class _Rig {
  _Rig({
    this.installed = '1.4.0',
    List<String> abis = const ['arm64-v8a', 'armeabi-v7a'],
    List<Object>? script,
  }) : transport = FakeReleasesTransport(
         script ?? [okJson(_release('v1.5.0'))],
       ),
       abiLookup = _Abis(abis);

  final String installed;
  final FakeReleasesTransport transport;
  final _Abis abiLookup;
  final settings = MemorySettingsStore();
  final clock = FakeClock(DateTime.utc(2026, 12, 25, 8, 30));
  final launcher = _Launcher();

  List<Override> get overrides => [
    updateReleasesRepoProvider.overrideWithValue(testReleasesRepo),
    releasesTransportProvider.overrideWithValue(transport),
    updateSettingsProvider.overrideWith((ref) async => settings),
    updateClockProvider.overrideWithValue(clock.call),
    deviceAbisProvider.overrideWithValue(abiLookup),
    updateLocalTimeProvider.overrideWithValue((time) => time),
  ];

  /// Pumps the app on [location] (the first pump is an app start).
  Future<void> start(
    WidgetTester tester, {
    String location = AppRoutes.library,
    bool dark = false,
  }) async {
    tester.platformDispatcher.platformBrightnessTestValue = dark
        ? Brightness.dark
        : Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await pumpGolpoApp(
      tester,
      location: location,
      appInfo: AppInfo(version: installed, buildNumber: '45'),
      overrides: overrides,
      quietUpdates: false,
      externalLinks: externalLinkLauncherProvider.overrideWithValue(launcher),
    );
  }

  /// Closes the app and starts it again on the same stored settings.
  Future<void> restart(WidgetTester tester, {String? location}) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await start(tester, location: location ?? AppRoutes.settings);
  }
}

Map<String, Object?> _release(String tag, {String notes = _notes}) => {
  'tag_name': tag,
  'draft': false,
  'prerelease': false,
  'body': notes,
};

const _notes = '## What is new\n- Chapters can be renamed.\n- Sleep timer.\n';

Future<void> _showRows(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.byKey(updateCheckNowKey),
    200,
    scrollable: find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  // The list builds a little past the screen: bring the rows fully in.
  await tester.ensureVisible(find.byKey(updateCheckNowKey));
  await tester.pumpAndSettle();
}

String _text(WidgetTester tester, Key key) =>
    tester.widget<Text>(find.byKey(key)).data!;

void main() {
  setUpAll(loadGolpoFonts);

  group('the banner', () {
    testWidgets('announces the version with the notes and a Download action', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.start(tester);

      expect(find.byKey(updateBannerKey), findsOneWidget);
      expect(find.text('Version 1.5.0 is available'), findsOneWidget);
      expect(find.textContaining('Chapters can be renamed'), findsOneWidget);
      expect(find.byKey(updateBannerDownloadKey), findsOneWidget);
      expect(rig.transport.requests, hasLength(1));
      // Download is user-initiated: nothing is opened by announcing.
      expect(rig.launcher.opened, isEmpty);
    });

    testWidgets('is not shown when the installed version is current', (
      tester,
    ) async {
      final rig = _Rig(installed: '1.5.0');
      await rig.start(tester);

      expect(find.byKey(updateBannerKey), findsNothing);
    });

    testWidgets('is not shown after a failed or rate-limited check', (
      tester,
    ) async {
      final rig = _Rig(script: [status(429)]);
      await rig.start(tester);

      expect(find.byKey(updateBannerKey), findsNothing);
    });

    testWidgets('Download hands the APK of the first supported ABI to the '
        'browser', (tester) async {
      final rig = _Rig(abis: ['x86', 'x86_64', 'arm64-v8a']);
      await rig.start(tester);
      await tester.tap(find.byKey(updateBannerDownloadKey));
      await tester.pumpAndSettle();

      expect(rig.launcher.opened, [
        Uri.parse('${_download150}golpo-open-1.5.0-x86_64.apk'),
      ]);
    });

    testWidgets('Download takes the universal APK when no ABI matches', (
      tester,
    ) async {
      final rig = _Rig(abis: const []);
      await rig.start(tester);
      await tester.tap(find.byKey(updateBannerDownloadKey));
      await tester.pumpAndSettle();

      expect(rig.launcher.opened, [
        Uri.parse('${_download150}golpo-open-1.5.0-universal.apk'),
      ]);
    });

    testWidgets('a browser that does not open the address is said so', (
      tester,
    ) async {
      final rig = _Rig()..launcher.answer = false;
      await rig.start(tester);
      await tester.tap(find.byKey(updateBannerDownloadKey));
      await tester.pumpAndSettle();

      expect(find.text('Could not open the download'), findsOneWidget);
    });

    testWidgets('dismissing hides it for that version, also after a restart, '
        'but a newer version shows it again', (tester) async {
      final rig = _Rig(script: [okJson(_release('v1.5.0'))]);
      await rig.start(tester);
      await tester.tap(find.byKey(updateBannerDismissKey));
      await tester.pumpAndSettle();
      expect(find.byKey(updateBannerKey), findsNothing);
      expect(rig.settings.values[UpdateControlKeys.dismissed], 'v1.5.0');

      // The next start is within the throttle: the stored answer is used.
      await rig.restart(tester, location: AppRoutes.library);
      expect(find.byKey(updateBannerKey), findsNothing);
      expect(rig.transport.requests, hasLength(1));

      // A day later a newer release is announced again.
      rig.clock.advance(const Duration(hours: 25));
      rig.transport.then(okJson(_release('v1.6.0')));
      await rig.restart(tester, location: AppRoutes.library);
      expect(find.text('Version 1.6.0 is available'), findsOneWidget);
    });

    testWidgets('does not block the screen under it', (tester) async {
      final rig = _Rig();
      await rig.start(tester, location: AppRoutes.settings);

      expect(find.byKey(updateBannerKey), findsOneWidget);
      // The Settings list is still there and scrolls.
      expect(find.text('Settings'), findsWidgets);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('the About rows and the switch', () {
    testWidgets('show the version available, the last check and Download', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.start(tester, location: AppRoutes.settings);
      await _showRows(tester);

      expect(_text(tester, updateStatusKey), 'Version 1.5.0 available');
      expect(
        _text(tester, updateLastCheckedKey),
        startsWith('Last checked Dec 25, 2026'),
      );
      expect(find.byKey(updateRowDownloadKey), findsOneWidget);
      await tester.tap(find.byKey(updateRowDownloadKey));
      await tester.pumpAndSettle();
      expect(rig.launcher.opened.single.path, endsWith('arm64-v8a.apk'));
    });

    testWidgets('say Up to date, and after Check now "You have the latest '
        'version"', (tester) async {
      final rig = _Rig(installed: '1.5.0')..transport.then(status(404));
      await rig.start(tester, location: AppRoutes.settings);
      await _showRows(tester);
      expect(_text(tester, updateStatusKey), 'Up to date');

      await tester.tap(find.byKey(updateCheckNowKey));
      await tester.pumpAndSettle();
      expect(_text(tester, updateStatusKey), 'You have the latest version');
      expect(rig.transport.requests, hasLength(2));
    });

    testWidgets('Check now finds a newer version and the banner follows', (
      tester,
    ) async {
      final rig = _Rig(installed: '1.5.0')
        ..transport.then(okJson(_release('v1.6.0')));
      await rig.start(tester, location: AppRoutes.settings);
      expect(find.byKey(updateBannerKey), findsNothing);
      await _showRows(tester);
      await tester.tap(find.byKey(updateCheckNowKey));
      await tester.pumpAndSettle();

      expect(_text(tester, updateStatusKey), 'Version 1.6.0 available');
      expect(find.byKey(updateBannerKey), findsOneWidget);
    });

    testWidgets('say Could not check right now when offline or rate limited', (
      tester,
    ) async {
      final rig = _Rig(script: [ReleasesTransportFailure.offline]);
      await rig.start(tester, location: AppRoutes.settings);
      await _showRows(tester);

      expect(_text(tester, updateStatusKey), 'Could not check right now');
      expect(find.byKey(updateBannerKey), findsNothing);
    });

    testWidgets('turning the switch off sends no request, also after a '
        'restart, and Check now does nothing', (tester) async {
      final recorder = OutboundRecorder();
      addTearDown(recorder.install());
      final rig = _Rig(script: const []);
      await rig.start(tester, location: AppRoutes.settings);
      // The start-up check ran with no scripted answer: it failed quietly.
      final before = rig.transport.requests.length;
      await _showRows(tester);
      await tester.tap(find.byKey(updateSwitchKey));
      await tester.pumpAndSettle();

      expect(rig.settings.values[UpdateControlKeys.enabled], 'false');
      expect(_text(tester, updateStatusKey), 'Update checks are off');
      final checkNow = tester.widget<TextButton>(find.byKey(updateCheckNowKey));
      expect(checkNow.onPressed, isNull);

      rig.clock.advance(const Duration(days: 3));
      await rig.restart(tester);
      await _showRows(tester);
      await rig.restart(tester, location: AppRoutes.library);
      expect(find.byKey(updateBannerKey), findsNothing);

      expect(rig.transport.requests.length, before);
      expect(recorder.requests, isEmpty);
      expect(recorder.toChannel(ReleasesChannel(testReleasesRepo)), isEmpty);
    });

    testWidgets('turning the switch off hides a shown banner at once', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.start(tester, location: AppRoutes.settings);
      expect(find.byKey(updateBannerKey), findsOneWidget);
      await _showRows(tester);
      await tester.tap(find.byKey(updateSwitchKey));
      await tester.pumpAndSettle();

      expect(find.byKey(updateBannerKey), findsNothing);
      expect(rig.transport.requests, hasLength(1));
    });

    testWidgets('turning the switch back on checks again', (tester) async {
      final rig = _Rig()..settings.values[UpdateControlKeys.enabled] = 'false';
      await rig.start(tester, location: AppRoutes.settings);
      expect(rig.transport.requests, isEmpty);
      await _showRows(tester);
      await tester.tap(find.byKey(updateSwitchKey));
      await tester.pumpAndSettle();

      expect(rig.transport.requests, hasLength(1));
      expect(find.byKey(updateBannerKey), findsOneWidget);
    });

    testWidgets('are absent on iOS, which updates through AltStore', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final rig = _Rig();
      await rig.start(tester, location: AppRoutes.settings);

      expect(find.byKey(updateBannerKey), findsNothing);
      expect(find.byKey(updateSwitchKey), findsNothing);
      expect(rig.transport.requests, isEmpty);
    });

    testWidgets('are absent when the About section is built as the store '
        'edition', (tester) async {
      final rig = _Rig();
      useDevice(tester, phone);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...rig.overrides,
            appInfoProvider.overrideWithValue(testAppInfo),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: AboutSection(flavour: Flavour.store),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Store edition'), findsOneWidget);
      expect(find.byKey(updateSwitchKey), findsNothing);
      expect(find.byKey(updateCheckNowKey), findsNothing);
      expect(rig.transport.requests, isEmpty);
    });
  });

  group('the download address', () {
    final v150 = ReleaseVersion.tryParseTag('v1.5.0')!;

    test('names the asset of the first supported ABI', () {
      expect(chooseUpdateAbi(['arm64-v8a']), 'arm64-v8a');
      expect(chooseUpdateAbi(['x86', 'armeabi-v7a']), 'armeabi-v7a');
      expect(chooseUpdateAbi(['mips', 'x86']), 'universal');
      expect(chooseUpdateAbi(const []), 'universal');
      expect(
        updateDownloadAddress(
          repo: testReleasesRepo,
          version: v150,
          supported: ['armeabi-v7a'],
        ).toString(),
        '${_download150}golpo-open-1.5.0-armeabi-v7a.apk',
      );
    });

    test('is accepted only as HTTPS on the releases host', () {
      bool ok(String address) =>
          isAllowedDownloadAddress(Uri.parse(address), testReleasesRepo);
      expect(ok('${_download150}golpo-open-1.5.0-universal.apk'), isTrue);
      expect(
        ok(
          'http://github.com/$testReleasesRepo/releases/download/'
          'v1.5.0/golpo-open-1.5.0-universal.apk',
        ),
        isFalse,
      );
      expect(
        ok(
          'https://evil.example/$testReleasesRepo/releases/download/'
          'v1.5.0/golpo-open-1.5.0-universal.apk',
        ),
        isFalse,
      );
      expect(
        ok(
          'https://github.com.evil.example/$testReleasesRepo/releases/'
          'download/v1.5.0/golpo-open-1.5.0-universal.apk',
        ),
        isFalse,
      );
      expect(
        ok(
          'https://user@github.com/$testReleasesRepo/releases/download/'
          'v1.5.0/golpo-open-1.5.0-universal.apk',
        ),
        isFalse,
      );
      expect(
        ok(
          'https://github.com:8443/$testReleasesRepo/releases/download/'
          'v1.5.0/golpo-open-1.5.0-universal.apk',
        ),
        isFalse,
      );
      expect(ok('${_download150}golpo-open-1.5.0-universal.apk?x=1'), isFalse);
      expect(
        ok(
          'https://github.com/other/repo/releases/download/v1.5.0/'
          'golpo-open-1.5.0-universal.apk',
        ),
        isFalse,
      );
      expect(ok('${_download150}evil.sh'), isFalse);
      expect(ok('file:///sdcard/golpo-open-1.5.0-universal.apk'), isFalse);
    });

    test('a refused address opens nothing', () async {
      final launcher = _Launcher();
      for (final address in [
        'http://github.com/$testReleasesRepo/releases/download/v1.5.0/'
            'golpo-open-1.5.0-universal.apk',
        'https://evil.example/$testReleasesRepo/releases/download/v1.5.0/'
            'golpo-open-1.5.0-universal.apk',
      ]) {
        expect(
          await openUpdateDownload(
            Uri.parse(address),
            repo: testReleasesRepo,
            launcher: launcher,
          ),
          isFalse,
        );
      }
      expect(launcher.opened, isEmpty);
      expect(
        await openUpdateDownload(
          Uri.parse('${_download150}golpo-open-1.5.0-universal.apk'),
          repo: testReleasesRepo,
          launcher: launcher,
        ),
        isTrue,
      );
    });

    test('the notes summary is short plain text', () {
      expect(notesSummary(_notes), 'What is new Chapters can be renamed.');
      expect(notesSummary(''), '');
      expect(
        notesSummary('x' * 400).length,
        lessThanOrEqualTo(updateNotesSummaryMaxChars),
      );
      expect(notesSummary('a\u202Eb\u0007c'), 'a b c');
    });
  });

  group('accessibility', () {
    testWidgets('the banner is announced with version, notes and Download, '
        'on 48 dp targets', (tester) async {
      final handle = tester.ensureSemantics();
      final rig = _Rig();
      await rig.start(tester);

      final banner = find.bySemanticsLabel(
        RegExp(r'Version 1\.5\.0 is available\. .*Chapters can be renamed'),
      );
      expect(banner, findsOneWidget);
      final download = tester.getSemantics(find.byKey(updateBannerDownloadKey));
      expect(download.label, 'Download version 1.5.0');
      expect(download.getSemanticsData().flagsCollection.isButton, isTrue);
      for (final key in [updateBannerDownloadKey, updateBannerDismissKey]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
      handle.dispose();
    });

    testWidgets('the switch, status and buttons are labelled on 48 dp '
        'targets', (tester) async {
      final handle = tester.ensureSemantics();
      final rig = _Rig();
      await rig.start(tester, location: AppRoutes.settings);
      await _showRows(tester);

      final data = tester
          .getSemantics(find.byKey(updateSwitchKey))
          .getSemanticsData();
      expect(data.label, 'Check for updates');
      expect(data.flagsCollection.isToggled, Tristate.isTrue);
      expect(
        find.bySemanticsLabel(
          RegExp(
            r'Updates: Version 1\.5\.0 available\. '
            r'Last checked Dec 25, 2026',
          ),
        ),
        findsOneWidget,
      );
      expect(
        tester.getSize(find.byKey(updateSwitchKey)).height,
        greaterThanOrEqualTo(48),
      );
      for (final key in [updateCheckNowKey, updateRowDownloadKey]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
      handle.dispose();
    });

    for (final (name, size) in [
      ('320 pt wide', const Size(320, 640)),
      ('800x360', const Size(800, 360)),
    ]) {
      testWidgets('200% text has no overflow, $name', (tester) async {
        useDevice(tester, phone, textScale: 2, size: size);
        final rig = _Rig();
        await rig.start(tester);
        expect(find.byKey(updateBannerKey), findsOneWidget);
        expect(tester.takeException(), isNull);

        await rig.restart(tester, location: AppRoutes.settings);
        await _showRows(tester);
        await tester.tap(find.byKey(updateCheckNowKey));
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('goldens', () {
    for (final (name, dark) in [('light', false), ('dark', true)]) {
      testWidgets('the banner on a phone, $name', tags: ['golden'], (
        tester,
      ) async {
        useDevice(tester, phone);
        final rig = _Rig();
        await rig.start(tester, dark: dark);
        await expectLater(
          find.byKey(updateBannerKey),
          matchesGoldenFile('goldens/update_banner_phone_$name.png'),
        );
      });

      testWidgets(
        'the banner on a tablet in landscape, $name',
        tags: ['golden'],
        (tester) async {
          useDevice(tester, tablet, landscape: true);
          final rig = _Rig();
          await rig.start(tester, dark: dark);
          await expectLater(
            find.byKey(updateBannerKey),
            matchesGoldenFile('goldens/update_banner_tablet_$name.png'),
          );
        },
      );

      testWidgets('the About rows on a phone, $name', tags: ['golden'], (
        tester,
      ) async {
        useDevice(tester, phone);
        final rig = _Rig();
        await rig.start(tester, location: AppRoutes.settings, dark: dark);
        await _showRows(tester);
        await expectLater(
          find.byType(Scaffold).first,
          matchesGoldenFile('goldens/update_rows_phone_$name.png'),
        );
      });

      testWidgets(
        'the About rows on a tablet in landscape, $name',
        tags: ['golden'],
        (tester) async {
          useDevice(tester, tablet, landscape: true);
          final rig = _Rig();
          await rig.start(tester, location: AppRoutes.settings, dark: dark);
          await _showRows(tester);
          await expectLater(
            find.byType(Scaffold).first,
            matchesGoldenFile('goldens/update_rows_tablet_$name.png'),
          );
        },
      );
    }
  });
}

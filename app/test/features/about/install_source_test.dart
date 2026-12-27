@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/about/about_section.dart';
import 'package:golpo/features/settings/about/about_text.dart';
import 'package:golpo/features/settings/about/install_source.dart';
import 'package:golpo/features/settings/about/install_source_providers.dart';
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/features/updates/update_providers.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo/platform/install_source/installer_lookup.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/about_harness.dart';
import '../../support/device_fixtures.dart';
import '../../support/shell_harness.dart' show testAppInfo;

class _FakeLookup implements InstallerLookup {
  _FakeLookup(this.answer);
  final String? answer;
  int calls = 0;

  @override
  Future<String?> installerPackage() async {
    calls++;
    return answer;
  }
}

const _repo = 'someone/golpo-releases';
const _direct = 'Installed directly from a downloaded file.';
const _androidUpdates =
    'Updates are announced in the app and published on the releases page.';
const _iosUpdates = 'Updates arrive through the AltStore source.';
const _address =
    'AltStore source address: '
    'https://raw.githubusercontent.com/$_repo/main/altstore/source.json';

Future<void> _pump(
  WidgetTester tester, {
  required Flavour flavour,
  required TargetPlatform platform,
  required _FakeLookup lookup,
  String? repo = _repo,
}) async {
  applyDevice(tester);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appInfoProvider.overrideWithValue(testAppInfo),
        installerLookupProvider.overrideWithValue(lookup),
        updateReleasesRepoProvider.overrideWithValue(repo),
      ],
      child: MaterialApp(
        theme: GolpoTheme.light(),
        home: Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              child: AboutSection(
                key: const ValueKey('about'),
                flavour: flavour,
                platform: platform,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('mapping', () {
    test('null, empty and malformed names are unknown', () {
      for (final v in [null, '', '  ', 'x', 'a b.c', 'a..b', '1a.b', '<b>.x']) {
        expect(
          installSourceFromPackage(v),
          InstallSource.unknown,
          reason: '$v',
        );
      }
      expect(installSourceFromPackage('a.${'b' * 300}'), InstallSource.unknown);
    });

    test('system installers are a direct install', () {
      for (final v in systemPackageInstallers) {
        expect(installSourceFromPackage(v), InstallSource.direct);
      }
    });

    test('known stores are named, unknown installers by package', () {
      expect(
        installSourceFromPackage('org.fdroid.fdroid'),
        const InstallSource.named('F-Droid'),
      );
      expect(
        installSourceFromPackage('com.example.store'),
        const InstallSource.named('com.example.store'),
      );
    });
  });

  group('channel lookup', () {
    const channel = MethodChannel('test/install_source');
    Future<String?> ask(Future<Object?> Function(MethodCall) handler) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, handler);
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      return ChannelInstallerLookup(channel: channel).installerPackage();
    }

    test('returns the name, null, and null on every failure', () async {
      expect(
        await ask((c) async => 'com.android.vending'),
        'com.android.vending',
      );
      expect(await ask((c) async => null), isNull);
      expect(await ask((c) async => 42), isNull);
      expect(
        await ask((c) async => throw PlatformException(code: 'other')),
        isNull,
      );
      expect(await ask((c) async => throw MissingPluginException()), isNull);
      expect(
        await ChannelInstallerLookup(
          channel: const MethodChannel('test/not_registered'),
        ).installerPackage(),
        isNull,
      );
    });

    test('asks the installer method', () async {
      String? method;
      await ask((c) async {
        method = c.method;
        return null;
      });
      expect(method, 'installer');
    });
  });

  group('open edition, Android', () {
    testWidgets('sideload: installed directly, updates in app and releases', (
      tester,
    ) async {
      final lookup = _FakeLookup('com.google.android.packageinstaller');
      await _pump(
        tester,
        flavour: Flavour.open,
        platform: TargetPlatform.android,
        lookup: lookup,
      );
      expect(find.text(_direct), findsOneWidget);
      expect(find.text(_androidUpdates), findsOneWidget);
      expect(lookup.calls, 1);
    });

    testWidgets('a named store is named', (tester) async {
      await _pump(
        tester,
        flavour: Flavour.open,
        platform: TargetPlatform.android,
        lookup: _FakeLookup('org.fdroid.fdroid'),
      );
      expect(find.text('Installed from F-Droid.'), findsOneWidget);
      expect(find.text(_androidUpdates), findsOneWidget);
    });

    for (final answer in <String?>[null, '', 'not a package']) {
      testWidgets(
        'unknown installer ($answer): no installer line, path shown',
        (tester) async {
          await _pump(
            tester,
            flavour: Flavour.open,
            platform: TargetPlatform.android,
            lookup: _FakeLookup(answer),
          );
          expect(
            find.byKey(const ValueKey('about-install-source')),
            findsNothing,
          );
          expect(find.textContaining('Installed'), findsNothing);
          expect(find.text(_androidUpdates), findsOneWidget);
        },
      );
    }

    testWidgets('semantics labels', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        flavour: Flavour.open,
        platform: TargetPlatform.android,
        lookup: _FakeLookup('com.android.packageinstaller'),
      );
      expect(find.bySemanticsLabel(_direct), findsOneWidget);
      expect(find.bySemanticsLabel(_androidUpdates), findsOneWidget);
      semantics.dispose();
    });
  });

  group('open edition, iOS', () {
    testWidgets('AltStore text and source address, no lookup', (tester) async {
      final lookup = _FakeLookup('com.android.vending');
      await _pump(
        tester,
        flavour: Flavour.open,
        platform: TargetPlatform.iOS,
        lookup: lookup,
      );
      expect(find.text(_iosUpdates), findsOneWidget);
      expect(find.text(_address), findsOneWidget);
      expect(find.byKey(const ValueKey('about-install-source')), findsNothing);
      expect(find.text(_androidUpdates), findsNothing);
      expect(lookup.calls, 0);
    });

    testWidgets('semantics labels', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        flavour: Flavour.open,
        platform: TargetPlatform.iOS,
        lookup: _FakeLookup(null),
      );
      expect(find.bySemanticsLabel(_iosUpdates), findsOneWidget);
      expect(find.bySemanticsLabel(_address), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('no releases repository: no address line', (tester) async {
      await _pump(
        tester,
        flavour: Flavour.open,
        platform: TargetPlatform.iOS,
        lookup: _FakeLookup(null),
        repo: null,
      );
      expect(find.text(_iosUpdates), findsOneWidget);
      expect(find.byKey(const ValueKey('about-source-address')), findsNothing);
    });
  });

  group('store edition', () {
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      testWidgets('shows nothing and makes no lookup (${platform.name})', (
        tester,
      ) async {
        final lookup = _FakeLookup('com.google.android.packageinstaller');
        await _pump(
          tester,
          flavour: Flavour.store,
          platform: platform,
          lookup: lookup,
        );
        expect(lookup.calls, 0);
        expect(
          find.byKey(const ValueKey('about-install-source')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('about-update-path')), findsNothing);
        expect(
          find.byKey(const ValueKey('about-source-address')),
          findsNothing,
        );
        expect(
          aboutTexts(tester).where(
            (t) =>
                t != pluginInstallLine &&
                RegExp(
                  'installed|updates|altstore|releases|github',
                  caseSensitive: false,
                ).hasMatch(t),
          ),
          isEmpty,
        );
      });
    }
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('open ${platform.name}: 200% text on a 320 pt phone', (
      tester,
    ) async {
      device
        ..textScale = 2
        ..sizeOverride = const Size(320, 640);
      await _pump(
        tester,
        flavour: Flavour.open,
        platform: platform,
        lookup: _FakeLookup('org.fdroid.fdroid'),
      );
      expect(tester.takeException(), isNull);
      expect(aboutTextTruncated(tester), isFalse);
      for (final size in aboutActionSizes(tester)) {
        expect(size.height, greaterThanOrEqualTo(48));
      }
    });
  }
}

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/add_plugin_screen.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';
import 'package:golpo/features/plugins/add/install_sources.dart';
import 'package:golpo/features/plugins/add/offered_plugins.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/shell_harness.dart';
import 'add_plugin_test.dart' show AddHost;

class _Recorder {
  final sources = <InstallSource>[];
  final consents = <ConsentHook>[];
  InstallOutcome? outcome = const InstallCancelled(
    InstallCancelReason.declined,
    InstallStage.consent,
  );
}

class _FakeQr implements PluginQrScanner {
  _FakeQr(this.text);
  final String? text;
  @override
  Future<String?> scan() async => text;
}

class _FakePicker implements PluginPackagePicker {
  _FakePicker(this.file);
  final File? file;
  final discarded = <File>[];
  @override
  Future<File?> pick() async => file;
  @override
  Future<void> discard(File file) async => discarded.add(file);
}

/// A source whose address is the URL; never opened by the fake install.
class _UrlSource implements InstallSource {
  _UrlSource(this.url);
  final Uri url;
  @override
  InstallSourceKind get kind => InstallSourceKind.url;
  @override
  String get origin => url.toString();
  @override
  Stream<List<int>> open() => const Stream.empty();
}

Future<_Recorder> _open(
  WidgetTester tester, {
  bool storeSafe = false,
  bool withFetcher = true,
  PluginQrScanner? qr,
  PluginPackagePicker? picker,
}) async {
  final rec = _Recorder();
  await pumpGolpoApp(
    tester,
    location: addPluginLocation,
    overrides: [
      pluginHostPortProvider.overrideWithValue(AddHost(storeSafe: storeSafe)),
      pluginInstallEntryProvider.overrideWith((ref) {
        return PluginInstallEntry(
          storeSafe: ref.watch(pluginStoreSafeProvider),
          consent: (r) async => ConsentDecision.decline,
          urlSource: withFetcher ? _UrlSource.new : null,
          install: (source, consent) async {
            rec
              ..sources.add(source)
              ..consents.add(consent);
            return rec.outcome;
          },
        );
      }),
      pluginQrScannerProvider.overrideWithValue(qr),
      if (picker != null) pluginPackagePickerProvider.overrideWithValue(picker),
    ],
  );
  return rec;
}

String _result(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(installResultKey)).data!;

Future<void> _enterAndInstall(WidgetTester tester, String url) async {
  await tester.enterText(find.byKey(installUrlFieldKey), url);
  await tester.ensureVisible(find.byKey(installUrlButtonKey));
  await tester.tap(find.byKey(installUrlButtonKey));
  await tester.pumpAndSettle();
}

void main() {
  const forcedSafe = golpoStoreSafe;

  group('store flavour', () {
    testWidgets('shows no link, QR or file option', (tester) async {
      await _open(tester, storeSafe: true, qr: _FakeQr('https://x.test/a'));
      expect(find.byKey(offeredPluginsKey), findsOneWidget);
      expect(find.byKey(addPluginRestoreKey), findsNothing);
      expect(find.byKey(addPluginLinkAreaKey), findsNothing);
      expect(find.byKey(installUrlFieldKey), findsNothing);
      expect(find.byKey(installQrButtonKey), findsNothing);
      expect(find.byKey(installFileButtonKey), findsNothing);
    });

    test('a file shared in safe mode is declined without reading it', () async {
      final seen = <InstallSource>[];
      final entry = PluginInstallEntry(
        storeSafe: true,
        consent: (r) async => ConsentDecision.decline,
        install: (s, c) async {
          seen.add(s);
          return null;
        },
      );
      final file = File('/nonexistent/store.golpo');
      final result = await entry.installFromFile(file);
      expect(
        result.message,
        "Installing plugins from files isn't available in this version",
      );
      final link = await entry.installFromUrl('https://x.test/a.golpo');
      expect(
        link.message,
        "Installing plugins from links isn't available in this version",
      );
      expect(seen, isEmpty);
    });
  });

  group('sideload flavour', skip: forcedSafe, () {
    testWidgets('a package URL goes to the host install with consent', (
      tester,
    ) async {
      final rec = await _open(tester);
      await _enterAndInstall(tester, ' https://plugins.example.org/a.golpo ');
      expect(rec.sources, hasLength(1));
      expect(rec.sources.single.kind, InstallSourceKind.url);
      expect(rec.sources.single.origin, 'https://plugins.example.org/a.golpo');
      expect(_result(tester), contains('cancelled'));
    });

    testWidgets('a non-HTTPS link is refused and nothing is requested', (
      tester,
    ) async {
      final rec = await _open(tester);
      await _enterAndInstall(tester, 'http://plugins.example.test/store.golpo');
      expect(rec.sources, isEmpty);
      expect(
        _result(tester),
        'Plugins can only be downloaded over a secure connection',
      );
    });

    testWidgets('a refusal from the installer is shown in plain words', (
      tester,
    ) async {
      final rec = await _open(tester);
      rec.outcome = const SourceNotAllowed(InstallSourceKind.url);
      await _enterAndInstall(tester, 'https://plugins.example.org/a.golpo');
      expect(_result(tester), linkInstallUnavailableMessage);
    });

    test('the default URL source downloads through the package fetcher', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final factory = container.read(pluginUrlSourceFactoryProvider);
      final source = factory!(
        Uri.parse('https://plugins.example.org/a.golpo?token=s3cr3t'),
      );
      expect(source, isA<UrlPackageSource>());
      expect(source.kind, InstallSourceKind.url);
      expect(source.origin, 'https://plugins.example.org/a.golpo');
    });

    testWidgets('without a package fetcher the link says it is not ready', (
      tester,
    ) async {
      final rec = await _open(tester, withFetcher: false);
      await _enterAndInstall(tester, 'https://plugins.example.org/a.golpo');
      expect(rec.sources, isEmpty);
      expect(_result(tester), linkInstallNotReadyMessage);
    });

    testWidgets('no QR control until a scanner is available', (tester) async {
      await _open(tester);
      expect(find.byKey(installQrButtonKey), findsNothing);
      expect(find.byKey(installUrlButtonKey), findsOneWidget);
      expect(find.byKey(installFileButtonKey), findsOneWidget);
    });

    testWidgets('a scanned QR code takes the URL path', (tester) async {
      final rec = await _open(
        tester,
        qr: _FakeQr('https://plugins.example.org/mock-store.golpo'),
      );
      await tester.ensureVisible(find.byKey(installQrButtonKey));
      await tester.tap(find.byKey(installQrButtonKey));
      await tester.pumpAndSettle();
      expect(rec.sources.single.origin, endsWith('mock-store.golpo'));
      expect(rec.sources.single.kind, InstallSourceKind.url);
    });

    testWidgets('a scanned non-HTTPS code is refused', (tester) async {
      final rec = await _open(tester, qr: _FakeQr('http://x.test/a.golpo'));
      await tester.ensureVisible(find.byKey(installQrButtonKey));
      await tester.tap(find.byKey(installQrButtonKey));
      await tester.pumpAndSettle();
      expect(rec.sources, isEmpty);
      expect(_result(tester), insecureLinkMessage);
    });

    testWidgets('a picked package file is installed and the copy removed', (
      tester,
    ) async {
      final file = File('picked/mock-store.golpo');
      final picker = _FakePicker(file);
      final rec = await _open(tester, picker: picker);
      await tester.ensureVisible(find.byKey(installFileButtonKey));
      await tester.tap(find.byKey(installFileButtonKey));
      await tester.pumpAndSettle();
      expect(rec.sources.single.kind, InstallSourceKind.file);
      expect(rec.sources.single.origin, 'mock-store.golpo');
      expect(picker.discarded, [file]);
    });

    testWidgets('backing out of the picker installs nothing', (tester) async {
      final rec = await _open(tester, picker: _FakePicker(null));
      await tester.ensureVisible(find.byKey(installFileButtonKey));
      await tester.tap(find.byKey(installFileButtonKey));
      await tester.pumpAndSettle();
      expect(rec.sources, isEmpty);
      expect(find.byKey(installResultKey), findsNothing);
    });

    test('an unstarted host says plugins could not start', () async {
      final entry = PluginInstallEntry(
        storeSafe: false,
        consent: (r) async => ConsentDecision.decline,
        install: (s, c) async => null,
      );
      final result = await entry.installFromFile(File('a.golpo'));
      expect(result.message, installHostUnavailableMessage);
    });
  });
}

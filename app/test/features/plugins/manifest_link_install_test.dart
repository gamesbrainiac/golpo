// Installing from a manifest link (task 6.15 of add-plugin-runtime; spec
// "Install from a manifest link or manifest file", "Manifest-link installs keep
// trust, consent and updates unchanged"): the link field recognises a
// `manifest.json` link, the consent sheet names the link, the update check
// and the unverified warning, the two manifest messages are shown with
// semantics, and a repository release with only a manifest and bundle installs
// through the app. No network: the sources and the install are fakes.
// Regenerate the goldens from `app/` with:
//   fvm flutter test --update-goldens test/features/plugins/manifest_link_install_test.dart

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';
import 'package:golpo/features/plugins/add/install_sources.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

const _link = 'https://cdn.example.org/acme/store-plugin/manifest.json';
const _repo = 'https://github.com/acme/store-plugin';

class _Rig {
  final installed = <InstallSource>[];
  final manifestLinks = <Uri>[];
  final packageLinks = <Uri>[];
  InstallOutcome? outcome = const InstallCancelled(
    InstallCancelReason.declined,
    InstallStage.consent,
  );
}

class _Lookup implements PluginRepositoryLookup {
  _Lookup(this.release);
  final RepositoryRelease release;

  @override
  Future<RepositoryRelease> latestRelease(RepositoryAddress address) async =>
      release;

  @override
  InstallSource source(RepositoryRelease release, ReleaseAsset asset) =>
      release.source(asset, PackageFetcher());
}

PluginInstallEntry _entry(
  _Rig rig, {
  bool withManifest = true,
  bool storeSafe = false,
  PluginRepositoryLookup? repository,
}) => PluginInstallEntry(
  storeSafe: storeSafe,
  consent: (r) async => ConsentDecision.decline,
  urlSource: (url) {
    rig.packageLinks.add(url);
    return UrlPackageSource(url.toString(), fetcher: PackageFetcher());
  },
  manifestSource: withManifest
      ? (url) {
          rig.manifestLinks.add(url);
          return ManifestLinkSource(url.toString(), fetcher: PackageFetcher());
        }
      : null,
  repository: repository,
  install: (source, consent) async {
    rig.installed.add(source);
    return rig.outcome;
  },
);

Future<void> _pump(
  WidgetTester tester,
  PluginInstallEntry entry, {
  bool dark = true,
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [pluginInstallEntryProvider.overrideWithValue(entry)],
      child: MaterialApp(
        theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
        debugShowCheckedModeBanner: false,
        builder: (context, page) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: page!,
        ),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: RepaintBoundary(
              key: ValueKey('golden-area'),
              child: ColoredBox(
                color: Colors.transparent,
                child: InstallSourceControls(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _enter(WidgetTester tester, String link) async {
  await tester.enterText(find.byKey(installUrlFieldKey), link);
  await tester.tap(find.byKey(installUrlButtonKey));
  await tester.pumpAndSettle();
}

String _result(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(installResultKey)).data!;

PackageInvalid _invalid(PackageErrorCode code) =>
    PackageInvalid([PackageError(code)], unpacked: true);

ConsentRequest _consent() {
  final parsed = PluginManifest.fromJson({
    'id': 'org.example.store',
    'name': 'Mock Store',
    'version': '1.2.0',
    'author': {'name': 'Example Author'},
    'description': 'Finds audiobooks.',
    'apiVersion': '1.0',
    'capabilities': ['search'],
    'permissions': {
      'network': ['api.mockstore.test'],
      'secureStorage': false,
    },
    'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
  });
  final manifest = switch (parsed) {
    ManifestParsed(:final manifest) => manifest,
    _ => fail('manifest refused: ${parsed.errors}'),
  };
  return ConsentRequest.of(
    manifest: manifest,
    trust: TrustLevel.unverified,
    signer: null,
    source: ManifestLinkSource(_link, fetcher: PackageFetcher()),
  );
}

Future<void> _pumpSheet(
  WidgetTester tester, {
  bool dark = true,
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
      debugShowCheckedModeBanner: false,
      builder: (context, page) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: page!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            key: const ValueKey('open'),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              builder: (_) =>
                  ConsentSheet(request: _consent(), onAccept: () {}),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('open')));
  await tester.pumpAndSettle();
}

void main() {
  const forcedSafe = golpoStoreSafe;

  group('manifest link install', skip: forcedSafe, () {
    testWidgets('a manifest link installs through the manifest source', (
      tester,
    ) async {
      final rig = _Rig();
      await _pump(tester, _entry(rig));
      await _enter(tester, ' $_link ');
      expect(rig.manifestLinks, [Uri.parse(_link)]);
      expect(rig.packageLinks, isEmpty);
      expect(rig.installed.single, isA<ManifestLinkSource>());
      expect(rig.installed.single.kind, InstallSourceKind.url);
      expect(rig.installed.single.origin, _link);
    });

    testWidgets('a package link still installs through the package source', (
      tester,
    ) async {
      final rig = _Rig();
      await _pump(tester, _entry(rig));
      await _enter(tester, 'https://cdn.example.org/a/store.golpo');
      expect(rig.manifestLinks, isEmpty);
      expect(rig.packageLinks, hasLength(1));
    });

    testWidgets('a link that is not HTTPS is refused before any source', (
      tester,
    ) async {
      final rig = _Rig();
      await _pump(tester, _entry(rig));
      await _enter(tester, 'http://cdn.example.org/manifest.json');
      expect(_result(tester), insecureLinkMessage);
      expect(rig.manifestLinks, isEmpty);
      expect(rig.installed, isEmpty);
    });

    testWidgets('without a manifest source nothing is requested', (
      tester,
    ) async {
      final rig = _Rig();
      await _pump(tester, _entry(rig, withManifest: false));
      await _enter(tester, _link);
      expect(_result(tester), linkInstallNotReadyMessage);
      expect(rig.installed, isEmpty);
    });

    testWidgets('the recognition rule ignores the query and the case', (
      tester,
    ) async {
      expect(isManifestLink(Uri.parse('$_link?v=2')), isTrue);
      expect(isManifestLink(Uri.parse('https://x.test/Manifest.JSON')), isTrue);
      expect(
        isManifestLink(Uri.parse('https://x.test/my-manifest.json')),
        isFalse,
      );
      expect(
        isManifestLink(Uri.parse('https://x.test/manifest.json/a')),
        isFalse,
      );
      expect(isManifestLink(Uri.parse('https://x.test/')), isFalse);
    });

    testWidgets('bundle missing is shown plainly and installs nothing', (
      tester,
    ) async {
      final rig = _Rig()
        ..outcome = _invalid(PackageErrorCode.packageBundleMissing);
      await _pump(tester, _entry(rig));
      await _enter(tester, _link);
      expect(_result(tester), bundleMissingMessage);
      expect(
        _result(tester),
        'The plugin file named in this manifest was not found next to it',
      );
    });

    testWidgets('bundle on another host is shown plainly', (tester) async {
      final rig = _Rig()
        ..outcome = _invalid(PackageErrorCode.packageBundleOtherHost);
      await _pump(tester, _entry(rig));
      await _enter(tester, _link);
      expect(
        _result(tester),
        'The plugin file must be hosted next to its manifest',
      );
    });
  });

  group('repository release with only a manifest', skip: forcedSafe, () {
    testWidgets('installs through the app from the manifest asset', (
      tester,
    ) async {
      final rig = _Rig();
      final release = RepositoryRelease(
        address: RepositoryAddress.tryParse(_repo)!,
        tag: 'v1.3.0',
        unpacked: true,
        assets: const [
          ReleaseAsset(
            name: 'manifest.json',
            url:
                'https://github.com/acme/store-plugin/releases/download/'
                'v1.3.0/manifest.json',
          ),
        ],
      );
      await _pump(tester, _entry(rig, repository: _Lookup(release)));
      await _enter(tester, _repo);
      expect(rig.installed, hasLength(1));
      expect(rig.installed.single, isA<RepositoryManifestSource>());
      expect(rig.installed.single.kind, InstallSourceKind.repo);
      expect(rig.installed.single.origin, _repo);
      expect(rig.manifestLinks, isEmpty);
    });
  });

  group('store builds', () {
    test('a manifest link is refused and no source is built', () async {
      final rig = _Rig();
      final result = await _entry(rig, storeSafe: true).installFromUrl(_link);
      expect(result.message, linkInstallUnavailableMessage);
      expect(rig.manifestLinks, isEmpty);
      expect(rig.installed, isEmpty);
    });

    test('there is no manifest source when the build is store-safe', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(
        container.read(pluginManifestSourceFactoryProvider),
        forcedSafe ? isNull : isNotNull,
      );
    });
  });

  group('consent sheet', () {
    testWidgets('names the link, the update check and the warning', (
      tester,
    ) async {
      await _pumpSheet(tester);
      expect(
        tester.widget<Text>(find.byKey(consentManifestKey)).data,
        'From the manifest link $_link',
      );
      expect(find.byKey(consentRepositoryKey), findsNothing);
      expect(
        find.text(consentUpdateCheckLine(_link), findRichText: true),
        findsOneWidget,
      );
      expect(find.text(consentUnverifiedWarning), findsOneWidget);
      expect(find.byKey(consentRiskKey), findsOneWidget);
    });

    testWidgets('large text has no overflow', (tester) async {
      await _pumpSheet(tester, textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });

  group('accessibility', skip: forcedSafe, () {
    testWidgets('the manifest messages have labels', (tester) async {
      final handle = tester.ensureSemantics();
      final rig = _Rig()
        ..outcome = _invalid(PackageErrorCode.packageBundleMissing);
      await _pump(tester, _entry(rig));
      await _enter(tester, _link);
      expect(
        tester.getSemantics(find.byKey(installResultKey)).label,
        '$manifestInstallFailedLabel. $bundleMissingMessage',
      );
      rig.outcome = _invalid(PackageErrorCode.packageBundleOtherHost);
      await _enter(tester, _link);
      expect(
        tester.getSemantics(find.byKey(installResultKey)).label,
        '$manifestInstallFailedLabel. $bundleOtherHostMessage',
      );
      handle.dispose();
    });

    testWidgets('large text on a small phone has no overflow', (tester) async {
      final rig = _Rig()
        ..outcome = _invalid(PackageErrorCode.packageBundleOtherHost);
      await _pump(tester, _entry(rig), textScale: 2);
      await _enter(tester, _link);
      expect(tester.takeException(), isNull);
    });
  });

  group('goldens', skip: forcedSafe, () {
    for (final (name, dark) in [('dark', true), ('light', false)]) {
      for (final (state, code) in [
        ('bundle_missing', PackageErrorCode.packageBundleMissing),
        ('other_host', PackageErrorCode.packageBundleOtherHost),
      ]) {
        testWidgets('$state in $name theme', tags: ['golden'], (tester) async {
          final rig = _Rig()..outcome = _invalid(code);
          await _pump(tester, _entry(rig), dark: dark);
          await _enter(tester, _link);
          await expectLater(
            find.byKey(const ValueKey('golden-area')),
            matchesGoldenFile('goldens/manifest_link_${state}_$name.png'),
          );
        });
      }

      testWidgets('consent sheet in $name theme', tags: ['golden'], (
        tester,
      ) async {
        await _pumpSheet(tester, dark: dark);
        await expectLater(
          find.byKey(consentSheetKey),
          matchesGoldenFile('goldens/manifest_link_consent_$name.png'),
        );
      });
    }
  });
}

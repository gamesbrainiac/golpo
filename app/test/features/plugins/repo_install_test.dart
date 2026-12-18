// Installing from a repository address (task 6.13 of add-plugin-runtime; spec
// "Install from a repository address", "Update source disclosed"): the chooser
// for several packages, the not-found, not-a-repository and try-again states,
// and the consent sheet naming the repository and release. No network: the
// lookup and the install are fakes. Regenerate the goldens from `app/` with:
//   fvm flutter test --update-goldens test/features/plugins/repo_install_test.dart

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';
import 'package:golpo/features/plugins/add/install_sources.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

const _repo = 'https://github.com/acme/store-plugin';
const _two = [
  ReleaseAsset(name: 'store-a.golpo', url: 'https://x.test/store-a.golpo'),
  ReleaseAsset(name: 'store-b.golpo', url: 'https://x.test/store-b.golpo'),
];

RepositoryRelease _release(List<ReleaseAsset> assets) => RepositoryRelease(
  address: RepositoryAddress.tryParse(_repo)!,
  tag: 'v1.2.0',
  assets: assets,
);

class _Lookup implements PluginRepositoryLookup {
  _Lookup(this.answers);

  /// Each call takes the next answer; the last one repeats.
  final List<Object> answers;
  var calls = 0;

  @override
  Future<RepositoryRelease> latestRelease(RepositoryAddress address) async {
    final answer = answers[calls < answers.length ? calls : answers.length - 1];
    calls++;
    if (answer is RepositoryLookupFailure) {
      throw RepositoryLookupException(answer);
    }
    return answer as RepositoryRelease;
  }

  @override
  InstallSource source(RepositoryRelease release, ReleaseAsset asset) =>
      release.source(asset, PackageFetcher());
}

class _Rig {
  final installed = <InstallSource>[];
  InstallOutcome? outcome = const InstallCancelled(
    InstallCancelReason.declined,
    InstallStage.consent,
  );
}

PluginInstallEntry _entry(_Rig rig, PluginRepositoryLookup? lookup) =>
    PluginInstallEntry(
      storeSafe: false,
      consent: (r) async => ConsentDecision.decline,
      urlSource: (url) => throw StateError('not a package link: $url'),
      repository: lookup,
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
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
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
  final release = _release([_two.first]);
  return ConsentRequest.of(
    manifest: manifest,
    trust: TrustLevel.unverified,
    signer: null,
    source: release.source(release.assets.single, PackageFetcher()),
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

  group('repository install', skip: forcedSafe, () {
    testWidgets('one package installs from the repository source', (
      tester,
    ) async {
      final rig = _Rig();
      final lookup = _Lookup([
        _release([_two.first]),
      ]);
      await _pump(tester, _entry(rig, lookup));
      await _enter(tester, ' $_repo ');
      expect(lookup.calls, 1);
      expect(rig.installed, hasLength(1));
      expect(rig.installed.single.kind, InstallSourceKind.repo);
      expect(rig.installed.single.origin, _repo);
    });

    testWidgets('several packages are listed by file name and one is chosen', (
      tester,
    ) async {
      final rig = _Rig();
      await _pump(tester, _entry(rig, _Lookup([_release(_two)])));
      await _enter(tester, _repo);
      expect(rig.installed, isEmpty, reason: 'nothing before the choice');
      expect(find.byKey(installChooserKey), findsOneWidget);
      expect(find.text('store-a.golpo'), findsOneWidget);
      expect(find.text('store-b.golpo'), findsOneWidget);
      expect(_result(tester), contains('more than one package'));
      await tester.tap(find.byKey(installChoiceKey('store-b.golpo')));
      await tester.pumpAndSettle();
      expect(rig.installed, hasLength(1));
      expect(rig.installed.single.kind, InstallSourceKind.repo);
      expect(
        (rig.installed.single as RepositoryPackageSource).asset.name,
        'store-b.golpo',
      );
      expect(find.byKey(installChooserKey), findsNothing);
    });

    testWidgets('no package says so in plain words and installs nothing', (
      tester,
    ) async {
      final rig = _Rig();
      await _pump(
        tester,
        _entry(rig, _Lookup([RepositoryLookupFailure.noPackage])),
      );
      await _enter(tester, _repo);
      expect(
        _result(tester),
        "No Golpo plugin was found in this repository's latest release",
      );
      expect(find.byKey(installRetryKey), findsNothing);
      expect(rig.installed, isEmpty);
    });

    testWidgets('an unavailable lookup offers Try again, which asks again', (
      tester,
    ) async {
      final rig = _Rig();
      final lookup = _Lookup([
        RepositoryLookupFailure.unavailable,
        _release([_two.first]),
      ]);
      await _pump(tester, _entry(rig, lookup));
      await _enter(tester, _repo);
      expect(_result(tester), contains('could not be checked right now'));
      expect(find.byKey(installRetryKey), findsOneWidget);
      expect(rig.installed, isEmpty);
      await tester.tap(find.byKey(installRetryKey));
      await tester.pumpAndSettle();
      expect(lookup.calls, 2);
      expect(rig.installed, hasLength(1));
      expect(find.byKey(installRetryKey), findsNothing);
    });

    testWidgets('a link that is neither a package nor a repository explains', (
      tester,
    ) async {
      final rig = _Rig()
        ..outcome = PackageInvalid(const [
          PackageError(PackageErrorCode.packageUnreadable),
        ]);
      final entry = PluginInstallEntry(
        storeSafe: false,
        consent: (r) async => ConsentDecision.decline,
        urlSource: (url) =>
            UrlPackageSource(url.toString(), fetcher: PackageFetcher()),
        repository: _Lookup([_release(_two)]),
        install: (source, consent) async => rig.outcome,
      );
      await _pump(tester, entry);
      await _enter(tester, 'https://github.com/acme');
      expect(_result(tester), acceptedLinksMessage);
      expect(find.byKey(installRetryKey), findsNothing);
    });

    testWidgets('a lookup refusal from the host install shows the same words', (
      tester,
    ) async {
      final rig = _Rig()
        ..outcome = const RepositoryLookupRefused(
          RepositoryLookupFailure.unavailable,
        );
      await _pump(
        tester,
        PluginInstallEntry(
          storeSafe: false,
          consent: (r) async => ConsentDecision.decline,
          urlSource: (url) =>
              UrlPackageSource(url.toString(), fetcher: PackageFetcher()),
          repository: _Lookup([_release(_two)]),
          install: (source, consent) async => rig.outcome,
        ),
      );
      await _enter(tester, 'https://plugins.example.org/a.golpo');
      expect(_result(tester), repositoryUnavailableMessage);
      expect(find.byKey(installRetryKey), findsOneWidget);
    });
  });

  group('store builds', () {
    test('a repository address is refused without a lookup', () async {
      final lookup = _Lookup([_release(_two)]);
      final entry = PluginInstallEntry(
        storeSafe: true,
        consent: (r) async => ConsentDecision.decline,
        repository: lookup,
        install: (s, c) async => fail('nothing may be installed'),
      );
      final result = await entry.installFromUrl(_repo);
      expect(result.message, linkInstallUnavailableMessage);
      expect(lookup.calls, 0);
    });

    test('there is no resolver when the build is store-safe', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(
        container.read(pluginRepositoryLookupProvider),
        forcedSafe ? isNull : isNotNull,
      );
    });
  });

  group('consent sheet', () {
    testWidgets('names the repository, the release and the update check', (
      tester,
    ) async {
      await _pumpSheet(tester);
      expect(
        tester.widget<Text>(find.byKey(consentRepositoryKey)).data,
        'From the repository acme/store-plugin, release 1.2.0',
      );
      expect(
        find.text(consentUpdateCheckLine(_repo), findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('large text has no overflow', (tester) async {
      await _pumpSheet(tester, textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });

  group('accessibility', skip: forcedSafe, () {
    testWidgets('each state has a label and targets are 44 pt', (tester) async {
      final handle = tester.ensureSemantics();
      final rig = _Rig();
      final lookup = _Lookup([
        RepositoryLookupFailure.noPackage,
        RepositoryLookupFailure.unavailable,
        _release(_two),
      ]);
      await _pump(tester, _entry(rig, lookup));

      await _enter(tester, _repo);
      expect(
        tester.getSemantics(find.byKey(installResultKey)).label,
        startsWith(repositoryNotFoundLabel),
      );

      await _enter(tester, _repo);
      expect(
        tester.getSemantics(find.byKey(installResultKey)).label,
        startsWith(repositoryUnavailableLabel),
      );
      expect(
        tester.getSemantics(find.byKey(installRetryKey)).label,
        'Try again',
      );
      expect(
        tester.getSize(find.byKey(installRetryKey)).height,
        greaterThanOrEqualTo(44),
      );

      await tester.tap(find.byKey(installRetryKey));
      await tester.pumpAndSettle();
      final choice = tester.getSemantics(
        find.byKey(installChoiceKey('store-a.golpo')),
      );
      expect(choice.label, 'Install store-a.golpo from release 1.2.0');
      expect(
        tester.getSize(find.byKey(installChoiceKey('store-a.golpo'))).height,
        greaterThanOrEqualTo(44),
      );
      handle.dispose();
    });

    testWidgets('not-a-repository has its own label', (tester) async {
      final handle = tester.ensureSemantics();
      final entry = PluginInstallEntry(
        storeSafe: false,
        consent: (r) async => ConsentDecision.decline,
        urlSource: (url) =>
            UrlPackageSource(url.toString(), fetcher: PackageFetcher()),
        install: (s, c) async => PackageInvalid(const [
          PackageError(PackageErrorCode.packageUnreadable),
        ]),
      );
      await _pump(tester, entry);
      await _enter(tester, 'https://example.org/page');
      expect(
        tester.getSemantics(find.byKey(installResultKey)).label,
        startsWith(notARepositoryLabel),
      );
      handle.dispose();
    });

    testWidgets('large text on a small phone has no overflow', (tester) async {
      final rig = _Rig();
      await _pump(
        tester,
        _entry(rig, _Lookup([_release(_two)])),
        textScale: 2,
        size: const Size(320, 640),
      );
      await _enter(tester, _repo);
      expect(tester.takeException(), isNull);
    });
  });

  group('goldens', skip: forcedSafe, () {
    for (final (name, dark) in [('dark', true), ('light', false)]) {
      for (final (state, answer) in <(String, Object)>[
        ('chooser', _release(_two)),
        ('not_found', RepositoryLookupFailure.noPackage),
        ('try_again', RepositoryLookupFailure.unavailable),
      ]) {
        testWidgets('$state in $name theme', tags: ['golden'], (tester) async {
          await _pump(tester, _entry(_Rig(), _Lookup([answer])), dark: dark);
          await _enter(tester, _repo);
          await expectLater(
            find.byKey(const ValueKey('golden-area')),
            matchesGoldenFile('goldens/repo_install_${state}_$name.png'),
          );
        });
      }

      testWidgets('consent sheet in $name theme', tags: ['golden'], (
        tester,
      ) async {
        await _pumpSheet(tester, dark: dark);
        await expectLater(
          find.byKey(consentSheetKey),
          matchesGoldenFile('goldens/repo_install_consent_$name.png'),
        );
      });
    }
  });
}

// The install consent sheet (task 6.8 of add-plugin-runtime; spec "Pre-install
// consent summary", "Trust levels", "Update source disclosed"): the sheet over
// a host ConsentRequest, and the end-to-end install from the file picker
// through the real plugin host.
import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';
import 'package:golpo/features/plugins/add/install_sources.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/progress_sync_visibility.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/shell_harness.dart';

const _openKey = ValueKey('open-consent');

class _UrlSource implements InstallSource {
  @override
  InstallSourceKind get kind => InstallSourceKind.url;
  @override
  String get origin => 'https://plugins.example.org/store.golpo';
  @override
  Stream<List<int>> open() => const Stream.empty();
}

ConsentRequest _request({
  List<String> capabilities = const ['search', 'account'],
  List<String> network = const ['api.mockstore.test', 'cdn.mockstore.test'],
  List<String> signIn = const ['login.mockstore.test'],
  bool secureStorage = true,
  bool unsigned = true,
  InstallSource? source,
}) {
  final parsed = PluginManifest.fromJson({
    'id': 'org.example.store',
    'name': 'Mock Store',
    'version': '1.2.0',
    'author': {'name': 'Example Author'},
    'description': 'Finds audiobooks.',
    'apiVersion': '1.0',
    'capabilities': capabilities,
    'permissions': {
      'network': network,
      if (signIn.isNotEmpty) 'signIn': signIn,
      'secureStorage': secureStorage,
    },
    'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
  });
  final manifest = switch (parsed) {
    ManifestParsed(:final manifest) => manifest,
    _ => fail('manifest refused: $parsed'),
  };
  return ConsentRequest.of(
    manifest: manifest,
    trust: unsigned ? TrustLevel.unverified : TrustLevel.firstParty,
    signer: null,
    source: source ?? PackageBytesSource(const [], name: 'store.golpo'),
  );
}

Future<List<ConsentDecision>> _pump(
  WidgetTester tester,
  ConsentRequest request, {
  double textScale = 1,
  Size size = const Size(390, 844),
  bool dark = true,
  bool showProgressSync = progressSyncAvailable,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final decisions = <ConsentDecision>[];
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
          builder: (context) => Center(
            child: TextButton(
              key: _openKey,
              onPressed: () async {
                var accepted = false;
                await showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  useSafeArea: true,
                  builder: (_) => ConsentSheet(
                    request: request,
                    showProgressSync: showProgressSync,
                    onAccept: () => accepted = true,
                  ),
                );
                decisions.add(
                  accepted ? ConsentDecision.accept : ConsentDecision.decline,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(_openKey));
  await tester.pumpAndSettle();
  expect(find.byKey(consentSheetKey), findsOneWidget);
  await tester.pump(consentArmDelay);
  await tester.pumpAndSettle();
  return decisions;
}

bool _enabled(WidgetTester tester, Key key) =>
    tester.widget<ButtonStyleButton>(find.byKey(key)).onPressed != null;

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.dragUntilVisible(
    finder,
    find.byType(SingleChildScrollView),
    const Offset(0, -80),
  );
}

// A real plugin host starts a worker isolate and a native JavaScript runtime. Alone it takes
// seconds; at the end of a full parallel run on a 4 vCPU CI machine it exceeded 2 minutes
// (first native CircleCI run), so the limit is generous. Assertions are unchanged.
const _slow = Timeout(Duration(minutes: 6));

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  group('progress sync is not promised', () {
    testWidgets('beside other capabilities the sheet leaves it out', (
      tester,
    ) async {
      await _pump(
        tester,
        _request(capabilities: const ['search', 'progress-sync']),
      );
      await _scrollTo(tester, find.text('Search its catalogue'));
      expect(find.text('Search its catalogue'), findsOneWidget);
      expect(find.textContaining('save your listening progress'), findsNothing);
      expect(find.text('No features available yet'), findsNothing);
      // The domains it reaches stay listed.
      await _scrollTo(tester, find.text('api.mockstore.test'));
      expect(find.text('api.mockstore.test'), findsOneWidget);
    });

    testWidgets('as the only capability the sheet says no features yet', (
      tester,
    ) async {
      await _pump(tester, _request(capabilities: const ['progress-sync']));
      await _scrollTo(tester, find.text('No features available yet'));
      expect(find.text('No features available yet'), findsOneWidget);
      expect(find.text(noCapabilitiesLine), findsNothing);
      expect(find.textContaining('save your listening progress'), findsNothing);
      await _scrollTo(tester, find.text('api.mockstore.test'));
      expect(find.text('api.mockstore.test'), findsOneWidget);
    });

    testWidgets('the line comes back when the app shows progress sync', (
      tester,
    ) async {
      await _pump(
        tester,
        _request(capabilities: const ['search', 'progress-sync']),
        showProgressSync: true,
      );
      const line =
          'Progress sync: save your listening progress with its service';
      await _scrollTo(tester, find.text(line));
      expect(find.text(line), findsOneWidget);
      expect(find.text('Search its catalogue'), findsOneWidget);
    });
  });

  group('what the sheet lists', () {
    testWidgets('capabilities, domains, sign-in domain and secure storage', (
      tester,
    ) async {
      await _pump(tester, _request());
      for (final text in [
        'Install Mock Store?',
        'Search its catalogue',
        'Sign in to your account and use credits with your confirmation',
        'api.mockstore.test',
        'cdn.mockstore.test',
        'Signs in at login.mockstore.test',
        'Stores sign-in tokens securely on this device',
      ]) {
        final finder = find.text(text);
        await _scrollTo(tester, finder);
        expect(finder, findsOneWidget, reason: text);
      }
    });

    testWidgets('texts capability with no secure storage line', (tester) async {
      await _pump(
        tester,
        _request(
          capabilities: const ['texts'],
          network: const ['www.gutenberg.org'],
          signIn: const [],
          secureStorage: false,
        ),
      );
      expect(
        find.text(
          'Texts: find and download ebooks to read alongside audiobooks',
        ),
        findsOneWidget,
      );
      expect(find.text('www.gutenberg.org'), findsOneWidget);
      expect(
        find.text('Stores sign-in tokens securely on this device'),
        findsNothing,
      );
    });

    testWidgets('a link install says Golpo will contact the address', (
      tester,
    ) async {
      await _pump(tester, _request(source: _UrlSource()));
      final finder = find.textContaining(
        'Golpo will contact https://plugins.example.org/store.golpo',
      );
      await _scrollTo(tester, finder);
      expect(finder, findsOneWidget);
    });

    testWidgets('a file install makes no update-check statement', (
      tester,
    ) async {
      await _pump(tester, _request());
      expect(find.textContaining('Golpo will contact'), findsNothing);
    });
  });

  group('trust', () {
    testWidgets('unverified: warning and Install disabled until the tick', (
      tester,
    ) async {
      final decisions = await _pump(tester, _request());
      expect(find.text(consentUnverifiedWarning), findsOneWidget);
      expect(find.text(consentAccountWarning), findsOneWidget);
      expect(_enabled(tester, consentInstallKey), isFalse);
      await tester.tap(find.byKey(consentInstallKey), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byKey(consentSheetKey), findsOneWidget);

      final risk = find.byKey(consentRiskKey);
      await _scrollTo(tester, risk);
      await tester.tap(risk);
      await tester.pump();
      expect(_enabled(tester, consentInstallKey), isTrue);
      await tester.tap(risk);
      await tester.pump();
      expect(_enabled(tester, consentInstallKey), isFalse);
      await tester.tap(risk);
      await tester.pump();

      await tester.tap(find.byKey(consentInstallKey));
      await tester.pumpAndSettle();
      expect(decisions, [ConsentDecision.accept]);
    });

    testWidgets('unverified without account has no account warning', (
      tester,
    ) async {
      await _pump(tester, _request(capabilities: const ['search']));
      expect(find.text(consentUnverifiedWarning), findsOneWidget);
      expect(find.text(consentAccountWarning), findsNothing);
    });

    testWidgets('first-party: Golpo badge, no warning, Install enabled', (
      tester,
    ) async {
      await _pump(tester, _request(unsigned: false));
      expect(find.text(consentUnverifiedWarning), findsNothing);
      expect(find.byKey(consentRiskKey), findsNothing);
      expect(find.text('Golpo'), findsOneWidget);
      expect(_enabled(tester, consentInstallKey), isTrue);
    });

    testWidgets('Install waits for the arm delay', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: GolpoTheme.dark(),
          home: Scaffold(
            body: ConsentSheet(
              request: _request(unsigned: false),
              onAccept: () {},
            ),
          ),
        ),
      );
      expect(_enabled(tester, consentInstallKey), isFalse);
      await tester.pump(consentArmDelay);
      expect(_enabled(tester, consentInstallKey), isTrue);
    });
  });

  group('declining', () {
    testWidgets('Cancel declines', (tester) async {
      final decisions = await _pump(tester, _request(unsigned: false));
      await tester.tap(find.byKey(consentCancelKey));
      await tester.pumpAndSettle();
      expect(decisions, [ConsentDecision.decline]);
    });

    testWidgets('the barrier declines', (tester) async {
      final decisions = await _pump(tester, _request(unsigned: false));
      await tester.tapAt(const Offset(195, 10));
      await tester.pumpAndSettle();
      expect(decisions, [ConsentDecision.decline]);
    });

    testWidgets('the sheet closes and declines when the host gives up', (
      tester,
    ) async {
      var accepted = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: GolpoTheme.dark(),
          home: Builder(
            builder: (context) => TextButton(
              key: _openKey,
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (_) => ConsentSheet(
                  request: _request(unsigned: false),
                  onAccept: () => accepted = true,
                  closeAfter: const Duration(minutes: 15),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(_openKey));
      await tester.pumpAndSettle();
      expect(find.byKey(consentSheetKey), findsOneWidget);
      await tester.pump(const Duration(minutes: 15));
      await tester.pumpAndSettle();
      expect(find.byKey(consentSheetKey), findsNothing);
      expect(accepted, isFalse);
    });

    test('without a navigator the hook declines', () async {
      final controller = ConsentSheetController(navigatorKey: () => null);
      expect(await controller.present(_request()), ConsentDecision.decline);
    });
  });

  group('accessibility', () {
    testWidgets('one node per line, warning before Install', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, _request());
      expect(
        tester.getSemantics(find.text('Search its catalogue')),
        matchesSemantics(label: 'Search its catalogue'),
      );
      expect(
        tester.getSemantics(find.text(consentUnverifiedWarning)).label,
        consentUnverifiedWarning,
      );
      // Reading order: top to bottom, so the warning comes before Install.
      final warning = tester.getTopLeft(find.byKey(consentWarningKey));
      final install = tester.getTopLeft(find.byKey(consentInstallKey));
      expect(warning.dy, lessThan(install.dy));
      final semantics = tester.getSemantics(find.byKey(consentInstallKey));
      expect(semantics.label, 'Install Mock Store');
      expect(semantics.flagsCollection.isEnabled.name, 'isFalse');
      handle.dispose();
    });

    for (final dark in [true, false]) {
      testWidgets('320 px wide at 2x text has no overflow and 48 dp targets '
          '(${dark ? 'dark' : 'light'})', (tester) async {
        await _pump(
          tester,
          _request(network: const ['a-very-long-subdomain.api.mockstore.test']),
          textScale: 2,
          size: const Size(320, 640),
          dark: dark,
        );
        expect(tester.takeException(), isNull);
        for (final key in [consentInstallKey, consentCancelKey]) {
          final size = tester.getSize(find.byKey(key));
          expect(size.height, greaterThanOrEqualTo(48));
          expect(size.width, greaterThanOrEqualTo(48));
        }
        final risk = find.byKey(consentRiskKey);
        await _scrollTo(tester, risk);
        expect(tester.getSize(risk).height, greaterThanOrEqualTo(48));
        final domain = find.text('a-very-long-subdomain.api.mockstore.test');
        await _scrollTo(tester, domain);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('install from the file picker through the real host', () {
    // The committed unsigned fixture package (unverified).
    final fixture = File(
      '../packages/golpo_plugin_host/test/fixtures/packages/good/'
      'unsigned.golpo',
    );

    Future<void> pumpUntil(WidgetTester tester, bool Function() done) async {
      await tester.runAsync(() async {
        for (var i = 0; i < 1500 && !done(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
    }

    Future<(PluginHost, Directory)> open(WidgetTester tester) async {
      expect(fixture.existsSync(), isTrue, reason: fixture.absolute.path);
      late final Directory dir;
      late final LibraryDatabase db;
      await tester.runAsync(() async {
        dir = Directory.systemTemp.createTempSync('golpo-consent-');
        db = LibraryDatabase(NativeDatabase.memory());
        for (final step in pluginLibraryFeature().steps) {
          await step.apply(_Ctx(db));
        }
      });
      addTearDown(() async {
        await tester.runAsync(() async {
          await db.close();
          dir.deleteSync(recursive: true);
        });
      });
      PluginHost? host;
      await pumpGolpoApp(
        tester,
        location: addPluginLocation,
        settle: false,
        database: libraryDatabaseProvider.overrideWith((ref) async => db),
        overrides: [
          pluginHostBuilderProvider.overrideWithValue((database, root) {
            return host = buildAppPluginHost(
              database: database,
              root: root,
              presenter: _NoSheets(),
              appVersion: '9.9.9',
              secureStore: InMemorySecureKeyValueStore(),
              productBuild: false,
            );
          }),
          pluginPackagePickerProvider.overrideWithValue(_Picker(fixture)),
        ],
        storagePath: p.join(dir.path, 'storage'),
      );
      await pumpUntil(tester, () => host != null);
      expect(host, isNotNull);
      return (host!, dir);
    }

    Future<Set<String>> installedIds(
      WidgetTester tester,
      PluginHost host,
    ) async {
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      );
      await pumpUntil(
        tester,
        () => container.read(pluginHostProvider).hasValue,
      );
      expect(container.read(pluginHostProvider).value, isA<PluginHostReady>());
      late Set<String> ids;
      await tester.runAsync(() async {
        final all = await host.installed.all();
        ids = {for (final plugin in all) plugin.pluginId};
      });
      return ids;
    }

    Future<void> pick(WidgetTester tester) async {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.dragUntilVisible(
        find.byKey(installFileButtonKey),
        find.bySubtype<ListView>().first,
        const Offset(0, -100),
      );
      await tester.drag(
        find.bySubtype<ListView>().first,
        const Offset(0, -150),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byKey(installFileButtonKey));
      await pumpUntil(
        tester,
        () => find.byKey(consentSheetKey).evaluate().isNotEmpty,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(consentSheetKey), findsOneWidget);
      // The sheet was built while real time ran, so its arm timer is a real
      // one: let it fire.
      await tester.runAsync(
        () => Future<void>.delayed(
          consentArmDelay + const Duration(milliseconds: 100),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets(
      'the sheet shows, and accepting with the risk tick installs',
      timeout: _slow,
      (tester) async {
        final (host, _) = await open(tester);
        final before = await installedIds(tester, host);
        await pick(tester);
        expect(find.text(consentUnverifiedWarning), findsOneWidget);
        expect(_enabled(tester, consentInstallKey), isFalse);
        final risk = find.byKey(consentRiskKey);
        await _scrollTo(tester, risk);
        await tester.tap(risk);
        await tester.pump(consentArmDelay);
        await tester.pump(const Duration(seconds: 1));
        expect(_enabled(tester, consentInstallKey), isTrue);
        await tester.tap(find.byKey(consentInstallKey));
        await pumpUntil(
          tester,
          () => find.byKey(consentSheetKey).evaluate().isEmpty,
        );
        await pumpUntil(
          tester,
          () => find.textContaining('Installed').evaluate().isNotEmpty,
        );
        await tester.pump(const Duration(seconds: 1));
        final result = tester.widget<Text>(find.byKey(installResultKey)).data;
        final after = await installedIds(tester, host);
        expect(result, startsWith('Installed '));
        expect(after.difference(before), hasLength(1));
        expect(
          tester.widget<Text>(find.byKey(installResultKey)).data,
          startsWith('Installed '),
        );
      },
    );

    testWidgets('Cancel installs nothing', timeout: _slow, (tester) async {
      final (host, _) = await open(tester);
      final before = await installedIds(tester, host);
      await pick(tester);
      await tester.tap(find.byKey(consentCancelKey));
      await pumpUntil(
        tester,
        () => find.byKey(installResultKey).evaluate().isNotEmpty,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(consentSheetKey), findsNothing);
      expect(await installedIds(tester, host), before);
      expect(
        tester.widget<Text>(find.byKey(installResultKey)).data,
        contains('cancelled'),
      );
    });
  });
}

final class _Picker implements PluginPackagePicker {
  _Picker(this.file);
  final File file;
  @override
  Future<File?> pick() async => file;
  // The fixture is committed: never delete it.
  @override
  Future<void> discard(File file) async {}
}

final class _NoSheets implements SignInPresenter {
  @override
  Future<SignInWarningChoice> warnUnverified(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async => SignInWarningChoice.unavailable;

  @override
  Future<SignInSheetResult> present(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async => const SignInSheetUnavailable('test');
}

final class _Ctx implements MigrationContext {
  _Ctx(this.db);
  final LibraryDatabase db;

  @override
  Future<void> execute(String sql, [List<Object?> parameters = const []]) =>
      db.customStatement(sql, parameters);

  @override
  Future<List<Map<String, Object?>>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]) async => [for (final r in await db.customSelect(sql).get()) r.data];
}

// The Plugins screens' ports over a started plugin host (task 8.6 of
// add-plugin-runtime; design W9): the real host with the bundled first-party
// plugins, read through the adapter. The app holds the TEST ONLY key, which also
// signs the older LibriVox below.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_ports.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/host/host_plugin_port.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/features/plugins/providers/plugin_settings_port.dart';
import 'package:golpo/features/plugins/update/link_update_port.dart';
import 'package:golpo/features/plugins/update/link_update_text.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo/platform/plugin_update/unknown_update_network.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo_core/golpo_core.dart' show LibraryDatabase;
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart' show bundledPluginIds;
import 'package:path/path.dart' as p;

import '../../../support/plugin_package.dart';
import '../../../support/test_only_app_bundle.dart';

const _librivox = 'org.golpo.librivox';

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

late LibraryDatabase _startedDb;

Future<PluginHostReady> _startedHost({
  // Both editions run this file.
  BundledPluginMode bundledPlugins = BundledPluginMode.seed,
}) async {
  final dir = Directory.systemTemp.createTempSync('golpo-host-port-');
  final container = ProviderContainer();
  final db = openLibraryDatabase(
    p.join(dir.path, AppStorageRoot.databaseFileName),
    features: container.read(libraryFeatureRegistryProvider),
    executor: NativeDatabase.new,
  );
  container.dispose();
  _startedDb = db;
  final host = buildAppPluginHost(
    database: db,
    root: Directory(p.join(dir.path, pluginInstallDirectoryName)),
    bundle: TestOnlyAppBundle(),
    presenter: _NoSheets(),
    appVersion: '9.9.9',
    secureStore: InMemorySecureKeyValueStore(),
    productBuild: false,
    bundledPlugins: bundledPlugins,
    onProblem: (message, [error, stack]) {},
  );
  addTearDown(() async {
    await host.dispose();
    await db.close();
    dir.deleteSync(recursive: true);
  });
  return await host.start() as PluginHostReady;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('HostPluginPort over a started host', () {
    late HostPluginPort port;

    setUp(() async {
      port = HostPluginPort((await _startedHost()).host);
    });

    test('lists the installed plugins with their access fields', () async {
      final infos = await port.installedPlugins();
      expect(
        [for (final i in infos) i.pluginId]..sort(),
        [...bundledPluginIds]..sort(),
      );
      final librivox = infos.firstWhere((i) => i.pluginId == _librivox);
      expect(librivox.trust, PluginTrust.firstParty);
      expect(librivox.networkDomains, isNotEmpty);
      expect(librivox.name, isNotEmpty);
      expect(port.bundledPlugins, BundledPluginMode.seed);
      final statuses = await port.statuses();
      expect(statuses.map((s) => s.pluginId), contains(_librivox));
    });

    test('the choice of any website reaches the screens, the downloads and '
        'the book page, for that plugin only (NET-103)', () async {
      const id = 'org.golpo.openlibrary';
      const other = 'org.golpo.gutenberg';
      final elsewhere = Uri.parse('https://x7.cdn-of-the-day.net/file');
      final downloads = HostDownloadsPluginSide(port.host);
      final books = HostPluginBookPorts(port.host, SpendConfirmationIssuer());
      Future<List<bool>> open(String id) async => [
        (await port.installedPlugins())
            .firstWhere((i) => i.pluginId == id)
            .anyWebsiteAllowed,
        downloads.allowlistOf(id)!.allowsUri(elsewhere),
        (await books.allowlistOf(id))!.allowsUri(elsewhere),
      ];
      var events = 0;
      final sub = port.pluginChanges.listen((_) => events++);
      addTearDown(sub.cancel);

      expect(await open(id), everyElement(isFalse));
      expect(await port.setAnyWebsite(id, allowed: true), isTrue);
      await pumpEventQueue();
      expect(events, 1);
      expect(await open(id), everyElement(isTrue));
      expect(await open(other), everyElement(isFalse));
      expect(await port.setAnyWebsite(id, allowed: false), isTrue);
      expect(await open(id), everyElement(isFalse));
      expect(downloads.allowlistOf('org.example.nobody'), isNull);
      // LibriVox declares any website itself.
      expect(await port.setAnyWebsite(_librivox, allowed: true), isFalse);
    });

    test('lists the built-in packages and the seeded ids', () async {
      expect(
        [for (final b in await port.bundledPackages()) b.id]..sort(),
        [
          ...bundledPluginIds,
          // The one difference between the editions.
          if (golpoFlavour == Flavour.open) ...openEditionOnlyPluginIds,
        ]..sort(),
      );
      expect(await port.seededBundledIds(), containsAll([_librivox]));
    });

    test(
      'disable, enable and remove change the state and announce it',
      () async {
        var events = 0;
        final sub = port.pluginChanges.listen((_) => events++);
        addTearDown(sub.cancel);

        expect(await port.disable(_librivox), isA<Disabled>());
        await pumpEventQueue();
        expect(events, greaterThan(0));
        expect(await port.enable(_librivox), isA<Enabled>());
        expect(await port.remove(_librivox), isA<Removed>());
        expect(
          (await port.installedPlugins()).map((i) => i.pluginId),
          isNot(contains(_librivox)),
        );
        final report = await port.restoreBuiltIns();
        expect(report.of(_librivox)?.status, BundledSeedStatus.installed);

        // The same plugin, chosen from the offered ones: only with consent.
        expect(await port.remove(_librivox), isA<Removed>());
        final asked = <String>[];
        Future<BundledSeedStatus> install(ConsentDecision answer) async =>
            (await port.installOffered(_librivox, (request) async {
              asked.add(request.pluginId);
              return answer;
            })).status;
        expect(
          await install(ConsentDecision.decline),
          BundledSeedStatus.cancelled,
        );
        expect(
          await install(ConsentDecision.accept),
          BundledSeedStatus.installed,
        );
        expect(asked, [_librivox, _librivox]);
      },
    );

    test(
      'settings of a plugin that is not installed are not written',
      () async {
        expect(
          await port.writeSetting('org.example.none', 'k', 'v'),
          SettingWriteStatus.notInstalled,
        );
        expect(
          await port.resetSetting('org.example.none', 'k'),
          SettingWriteStatus.notInstalled,
        );
        expect(
          await port.writeSetting(_librivox, 'undeclared', 'v'),
          SettingWriteStatus.rejected,
        );
        expect(await port.readSettings(_librivox), isEmpty);
      },
    );

    test('the log comes from the host store, redacted, and exports', () async {
      final host = port.host;
      host.logs.add(
        PluginLogEntry(
          pluginId: _librivox,
          time: DateTime.utc(2026, 12, 17),
          level: PluginLogLevel.info,
          message: 'sent Authorization: Bearer abcdef123456',
          callId: 3,
          entryPoint: 'search',
        ),
      );
      final live = await port.watchLog(_librivox).first;
      expect(live, hasLength(1));
      expect(live.single.message, isNot(contains('abcdef123456')));
      final exported = await port.exportLog(_librivox);
      expect(exported.single.message, live.single.message);
      expect(exported.single.entryPoint, 'search');
      expect(await port.exportLog('org.golpo.gutenberg'), isEmpty);
    });

    test('one entry is read by its id, and clearing removes messages and '
        'requests of that plugin only', () async {
      const other = 'org.example.other';
      final logs = port.host.logs;
      for (final id in [_librivox, other]) {
        logs.add(
          PluginLogEntry(
            pluginId: id,
            time: DateTime.utc(2026, 12, 17),
            level: PluginLogLevel.info,
            message: 'hello',
          ),
        );
        PluginRequestLog(logs)
            .begin(
              pluginId: id,
              purpose: RequestPurpose.cover,
              url: 'https://covers.example.org/1.jpg',
            )
            .refused('invalid', 'Not valid');
      }
      final log = await port.exportLog(_librivox);
      expect([for (final e in log) e.isRequest], [false, true]);
      final first = await port.readLogEntry(_librivox, log.first.id);
      expect(first?.message, 'hello');
      final foreign = (await port.exportLog(other)).last;
      expect(await port.readLogEntry(_librivox, foreign.id), isNull);

      await port.setDetailedLog(_librivox, on: true);
      await port.clearLog(_librivox);
      expect(await port.exportLog(_librivox), isEmpty);
      expect(await port.exportLog(other), hasLength(2));
      // The switch is no part of what is cleared.
      expect(await port.watchDetailedLog(_librivox).first, isNotNull);
      expect(await port.watchDetailedLog(other).first, isNull);
      await port.setDetailedLog(_librivox, on: false);
      expect(await port.watchDetailedLog(_librivox).first, isNull);
    });

    test('acknowledging an unknown credit alert reports it', () async {
      expect(await port.acknowledgeCreditAlert(999), isFalse);
      expect(await port.creditAlerts(), isEmpty);
    });
  });

  group('link updates over a started host', () {
    late HostPluginPort port;

    setUp(() async {
      final host = (await _startedHost()).host;
      port = HostPluginPort(
        host,
        checker: LinkUpdateChecker(
          updater: host.updater,
          db: _startedDb,
          fetcher: PackageFetcher(),
          resolver: RepositoryResolver(),
          network: const UnknownUpdateNetwork(),
        ),
      );
    });

    test('bundled plugins have no update controls', () async {
      expect(await port.updateInfo(), isEmpty);
    });

    test('the switch is stored and announced', () async {
      var events = 0;
      final sub = port.updateChanges.listen((_) => events++);
      addTearDown(sub.cancel);
      expect(await port.setUpdateChecks(_librivox, enabled: false), isTrue);
      await pumpEventQueue();
      expect(events, greaterThan(0));
      expect(
        (await port.host.installed.byId(_librivox))!.updateChecks,
        isFalse,
      );
      expect(
        await port.setUpdateChecks('org.example.none', enabled: true),
        isFalse,
      );
    });

    test('a plugin without an update source is not asked', () async {
      final result = await port.checkForUpdates(_librivox);
      expect(result.updateAvailable, isFalse);
      expect(result.message, updateCouldNotCheckMessage);
      // An unknown network is not Wi-Fi, so nothing scheduled runs either.
      await port.checkScheduled();
      expect(await port.updateInfo(), isEmpty);
    });
  });

  group('a built-in plugin whose newer version asks for new access', () {
    // LibriVox 0.2.7 did not ask for any website (NET-102).
    Future<void> installOlder(PluginHost host) async {
      final json = jsonDecode(
        File('../plugins/$_librivox/manifest.json').readAsStringSync(),
      ) as Map<String, Object?>;
      final permissions = json['permissions']! as Map<String, Object?>;
      final bytes = buildZip(
        await signedPackageEntries(
          await TestSigningKey.fromLabel('golpo TEST ONLY first-party key'),
          overrides: {
            for (final name in ['id', 'name', 'capabilities', 'settings'])
              name: json[name],
            'version': '0.2.7',
            'apiVersion': '1.2',
            'permissions': {
              ...permissions,
              'network': [
                for (final h in permissions['network']! as List<Object?>)
                  if (h != '*') h,
              ],
            },
          },
        ),
      );
      if (host.bundledPlugins == BundledPluginMode.seed) {
        expect(await host.remove(_librivox), isA<Removed>());
      }
      final outcome = await host.install(
        BundledPluginSource(
          BundledPluginPackage(
            id: _librivox,
            version: '0.2.7',
            open: () => Stream.value(bytes),
          ),
        ),
        consent: (_) async => ConsentDecision.accept,
      );
      expect(outcome, isA<Installed>(), reason: '$outcome');
    }

    for (final mode in BundledPluginMode.values) {
      test('is offered and updated, keeping its key (${mode.name})', () async {
        final port = HostPluginPort(
          (await _startedHost(bundledPlugins: mode)).host,
        );
        await installOlder(port.host);
        await port.host.secretSettings.write(
          _librivox,
          'torboxApiKey',
          'TEST-KEY',
        );
        final shipped = (await port.bundledPackages())
            .firstWhere((b) => b.id == _librivox)
            .version;
        final offered = PluginUpdateInfo(
          pluginId: _librivox,
          kind: PluginUpdateKind.bundled,
          availableVersion: shipped,
        );
        expect(await port.updateInfo(), {_librivox: offered});

        // Cancel changes nothing, and the update stays offered.
        final declined = await port.applyUpdate(
          _librivox,
          (_) async => ConsentDecision.decline,
        );
        expect(declined.updated, isFalse);
        expect(
          declined.message,
          'The update was cancelled and nothing was changed',
        );
        expect(await port.updateInfo(), {_librivox: offered});

        final events = <void>[];
        final sub = port.updateChanges.listen(events.add);
        addTearDown(sub.cancel);
        final done = await port.applyUpdate(
          _librivox,
          (_) async => ConsentDecision.accept,
        );
        expect(done.updated, isTrue);
        expect(done.message, 'Updated LibriVox to $shipped');
        await pumpEventQueue();
        expect(events, isNotEmpty);
        expect(await port.updateInfo(), isEmpty);
        expect(
          await port.host.secretSettings.read(_librivox, 'torboxApiKey'),
          'TEST-KEY',
        );
      });
    }
  });

  group('the deferred ports', () {
    test('wait for the host to start', () async {
      final start = Completer<PluginHostHandle>();
      final port = DeferredPluginHostPort(
        start.future,
        bundledPlugins: BundledPluginMode.seed,
      );
      var answered = false;
      unawaited(port.installedPlugins().then((_) => answered = true));
      await pumpEventQueue();
      expect(answered, isFalse);
      start.complete(await _startedHost());
      await pumpEventQueue(times: 200);
      expect(answered, isTrue);
    });

    test('an unavailable host fails reads with the reason and has silent '
        'streams', () async {
      final port = DeferredPluginHostPort(
        Future.value(const PluginHostUnavailable('No keys')),
        bundledPlugins: BundledPluginMode.seed,
      );
      await expectLater(
        port.installedPlugins(),
        throwsA(isA<PluginHostUnavailableError>()),
      );
      expect(await port.pluginChanges.toList(), isEmpty);
      expect(await port.creditAlertChanges.toList(), isEmpty);
      final settings = DeferredPluginSettingsPort(
        Future.value(const PluginHostUnavailable('No keys')),
      );
      expect(await settings.settingsChanges('a').toList(), isEmpty);
      expect(
        pluginHostUnavailableReason(const PluginHostUnavailableError('x')),
        'x',
      );
    });
  });
}

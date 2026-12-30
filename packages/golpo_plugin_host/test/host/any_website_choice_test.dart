// The user's choice to let one plugin contact any website (allow-any-host
// design D12, task 2.1): one list in force for every path, for one plugin
// only, which ends with the plugin or its author and takes effect at once.
// Every key here is a TEST ONLY key.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/any_website_rig.dart';
import '../support/enrichment_rig.dart' show pngOf;

const _a = 'org.example.first';
const _b = 'org.example.second';
const _url = 'https://$unlistedHost/file';

void main() {
  late AnyWebsiteRig rig;

  setUp(() async {
    rig = await AnyWebsiteRig.start();
    rig.https.ok(_url, 'file');
  });

  Future<Map<String, String>> stored() async => {
    for (final MapEntry(:key, :value) in (await DriftSettingsStore(
      rig.world.db,
    ).readAll()).entries)
      if (key.startsWith(pluginAnyWebsiteSettingPrefix)) key: value,
  };

  Future<void> installBoth() async {
    await rig.install(_a, by: rig.author);
    await rig.install(_b, by: rig.author);
  }

  group('what it changes', () {
    test('it is off at first and holds for that plugin only', () async {
      await installBoth();
      expect(await rig.allowed(_a), [listedHost]);
      await rig.allow(_a);
      expect(await rig.allowed(_a), [listedHost, '*']);
      expect(await rig.allowed(_b), [listedHost]);
    });

    test('a running plugin follows it from its next request on, both '
        'ways', () async {
      await installBoth();
      expect(await rig.seenByPlugin(_a, _url), 'domain-not-allowed');
      await rig.allow(_a);
      expect(await rig.seenByPlugin(_a, _url), '200');
      expect(await rig.seenByPlugin(_b, _url), 'domain-not-allowed');
      await rig.allow(_a, allowed: false);
      expect(await rig.seenByPlugin(_a, _url), 'domain-not-allowed');
      expect(await stored(), isEmpty);
    });

    test(
      'a request that is running when it is turned off is aborted',
      () async {
        await installBoth();
        await rig.allow(_a);
        final gate = rig.https.connector.gate = Completer<void>();
        final running = rig.fetch(_a, _url);
        while (rig.https.connector.connected.isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        await rig.allow(_a, allowed: false);
        gate.complete();
        expect(await running, isA<HostCallError>());
        expect(rig.https.requests, isEmpty);
      },
    );

    test('samples follow it', () async {
      await installBoth();
      final url = Uri.parse('https://$unlistedHost/s.mp3');
      rig.https.ok('$url', 'sound');
      expect(await rig.host.downloadSample(_a, url), isNull);
      await rig.allow(_a);
      final file = await rig.host.downloadSample(_a, url);
      expect(file!.readAsStringSync(), 'sound');
      await SampleFetcher.discard(file);
      expect(await rig.host.downloadSample(_b, url), isNull);
      await rig.allow(_a, allowed: false);
      expect(await rig.host.downloadSample(_a, url), isNull);
    });

    test('covers follow it', () async {
      await installBoth();
      final png = pngOf(64, 64);
      final url = Uri.parse('https://$unlistedHost/c.png');
      rig.https.on('$url', (r) {
        r.response
          ..headers.contentType = ContentType('image', 'png')
          ..add(png);
        return r.response.close();
      });
      expect(await rig.host.downloadResultCover(_a, url), isNull);
      await rig.allow(_a);
      expect(await rig.host.downloadResultCover(_a, url), isNotNull);
      expect(await rig.host.downloadResultCover(_b, url), isNull);
    });

    test('a link that carries a secret stays under its own domain', () async {
      await installBoth();
      await rig.allow(_a);
      final list = rig.host.state
          .allowlistOf(_a)!
          .narrowedToDomainOf(Uri.parse('https://n1.cdn.example.net/key'));
      expect(list.allowsAnyHost, isFalse);
      expect(list.allowsHost('n1.cdn.example.net'), isTrue);
      expect(list.allowsHost(unlistedHost), isFalse);
      expect(list.allowsHost(listedHost), isFalse);
    });

    test('sign-in domains are not widened', () async {
      await installBoth();
      await rig.allow(_a);
      final manifest = rig.host.state.manifestOf(_a)!;
      expect(manifest.permissions.network, [listedHost]);
      expect(
        SignInDomains.fromManifest(manifest).allowsUri(Uri.parse(_url)),
        isFalse,
      );
    });
  });

  group('where it means nothing', () {
    for (final (what, network) in [
      ('no website', <String>[]),
      ('any website itself', ['*', listedHost]),
    ]) {
      test('a plugin that declares $what is refused', () async {
        await rig.install(_a, by: rig.author, network: network);
        expect(await rig.host.state.setAnyWebsite(_a, allowed: true), isFalse);
        expect(await stored(), isEmpty);
        expect(await rig.allowed(_a), network);
      });
    }

    test('nor is an unknown plugin', () async {
      expect(await rig.host.state.setAnyWebsite(_a, allowed: true), isFalse);
      expect(await stored(), isEmpty);
    });
  });

  group('how long it lasts', () {
    test('over a restart and an update by the same key', () async {
      await installBoth();
      await rig.allow(_a);
      await rig.world.restart();
      expect(await rig.allowed(_a), [listedHost, '*']);
      final updated = await rig.install(_a, by: rig.author, version: '1.1.0');
      expect(updated, isA<Updated>());
      expect(await rig.allowed(_a), [listedHost, '*']);
      expect(await rig.seenByPlugin(_a, _url), '200');
    });

    test('an update that drops every website leaves none', () async {
      await installBoth();
      await rig.allow(_a);
      await rig.install(
        _a,
        by: rig.author,
        version: '1.1.0',
        network: const [],
      );
      expect(await rig.allowed(_a), isEmpty);
    });

    test('until the signing key changes, for good', () async {
      await installBoth();
      await rig.allow(_a);
      await rig.install(
        _a,
        by: rig.otherAuthor,
        version: '1.1.0',
        rotatedFrom: rig.author,
      );
      expect(await rig.allowed(_a), [listedHost]);
      expect(await stored(), isEmpty);
      expect(await rig.seenByPlugin(_a, _url), 'domain-not-allowed');
      await rig.allow(_a);
      expect(await rig.allowed(_a), [listedHost, '*']);
    });

    test('until the next version of a plugin without a key', () async {
      await rig.install(_a, by: null);
      await rig.allow(_a);
      expect(await rig.allowed(_a), [listedHost, '*']);
      await rig.install(_a, by: null, version: '1.1.0');
      expect(await rig.allowed(_a), [listedHost]);
      expect(await stored(), isEmpty);
    });

    test('until the plugin is removed', () async {
      await installBoth();
      await rig.allow(_a);
      expect(await rig.host.remove(_a), isA<Removed>());
      expect(await stored(), isEmpty);
      expect(rig.host.state.allowlistOf(_a), isNull);
      await rig.install(_a, by: rig.author);
      expect(await rig.allowed(_a), [listedHost]);
    });

    test('a value made for another author counts for nothing', () async {
      await installBoth();
      await rig.allow(_a);
      final value = (await stored()).values.single;
      expect(value, contains(rig.author.keyId));
      await DriftSettingsStore(rig.world.db).setString(
        '$pluginAnyWebsiteSettingPrefix$_a',
        value.replaceAll(rig.author.keyId, rig.otherAuthor.keyId),
      );
      await rig.world.restart();
      expect(await rig.allowed(_a), [listedHost]);
    });

    test('a row that an older version of the app left behind does not count '
        'for a fresh install', () async {
      await installBoth();
      await rig.allow(_a);
      final left = await stored();
      await rig.host.remove(_a);
      await DriftSettingsStore(rig.world.db)
          .setString(left.keys.single, left.values.single);
      await rig.install(_a, by: rig.author);
      expect(await rig.allowed(_a), [listedHost]);
    });
  });

  group('what the update screen is told', () {
    AnyWebsiteAfterUpdate told() => rig.lastRequest!.update!.anyWebsite;

    test('the same key: the choice stays', () async {
      await installBoth();
      await rig.allow(_a);
      await rig.install(_a, by: rig.author, version: '1.1.0');
      expect(told(), AnyWebsiteAfterUpdate.stays);
      expect(rig.lastRequest!.reachesAnyWebsite, isTrue);
      await rig.install(_b, by: rig.author, version: '1.1.0');
      expect(told(), AnyWebsiteAfterUpdate.notChosen);
      expect(rig.lastRequest!.reachesAnyWebsite, isFalse);
    });

    test('another key: it ends', () async {
      await installBoth();
      await rig.allow(_a);
      await rig.install(
        _a,
        by: rig.otherAuthor,
        version: '1.1.0',
        rotatedFrom: rig.author,
      );
      expect(told(), AnyWebsiteAfterUpdate.ends);
      expect(rig.lastRequest!.reachesAnyWebsite, isFalse);
    });

    test('no key, or a first one: it ends', () async {
      await rig.install(_a, by: null);
      await rig.allow(_a);
      await rig.install(_a, by: null, version: '1.1.0');
      expect(told(), AnyWebsiteAfterUpdate.ends);
      await rig.allow(_a);
      await rig.install(_a, by: rig.author, version: '1.2.0');
      expect(told(), AnyWebsiteAfterUpdate.ends);
      expect(await rig.allowed(_a), [listedHost]);
    });

    test('a version that lists no website: nothing to say', () async {
      await installBoth();
      await rig.allow(_a);
      await rig.install(
        _a,
        by: rig.author,
        version: '1.1.0',
        network: const [],
      );
      expect(told(), AnyWebsiteAfterUpdate.notChosen);
      expect(rig.lastRequest!.reachesAnyWebsite, isFalse);
    });
  });

  test('it stays out of backups', () {
    expect(
      isBackupSettingExcluded('$pluginAnyWebsiteSettingPrefix$_a', 'key:x'),
      isTrue,
    );
  });

  // -------------------------------------------------------------------------
  // The guard: a new caller that takes a plugin's websites from its manifest
  // would forget the user's choice. `InstalledPlugin.allowlist` is the list to
  // take. A file may be added here only when it shows, compares or validates
  // what a manifest declares, or decides something a wider list must not.
  test('nothing but the install record makes a list from a manifest', () {
    final root = [
      Directory('../..'),
      Directory('.'),
    ].firstWhere((d) => Directory('${d.path}/app/lib').existsSync());
    const host = 'packages/golpo_plugin_host/lib/src';
    const core = 'packages/golpo_core/lib/src/plugins';
    const known = {
      r'DomainAllowlist\s*\.\s*fromManifest\b': {
        '$host/install/installed_plugins.dart',
        // The fallback of a table built by hand, in tests.
        '$host/gateway/gateway_plugins.dart',
        '$core/domain_allowlist.dart',
      },
      r'GatewayPlugin\s*\.\s*fromManifest\b': {
        '$host/install/installed_plugins.dart',
        '$host/gateway/gateway_plugins.dart',
      },
      r'permissions\s*\.\s*network\b': {
        'app/lib/features/plugins/host/host_plugin_port.dart',
        '$core/domain_allowlist.dart',
        '$core/sign_in_domains.dart',
        '$host/install/consent_request.dart',
        '$host/install/permission_diff.dart',
        '$host/runtime/plugin_runtime.dart',
      },
    };
    final found = {for (final pattern in known.keys) pattern: <String>{}};
    for (final dir in [
      'app/lib',
      'packages/golpo_core/lib',
      'packages/golpo_plugin_host/lib',
    ]) {
      for (final file
          in Directory('${root.path}/$dir')
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.endsWith('.dart'))) {
        final code = file
            .readAsLinesSync()
            .where((l) => !l.trimLeft().startsWith('//'))
            .join('\n')
            // Words shown in the request log are no use of the field.
            .replaceAll('missing from permissions.network', '');
        final name = file.path.substring(root.path.length + 1);
        for (final pattern in known.keys) {
          if (RegExp(pattern).hasMatch(code)) found[pattern]!.add(name);
        }
      }
    }
    for (final MapEntry(key: pattern, value: files) in known.entries) {
      expect(found[pattern], files, reason: pattern);
    }
  });
}

// A listener's API keys never leave the keychain (add-librivox-debrid task
// 3.4; plugin-host-api spec "Secret settings": not in the `plugin_settings`
// table, a backup, the plugin log, an error message or a diagnostics
// export).
//
// The proof is a search for the keys in every byte the device wrote. The
// device (`SecretLeakLab`, test support) is real where a leak could pass: a
// database file, the real secret store, a real QuickJS plugin that logs the
// keys, sends them in a URL query, a header and a request body through the
// real fetch service to a fake HTTPS server and gets them echoed back in an
// error, the real log store, and the real backup exporter with the real
// zlib deflater. The scan looks for each key as it is, percent-encoded, in
// base64 (three alignments) and in hex, in every file of the device and
// inside every compressed backup entry.
//
// A scan that cannot fail proves nothing, so each proof has a control: the
// scan finds the keys on the wire, in the server's echo, in a backup made
// from a non-excluded setting and in a database written without redaction.
//
// The app's log export file and the screens are in
// `app/test/features/plugins/log_export_secret_test.dart`.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:test/test.dart';

final _scan = SecretScan(const [leakKeyA, leakKeyB]);

/// Every text the gateway's answer carries outward.
String _texts(GatewayError e) =>
    '$e ${e.code} ${e.message} ${e.reason} ${e.entryPoint}';

/// Every field of every stored entry, as the export would write them.
String _entryTexts(List<StoredPluginLog> entries) => [
  for (final e in entries)
    '${e.pluginId} ${e.time} ${e.level} ${e.message} ${e.fieldsJson} '
        '${e.callId} ${e.entryPoint}',
].join('\n');

void main() {
  late SecretLeakLab lab;
  setUp(() async => lab = await SecretLeakLab.create());
  tearDown(() => lab.dispose());

  group('the scan itself (negative controls)', () {
    test('finds each key in every form a path could write, made here '
        'independently of the scan', () {
      for (final secret in [leakKeyA, leakKeyB]) {
        final scan = SecretScan([secret]);
        final hex = [
          for (final b in utf8.encode(secret))
            b.toRadixString(16).padLeft(2, '0'),
        ].join();
        final texts = <String, String>{
          'raw': 'x $secret y',
          'percent': 'x=${Uri.encodeComponent(secret)}&y',
          'form': 'x=${Uri.encodeQueryComponent(secret)}&y',
          'hex': 'x $hex y',
          'HEX': 'x ${hex.toUpperCase()} y',
          // Base64 of longer text holding the key at each of the three
          // alignments, with text after it.
          for (final k in ['', 'q', 'qq'])
            'base64 after ${k.length}':
                'v=${base64.encode(utf8.encode('$k$secret!'))}',
          for (final k in ['', 'q', 'qq'])
            'base64url after ${k.length}':
                'v=${base64Url.encode(utf8.encode('$k$secret!'))}',
        };
        for (final e in texts.entries) {
          expect(
            scan.findInText(e.value),
            isNotEmpty,
            reason: '$secret ${e.key}',
          );
        }
        expect(scan.findInText('nothing here, TEST and KEY apart'), isEmpty);
      }
    });

    test('finds a key inside a compressed backup entry, not just in the '
        'raw file', () async {
      final settings = DriftSettingsStore(lab.db);
      // A setting whose name the exporter does not exclude.
      await settings.setString('plugin.debrid.route', leakKeyA);
      final zip = await lab.exportBackup();
      final hits = await _scan.findInFiles(zip.parent);
      expect(
        hits,
        contains(
          predicate<String>((h) => h.contains('sections/settings.json')),
        ),
        reason: 'the scan must see inside the zip: $hits',
      );
    });

    test('finds the keys in a database written without redaction', () async {
      final store = DriftAcquisitionAuditStore(
        lab.db,
        redact: (pluginId, text) => text,
        newId: () => 'a1',
      );
      final a = await store.start(
        pluginId: leakPluginId,
        pluginName: 'Debrid',
        sourceId: 's',
        title: 'Dracula',
        creditCost: 0,
      );
      await store.fail(
        a.id,
        errorCode: 'auth-required',
        errorMessage: 'denied $leakKeyA',
      );
      await lab.close();
      expect(await _scan.findInFiles(lab.dir), isNotEmpty);
    });
  });

  group('the plugin and its log', () {
    test('the plugin really sends the keys: URL query, header and body '
        'reach the server and its error echoes them', () async {
      await lab.setKeys();
      final r = await lab.search('echo-reported');
      expect(r, isA<GatewayFailure<PluginSearchPage>>(), reason: '$r');
      final sent = lab.server.requests
          .where((q) => q.host == leakHost && q.path == '/v1/echo')
          .toList();
      expect(sent, hasLength(2));
      final get = sent.first;
      final post = sent.last;
      expect(get.method, 'GET');
      expect(post.method, 'POST');
      // The query is on the wire percent-encoded; the header and body raw.
      final queryOfGet = lab.echoes.first;
      expect(queryOfGet, contains('token=$leakKeyA'));
      expect(queryOfGet, contains(Uri.encodeComponent(leakKeyB)));
      expect(get.header('x-api-key'), leakKeyB);
      expect(post.header('x-api-key'), leakKeyA);
      expect(utf8.decode(post.body), contains('"apikey":"$leakKeyA"'));
      // The server's echo is a text the scan must flag: the control.
      final echoed = _scan.findInText(lab.echoes.join('\n'));
      expect(echoed, contains('$leakKeyA/raw'));
      expect(echoed, contains('$leakKeyB/raw'));
      expect(echoed, contains('$leakKeyB/percent'));
    });

    for (final detailed in [false, true]) {
      test(
        'logs, errors and the stored log hold none of the keys, in any '
        'form, and neither does any file of the device '
        '(${detailed ? 'with' : 'without'} the detailed request log)',
        () async {
          await lab.setKeys();
          if (detailed) await lab.logs.detail.turnOn(leakPluginId);
          await lab.addLibraryContent();
          // Registered at write: the plugin never has to read them first.
          expect(lab.keychain.items.values, containsAll([leakKeyA, leakKeyB]));

          final answers = <Object>[];
          for (final mode in ['logs', 'echo-reported', 'echo-plain']) {
            final r = await lab.search(mode);
            if (mode == 'logs') {
              expect(r, isA<GatewaySuccess<PluginSearchPage>>(), reason: '$r');
            } else {
              final error = r.errorOrNull;
              expect(error, isNotNull, reason: '$mode: $r');
              answers.add(_texts(error!));
            }
          }
          expect(lab.echoes, isNotEmpty);
          // Control: this is what the answers would carry without redaction.
          expect(_scan.findInText(lab.echoes.join()), isNotEmpty);

          expect(
            _scan.findInText(answers.join('\n')),
            isEmpty,
            reason: 'an error answer leaked: $answers',
          );

          // The export of the plugin log, every field of every entry.
          final entries = await lab.logs.export(leakPluginId);
          expect(entries.length, greaterThan(8));
          // The two requests of each echo are in it, with their headers only
          // while the detailed log is on.
          final requests = [for (final e in entries) ?PluginRequestInfo.of(e)];
          expect(requests, hasLength(4));
          expect(requests.every((r) => r.isDetailed), detailed);
          final text = _entryTexts(entries);
          expect(text, contains(redactionMarker));
          expect(_scan.findInText(text), isEmpty, reason: text);

          // The database rows themselves, and every other file.
          await lab.close();
          final files = [
            for (final f in lab.dir.listSync(recursive: true))
              if (f is File) f.path,
          ];
          expect(files.any((p) => p.endsWith('golpo.db')), isTrue);
          expect(await _scan.findInFiles(lab.dir), isEmpty);
        },
      );
    }
  });

  group('a key the plugin encodes itself', () {
    test(
      'a plugin that hex-encodes a key itself and logs the result is hidden',
      () async {
        await lab.setKeys();
        await lab.search('logs-hex');
        final text = _entryTexts(await lab.logs.export(leakPluginId));
        expect(_scan.findInText(text), isEmpty, reason: text);
      },
    );
  });

  group('the library backup', () {
    test('a backup of a device with both keys set holds neither, in any '
        'entry and in no form', () async {
      await lab.setKeys();
      await lab.addLibraryContent();
      // The plugin ran too, so its log and caches exist on the device.
      await lab.search('echo-reported');
      final zip = await lab.exportBackup();

      final entries = readZipEntries(await zip.readAsBytes());
      expect(
        entries.keys,
        containsAll([
          'manifest.json',
          'sections/library.json',
          'sections/progress.json',
          'sections/settings.json',
        ]),
      );
      // The ordinary settings are in; the plugin's are not a backup section.
      final settings = utf8.decode(entries['sections/settings.json']!);
      expect(settings, contains('theme.mode'));
      expect(entries.keys.where((k) => k.contains('plugin')), isEmpty);

      expect(_scan.find(await zip.readAsBytes()), isEmpty);
      for (final e in entries.entries) {
        expect(_scan.find(e.value), isEmpty, reason: e.key);
      }
      await lab.close();
      expect(await _scan.findInFiles(lab.dir), isEmpty);
    });

    test('a setting named like a key stays out of the backup, a setting '
        'named otherwise would not (control)', () async {
      await lab.setKeys();
      final settings = DriftSettingsStore(lab.db);
      await settings.setString('plugin.torboxApiKey', leakKeyA);
      await settings.setString('plugin.premium_apikey', leakKeyB);
      var hits = await _scan.findInFiles((await lab.exportBackup()).parent);
      expect(hits.where((h) => h.contains('!')), isEmpty, reason: '$hits');

      await settings.setString('plugin.debrid.route', leakKeyA);
      File('${lab.dir.path}/backups/golpo-backup.zip').deleteSync();
      hits = await _scan.findInFiles((await lab.exportBackup()).parent);
      expect(hits.where((h) => h.contains('!')), isNotEmpty);
    });

    test('the plugin_settings table refuses a secret, so there is nothing '
        'for a backup or a database scan to find', () async {
      await lab.setKeys();
      await expectLater(
        lab.pluginSettings.set(leakPluginId, 'torboxApiKey', leakKeyA),
        throwsA(isA<PluginSettingRejected>()),
      );
      final rows = await lab.db
          .customSelect('SELECT key, value FROM plugin_settings')
          .get();
      expect(rows.map((r) => r.read<String>('key')), ['downloadRoute']);
      expect(lab.keychain.items.keys, [
        secretSettingItemKey(leakPluginId, 'torboxApiKey'),
        secretSettingItemKey(leakPluginId, 'premiumizeApiKey'),
      ]);
    });
  });

  group('acquisition history', () {
    test(
      'an error text the plugin echoed is redacted before it is stored',
      () async {
        await lab.setKeys();
        await lab.search('echo-reported');
        final store = DriftAcquisitionAuditStore(
          lab.db,
          redact: SecretRedactor(lab.registry).redactText,
          newId: () => 'a1',
        );
        final a = await store.start(
          pluginId: leakPluginId,
          pluginName: 'Debrid',
          sourceId: 's',
          title: 'Dracula',
          creditCost: 0,
        );
        final failed = await store.fail(
          a.id,
          errorCode: 'auth-required',
          // What the server said, unredacted: the raw echo of both keys.
          errorMessage: lab.echoes.join(' '),
        );
        expect(_scan.findInText(failed.errorMessage ?? ''), isEmpty);
        await lab.close();
        expect(await _scan.findInFiles(lab.dir), isEmpty);
      },
    );
  });
}

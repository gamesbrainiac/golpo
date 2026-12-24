// The host's line for a download that cannot be prepared (add-librivox-debrid
// task 6.2) carries the plugin's own reason into the plugin log, so it is an
// export path for anything the plugin puts in that reason. The proof: a real
// QuickJS plugin reads both secret settings and throws from `getDownload`
// with them in its message, as typed, percent-encoded, form-encoded, in
// base64 and in hex, inside a `?token=` URL, and in a plain thrown error.
// Each failure leaves exactly one host line, and neither the stored log, its
// export, the gateway's answers nor any file of the device holds a key in
// any form (`SecretScan`, the scan of secret_export_paths_test.dart).
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:test/test.dart';

/// The lab plugin plus a `getDownload` that fails with the keys in its
/// message, in the form the id names.
const _source =
    '$leakPluginSource\n'
    r'''
function formOf(s, how) {
  switch (how) {
    case 'raw': return s;
    case 'percent': return encodeURIComponent(s);
    case 'form': return encodeURIComponent(s).replace(/%20/g, '+');
    case 'b64': return b64(s);
    case 'hex': return hex(s);
    case 'HEX': return hex(s).toUpperCase();
  }
  return s;
}
async function getDownload(id) {
  var a = await host.settings.secret('torboxApiKey');
  var b = await host.settings.secret('premiumizeApiKey');
  if (id === 'url') {
    throw host.PluginError('network', 'GET https://api.example.org/v1/dl?token=' + a + '&k=' + encodeURIComponent(b) + ' failed');
  }
  if (id === 'fault') throw new Error('boom ' + a + ' ' + b);
  throw host.PluginError('not-entitled', 'provider said ' + formOf(a, id) + ' / ' + formOf(b, id), { reason: 'not-found' });
}
''';

const _modes = ['raw', 'percent', 'form', 'b64', 'hex', 'HEX', 'url', 'fault'];

final _scan = SecretScan(const [leakKeyA, leakKeyB]);

void main() {
  late SecretLeakLab lab;
  setUp(
    () async => lab = await SecretLeakLab.create(
      source: _source,
      capabilities: const {PluginCapability.search, PluginCapability.source},
    ),
  );
  tearDown(() => lab.dispose());

  test('the plugin really puts the keys in its messages (control)', () {
    // What the messages hold before redaction, built here: the scan must
    // see every one of these forms.
    for (final secret in [leakKeyA, leakKeyB]) {
      final forms = SecretScan.secretForms(secret);
      for (final name in ['raw', 'percent', 'form', 'hex', 'HEX']) {
        expect(
          _scan.findInText('provider said ${forms[name]}'),
          isNotEmpty,
          reason: '$secret $name',
        );
      }
    }
  });

  test('each failed getDownload leaves exactly one redacted host line, and '
      'no key in any form reaches the log, its export, the answers or a '
      'file', () async {
    await lab.setKeys();
    final answers = <String>[];
    for (final mode in _modes) {
      final r = await lab.gateway.getDownload(leakPluginId, mode);
      final e = r.errorOrNull;
      expect(e, isNotNull, reason: '$mode: $r');
      answers.add('$e ${e!.message} ${e.reason}');
    }
    expect(_scan.findInText(answers.join('\n')), isEmpty, reason: '$answers');

    final entries = await lab.logs.export(leakPluginId);
    final host = [
      for (final e in entries)
        if (e.fromHost && e.entryPoint == 'getDownload') e,
    ];
    expect(
      host,
      hasLength(_modes.length),
      reason: '${[for (final e in host) e.message]}',
    );
    for (final e in host) {
      expect(e.message, startsWith('getDownload failed: '));
    }
    // The reason survives; only the keys are gone.
    expect(host.first.message, contains('provider said $redactionMarker'));
    expect(
      host.firstWhere((e) => e.message.contains('network')).message,
      contains('token=$redactionMarker'),
    );
    expect(host.last.message, contains('plugin-fault'));
    expect(host.last.message, contains('boom $redactionMarker'));

    final text = [
      for (final e in entries) '${e.message} ${e.fieldsJson} ${e.entryPoint}',
    ].join('\n');
    expect(_scan.findInText(text), isEmpty, reason: text);

    await lab.close();
    final files = [
      for (final f in lab.dir.listSync(recursive: true))
        if (f is File) f.path,
    ];
    expect(files.any((p) => p.endsWith('golpo.db')), isTrue);
    expect(await _scan.findInFiles(lab.dir), isEmpty);
  });
}

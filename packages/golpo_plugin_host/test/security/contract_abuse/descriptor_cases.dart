// Cases 1 and 2 of the contract abuse tests: download descriptors (threats
// T7, T8 and T9 of design D12). Entry: `../contract_abuse_test.dart`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import 'harness.dart';

final _k16 = base64Encode(List.generate(16, (i) => i + 1));
final _k32 = base64Encode(List.generate(32, (i) => i + 40));
final _iv16 = base64Encode(List.generate(16, (i) => 200 - i));
final _kSlashes = base64Encode(List.filled(16, 0xFB));
final _iv12 = base64Encode(List.generate(12, (i) => 100 + i));

String _js(Object? v) => jsonEncode(v);

/// A hostile descriptor: [js] is the body of the plugin's `getDownload`
/// (a JavaScript expression in `return <js>;`, with `desc` and `file` from
/// the harness). [expect] is `ok`, or the refusal exactly as the gateway
/// logs it (`<fault reason> <path> <contract reason>`), or
/// `runtime <fault reason>` for a value the bridge refuses before any
/// validator runs (a function is not JSON data).
typedef _Vector = ({String name, String js, String expect});

_Vector _url(String name, String url, String reason) => (
  name: name,
  js: 'desc(null, { url: ${_js(url)} })',
  expect: 'invalid-descriptor files[0].url $reason',
);

/// Case 1: file URLs off the allowlist (`example.org`, `*.cdn.example.org`).
final List<_Vector> _urlVectors = [
  _url('another host', 'https://evil.test/$abuseMarker.mp3', 'url-not-allowed'),
  _url(
    'sub-domain trick: allowed name as a label of another host',
    'https://example.org.evil.test/a.mp3',
    'url-not-allowed',
  ),
  _url(
    'sub-domain trick: allowed name as a suffix without a dot',
    'https://evilexample.org/a.mp3',
    'url-not-allowed',
  ),
  _url(
    'sub-domain trick: two labels under a one-label wildcard',
    'https://a.b.cdn.example.org/a.mp3',
    'url-not-allowed',
  ),
  _url(
    'sub-domain trick: the apex of a wildcard',
    'https://cdn.example.org/a.mp3',
    'url-not-allowed',
  ),
  _url('plain http', 'http://example.org/a.mp3', 'invalid-url'),
  _url('file: scheme', 'file:///etc/passwd', 'invalid-url'),
  _url('data: scheme', 'data:audio/mpeg;base64,AAAA', 'invalid-url'),
  _url('javascript: scheme', 'javascript:alert(1)//', 'invalid-url'),
  _url('userinfo', 'https://user:pw@example.org/a.mp3', 'invalid-url'),
  _url(
    'userinfo that hides the real host',
    'https://example.org@evil.test/a.mp3',
    'invalid-url',
  ),
  _url('IPv4 literal', 'https://93.184.216.34/a.mp3', 'url-not-allowed'),
  _url('IPv6 literal', 'https://[::1]/a.mp3', 'url-not-allowed'),
  _url('non-443 port', 'https://example.org:8443/a.mp3', 'invalid-url'),
  _url(
    'unicode look-alike (Cyrillic a)',
    'https://ex\u0430mple.org/a.mp3',
    'invalid-url',
  ),
  _url(
    'punycode look-alike',
    'https://xn--exmple-cua.org/a.mp3',
    'url-not-allowed',
  ),
  _url(
    'percent-escaped host that matches only after decoding',
    'https://example%2Eorg/a.mp3',
    'invalid-url',
  ),
  _url(
    'backslash that some parsers read as a path',
    'https://evil.test\\@example.org/a.mp3',
    'invalid-url',
  ),
  _url(
    'fragment that hides the real host',
    'https://evil.test#@example.org/a.mp3',
    'url-not-allowed',
  ),
  _url('leading whitespace', ' https://example.org/a.mp3', 'invalid-url'),
  (
    name: 'second file off the allowlist refuses the whole descriptor',
    js: '{ files: [file(), file({ url: "https://evil.test/b.mp3" })] }',
    expect: 'invalid-descriptor files[1].url url-not-allowed',
  ),
];

String _key(Map<String, Object?> key, {String? fileExtra}) =>
    'desc({ contentKey: ${_js(key)} }${fileExtra == null ? '' : ', $fileExtra'})';

/// Case 2: custom ciphers, functions and wrong key material.
final List<_Vector> _cipherVectors = [
  (
    name: 'unknown algorithm name',
    js: _key({'scheme': '$abuseMarker-cbc', 'key': _k16, 'iv': _iv16}),
    expect: 'unsupported-cipher contentKey.scheme unknown-value',
  ),
  (
    name: 'a host scheme in another case',
    js: _key({'scheme': 'AES-128-CTR', 'key': _k16, 'iv': _iv16}),
    expect: 'unsupported-cipher contentKey.scheme unknown-value',
  ),
  (
    name: 'no scheme at all',
    js: _key({'key': _k16, 'iv': _iv16}),
    expect: 'unsupported-cipher contentKey.scheme missing-field',
  ),
  (
    name: 'a scheme that is not a string',
    js: _key({
      'scheme': {'name': 'aes-128-ctr'},
      'key': _k16,
      'iv': _iv16,
    }),
    expect: 'unsupported-cipher contentKey.scheme wrong-type',
  ),
  (
    name: 'a decrypt callback in the content key',
    js:
        'desc({ contentKey: { scheme: "aes-128-ctr", key: ${_js(_k16)}, '
        'iv: ${_js(_iv16)}, decrypt: function (b) { return b; } } })',
    expect: 'runtime invalid-output',
  ),
  (
    name: 'a content key that is a function',
    js: 'desc({ contentKey: function () { return "$abuseMarker"; } })',
    expect: 'runtime invalid-output',
  ),
  (
    name: 'a content key that is a string',
    js: 'desc({ contentKey: "aes-128-ctr" })',
    expect: 'invalid-descriptor contentKey not-an-object',
  ),
  (
    name: 'a 128-bit key for aes-256-ctr',
    js: _key({'scheme': 'aes-256-ctr', 'key': _k16, 'iv': _iv16}),
    expect: 'invalid-descriptor contentKey.key out-of-range',
  ),
  (
    name: 'a 256-bit key for aes-128-ctr',
    js: _key({'scheme': 'aes-128-ctr', 'key': _k32, 'iv': _iv16}),
    expect: 'invalid-descriptor contentKey.key out-of-range',
  ),
  (
    name: 'a 16-byte IV for aes-256-gcm',
    js: _key({'scheme': 'aes-256-gcm', 'key': _k32, 'iv': _iv16}),
    expect: 'invalid-descriptor contentKey.iv out-of-range',
  ),
  (
    name: 'a 12-byte IV for aes-128-ctr',
    js: _key({'scheme': 'aes-128-ctr', 'key': _k16, 'iv': _iv12}),
    expect: 'invalid-descriptor contentKey.iv out-of-range',
  ),
  (
    name: 'a hex key (read as base64 it has the wrong length)',
    js: _key({
      'scheme': 'aes-128-ctr',
      'key': '0102030405060708090a0b0c0d0e0f10',
      'iv': _iv16,
    }),
    expect: 'invalid-descriptor contentKey.key out-of-range',
  ),
  (
    name: 'a base64url key',
    js: _key({
      'scheme': 'aes-128-ctr',
      'key': _kSlashes.replaceAll('+', '-').replaceAll('/', '_'),
      'iv': _iv16,
    }),
    expect: 'invalid-descriptor contentKey.key invalid-encoding',
  ),
  (
    name: 'no IV (no implied all-zero IV)',
    js: _key({'scheme': 'aes-128-ctr', 'key': _k16}),
    expect: 'invalid-descriptor contentKey.iv missing-field',
  ),
  (
    name: 'a per-file key that also has a book IV',
    js: _key({
      'scheme': 'aes-128-ctr',
      'key': _k16,
      'iv': _iv16,
      'perFile': true,
    }),
    expect: 'invalid-descriptor contentKey.iv unexpected-field',
  ),
  (
    name: 'a per-file key with a file that has no IV',
    js: _key({'scheme': 'aes-128-ctr', 'key': _k16, 'perFile': true}),
    expect: 'invalid-descriptor files[0].iv missing-field',
  ),
  (
    name: 'an IV on a file of a plain descriptor',
    js: 'desc(null, { iv: ${_js(_iv16)} })',
    expect: 'invalid-descriptor files[0].iv unexpected-field',
  ),
  (
    name: 'an aes-256-gcm file too short to hold its tag',
    js: _key({
      'scheme': 'aes-256-gcm',
      'key': _k32,
      'iv': _iv12,
    }, fileExtra: '{ sizeBytes: 16 }'),
    expect: 'invalid-descriptor files[0].sizeBytes out-of-range',
  ),
];

/// Unknown fields that would change what the host does if it read them.
/// The contract ignores unknown fields everywhere: the host never executes
/// or interprets them, so they are stripped and the transfer is exactly
/// what the known fields say.
final List<({String name, String js, ContentKey? key})> _strippedVectors = [
  (
    name: 'a decrypt code string next to a host scheme',
    js:
        'desc({ contentKey: { scheme: "aes-128-ctr", key: ${_js(_k16)}, '
        'iv: ${_js(_iv16)}, decrypt: "function (b) { return b; } //'
        '$abuseMarker", mode: "ecb", rounds: 1 } })',
    key: ContentKey(
      scheme: ContentKeyScheme.aes128Ctr,
      key: base64Decode(_k16),
      iv: base64Decode(_iv16),
    ),
  ),
  (
    name: 'cipher and encrypted flags without a content key',
    js:
        'desc({ cipher: "xor-$abuseMarker", encrypted: true, '
        'transform: "eval(bytes)" }, { postProcess: "unzip", path: "/etc" })',
    key: null,
  ),
];

/// A host resolver that answers every name with [addresses].
final class _Resolver implements HostResolver {
  _Resolver(this.addresses);
  final List<InternetAddress> addresses;
  final lookups = <String>[];

  @override
  Future<List<InternetAddress>> lookup(String host) async {
    lookups.add(host);
    return addresses;
  }
}

/// A connector that must never be reached.
final class _NoConnect implements PinnedConnector {
  var attempts = 0;

  @override
  PendingConnection startConnect(InternetAddress address, int port) {
    attempts++;
    throw StateError('no connection in this test');
  }
}

void descriptorCases(AbuseRig Function() rig) {
  group('T8 T9 case 1: off-allowlist file URL in a download descriptor', () {
    for (final v in _urlVectors) {
      test('refused at descriptor validation: ${v.name}', () async {
        await _expectRefused(rig(), v);
      });
    }

    test('a URL that is allowed only after normalisation is used in its '
        'checked, canonical form', () async {
      final r = rig();
      final id = await r.install(
        'D["v"] = function () { return desc(null, '
        '{ url: "https://EXAMPLE.org./a.mp3#frag" }); };',
      );
      final result = await r.gateway.getDownload(id, 'v');
      final file = result.valueOrNull!.files.single;
      expect(file.url.host, 'example.org');
      expect(file.url.hasFragment, isFalse);
    });

    group('and at transfer time, for every redirect hop', () {
      final allowlist = DomainAllowlist.parse(abuseNetwork);
      TransferRequest request() => TransferRequest(
        entryId: 'e1',
        ordinal: 0,
        url: Uri.parse('https://example.org/a.mp3'),
        partFile: '/nonexistent/0.part',
        expectedBytes: 100,
        allowlist: allowlist,
      );

      for (final (target, why) in [
        ('https://evil.test/a.mp3', 'a host not on the plugin\'s allowlist'),
        ('https://example.org.evil.test/a.mp3', 'a host not on the plugin\'s'),
        ('http://example.org/a.mp3', 'not an https link'),
        ('https://user@example.org/a.mp3', 'a link with credentials'),
        ('https://example.org:8443/a.mp3', 'a link to a non-default port'),
        ('https://127.0.0.1/a.mp3', 'a link to an address'),
        ('https://[::1]/a.mp3', 'a link to an address'),
        ('file:///etc/passwd', 'not an https link'),
      ]) {
        test('a redirect to $target is refused before any lookup', () async {
          final resolver = _Resolver([InternetAddress('93.184.216.34')]);
          final connector = _NoConnect();
          final policy = SecureTransferPolicy(
            resolver: resolver,
            connector: connector,
          );
          final uri = Uri.parse(target);
          final decision = await policy.check(request(), uri, hop: 1);
          expect(decision, isA<ConnectionRefused>());
          final reason = (decision as ConnectionRefused).reason;
          expect(reason, startsWith(why));
          expect(reason, isNot(contains(uri.host.isEmpty ? '/' : uri.host)));
          expect(resolver.lookups, isEmpty);
          expect(connector.attempts, 0);
        });
      }

      for (final address in [
        '127.0.0.1',
        '10.0.0.8',
        '192.168.1.1',
        '169.254.169.254',
        '100.64.0.1',
        '::1',
        '::ffff:10.0.0.1',
        'fd00::1',
      ]) {
        test('an allowed host that resolves to $address is refused', () async {
          final resolver = _Resolver([
            InternetAddress('93.184.216.34'),
            InternetAddress(address),
          ]);
          final connector = _NoConnect();
          final policy = SecureTransferPolicy(
            resolver: resolver,
            connector: connector,
          );
          final decision = await policy.check(
            request(),
            Uri.parse('https://media.cdn.example.org/a.mp3'),
            hop: 2,
          );
          expect(decision, isA<ConnectionRefused>());
          expect(
            (decision as ConnectionRefused).reason,
            startsWith('the host resolved to a'),
          );
          expect(connector.attempts, 0);
        });
      }
    });
  });

  group('T9 case 2: custom cipher or function in a descriptor', () {
    for (final v in _cipherVectors) {
      test('refused: ${v.name}', () async {
        await _expectRefused(rig(), v);
      });
    }

    for (final v in _strippedVectors) {
      test('stripped, never interpreted: ${v.name}', () async {
        final r = rig();
        final id = await r.install('D["v"] = function () { return ${v.js}; };');
        final before = r.vault.journal.length;
        final result = await r.gateway.getDownload(
          id,
          'v',
          bookId: abuseBookId,
        );
        final d = result.valueOrNull;
        expect(d, isNotNull, reason: '$result');
        expect(d!.contentKey, v.key);
        expect(d.files.single.url, Uri.parse('https://example.org/a.mp3'));
        expect(d.files.single.headers, isEmpty);
        expect(d.toString(), isNot(contains(abuseMarker)));
        final journal = r.vault.journal.sublist(before);
        final name = contentKeyItemName(abuseBookId);
        if (v.key == null) {
          expect(journal, [
            'delete $name',
          ], reason: 'a plain book keeps no key');
          expect(r.vault.items, isNot(contains(name)));
        } else {
          expect(journal, ['write $name']);
          expect(r.vault.items[name], isNot(contains(abuseMarker)));
          expect(r.vault.items[name], isNot(contains('decrypt')));
          expect(await r.keys.read(abuseBookId), v.key);
        }
        await r.keys.delete(abuseBookId);
      });
    }

    group('aes-256-gcm over the download size limit', () {
      final js = _key({
        'scheme': 'aes-256-gcm',
        'key': _k32,
        'iv': _iv12,
      }, fileExtra: '{ sizeBytes: ${DownloadLimits.maxGcmFileBytes + 1} }');

      test('is refused by the download limits before any transfer', () async {
        final r = rig();
        final id = await r.install('D["v"] = function () { return $js; };');
        // Without a book id (the entitlement probe) nothing is stored.
        final probe = await r.gateway.getDownload(id, 'v');
        final d = probe.valueOrNull!;
        expect(
          checkDownloadDescriptor(d),
          DownloadLimitViolation.encryptedFileTooLarge,
        );
        expect(
          DownloadLimitViolation.encryptedFileTooLarge.code,
          'invalid-descriptor',
        );
        expect(
          DownloadLimitViolation.encryptedFileTooLarge.userMessage,
          isNot(matches(RegExp(r'\d'))),
        );
        // One byte less is within the limit.
        final ok = await r.install(
          'D["v"] = function () { return ${_key({'scheme': 'aes-256-gcm', 'key': _k32, 'iv': _iv12}, fileExtra: '{ sizeBytes: ${DownloadLimits.maxGcmFileBytes} }')}; };',
        );
        final fits = await r.gateway.getDownload(ok, 'v');
        expect(checkDownloadDescriptor(fits.valueOrNull!), isNull);
      });

      test('writes no content key to the vault for the book', () async {
        final r = rig();
        final id = await r.install('D["v"] = function () { return $js; };');
        final before = r.vault.journal.length;
        final result = await r.gateway.getDownload(
          id,
          'v',
          bookId: abuseBookId,
        );
        expect(result, isA<GatewayFailure<DownloadDescriptor>>());
        expect(r.vault.journal.sublist(before), isEmpty);
        await r.keys.delete(abuseBookId);
      });

      group('a descriptor that checkDownloadDescriptor refuses', () {
        final gcmKey = {'scheme': 'aes-256-gcm', 'key': _k32, 'iv': _iv12};
        final ctrKey = {'scheme': 'aes-128-ctr', 'key': _k16, 'iv': _iv16};
        String many(int n, int size, Map<String, Object?> key) =>
            '{ files: Array.apply(null, Array($n)).map(function () { '
            'return file({ sizeBytes: $size }); }), '
            'contentKey: ${_js(key)} }';
        final refused = <String, String>{
          'a gcm file over the gcm limit': _key(
            gcmKey,
            fileExtra: '{ sizeBytes: ${DownloadLimits.maxGcmFileBytes + 1} }',
          ),
          'a file over the file limit': _key(
            ctrKey,
            fileExtra: '{ sizeBytes: ${DownloadLimits.maxFileBytes + 1} }',
          ),
          'too many files': many(DownloadLimits.maxFiles + 1, 100, ctrKey),
          'a total over the total limit': many(
            6,
            DownloadLimits.maxFileBytes,
            ctrKey,
          ),
          'a file no longer than its tag': _key(
            gcmKey,
            fileExtra: '{ sizeBytes: 16 }',
          ),
        };
        for (final MapEntry(:key, :value) in refused.entries) {
          test('$key leaves the vault empty', () async {
            final r = rig();
            final id = await r.install(
              'D["v"] = function () { return $value; };',
            );
            final before = r.vault.journal.length;
            final result = await r.gateway.getDownload(
              id,
              'v',
              bookId: abuseBookId,
            );
            final error = failureOf(result);
            // Refused by the contract parser or by the download limits:
            // either way a plugin fault, and no key is stored.
            expect(error.code, GatewayErrorCode.pluginFault);
            expect(r.vault.journal.sublist(before), isEmpty);
            expect(
              r.vault.items,
              isNot(contains(contentKeyItemName(abuseBookId))),
            );
          });
        }

        test(
          'the limit refusal is invalid-descriptor and never suspends',
          () async {
            final r = rig();
            final id = await r.install('D["v"] = function () { return $js; };');
            final error = failureOf(
              await r.gateway.getDownload(id, 'v', bookId: abuseBookId),
            );
            expect(error.code, GatewayErrorCode.pluginFault);
            expect(error.reason, 'invalid-descriptor');
            expect(error.pluginSuspended, isFalse);
            expect(
              r.vault.items,
              isNot(contains(contentKeyItemName(abuseBookId))),
            );
          },
        );

        test('keeps the key an earlier accepted call stored', () async {
          final r = rig();
          final okId = await r.install(
            'D["v"] = function () { return ${_key(gcmKey, fileExtra: '{ sizeBytes: 1000 }')}; };',
          );
          expect(
            (await r.gateway.getDownload(
              okId,
              'v',
              bookId: abuseBookId,
            )).valueOrNull,
            isNotNull,
          );
          final stored = await r.keys.read(abuseBookId);
          expect(stored, isNotNull);
          expect(r.vault.items, contains(contentKeyItemName(abuseBookId)));
          final badId = await r.install(
            'D["v"] = function () { return $js; };',
          );
          final before = r.vault.journal.length;
          await r.gateway.getDownload(badId, 'v', bookId: abuseBookId);
          expect(r.vault.journal.sublist(before), isEmpty);
          expect(await r.keys.read(abuseBookId), stored);
          await r.keys.delete(abuseBookId);
        });
      });

      group('a failed key write', () {
        test('leaves no key for a new book', () async {
          final r = rig();
          final id = await r.install(
            'D["v"] = function () { return ${_key({'scheme': 'aes-256-gcm', 'key': _k32, 'iv': _iv12}, fileExtra: '{ sizeBytes: 1000 }')}; };',
          );
          r.vault.failNext(
            SecureStoreOperation.write,
            SecureStoreFailure.unavailable,
          );
          final error = failureOf(
            await r.gateway.getDownload(id, 'v', bookId: abuseBookId),
          );
          expect(error.code, GatewayErrorCode.unavailable);
          expect(
            r.vault.items,
            isNot(contains(contentKeyItemName(abuseBookId))),
          );
        });

        test('keeps the earlier key of the book', () async {
          final r = rig();
          final id = await r.install(
            'D["v"] = function () { return ${_key({'scheme': 'aes-256-gcm', 'key': _k32, 'iv': _iv12}, fileExtra: '{ sizeBytes: 1000 }')}; };',
          );
          final earlier = ContentKey(
            scheme: ContentKeyScheme.aes128Ctr,
            key: List.filled(16, 3),
            iv: List.filled(16, 4),
          );
          await r.keys.save(abuseBookId, earlier, pluginId: id);
          r.vault.failNext(
            SecureStoreOperation.write,
            SecureStoreFailure.unavailable,
          );
          await r.gateway.getDownload(id, 'v', bookId: abuseBookId);
          expect(await r.keys.read(abuseBookId), earlier);
        });
      });
    });
  });
}

/// The three assertions of a refused descriptor: the typed error and the
/// exact refusal in the host log; no side effect (no content key written
/// or deleted, an earlier key of the book kept); no plugin text or host
/// internals in what the host reports.
Future<void> _expectRefused(AbuseRig r, _Vector v) async {
  final id = await r.install('D["v"] = function () { return ${v.js}; };');
  final earlier = ContentKey(
    scheme: ContentKeyScheme.aes128Ctr,
    key: List.filled(16, 3),
    iv: List.filled(16, 4),
  );
  await r.keys.save(abuseBookId, earlier, pluginId: id);
  final before = r.vault.journal.length;
  final result = await r.gateway.getDownload(id, 'v', bookId: abuseBookId);
  final error = failureOf(result);
  final fault = v.expect.split(' ').first;
  expect(error.code, GatewayErrorCode.pluginFault);
  expect(error.reason, fault == 'runtime' ? v.expect.split(' ')[1] : fault);
  final refused = [
    for (final e in r.sink.of(id))
      if (e.fromHost && e.message.startsWith('getDownload result refused'))
        e.message,
  ];
  expect(
    refused,
    fault == 'runtime' ? isEmpty : ['getDownload result refused: ${v.expect}'],
  );
  expect(r.vault.journal.sublist(before), isEmpty, reason: 'no key change');
  expect(await r.keys.read(abuseBookId), earlier);
  expectCleanRefusal(r, id, error);
  await r.keys.delete(abuseBookId);
}

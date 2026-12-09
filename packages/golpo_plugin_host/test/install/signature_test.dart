import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/package_archive.dart';
import '../support/package_signer.dart';
import '../support/zip_builder.dart';

Uint8List _hex(String s) => Uint8List.fromList([
  for (var i = 0; i < s.length; i += 2)
    int.parse(s.substring(i, i + 2), radix: 16),
]);

/// RFC 8032 section 7.1 test vectors: (secret, public, message, signature).
const _rfc8032 = <(String, String, String, String)>[
  (
    '9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60',
    'd75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a',
    '',
    'e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155'
        '5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b',
  ),
  (
    '4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb',
    '3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c',
    '72',
    '92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da'
        '085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00',
  ),
  (
    'c5aa8df43f9f837bedb7442f31dcb7b166d38535076f094b85ce3a2e0b4458f7',
    'fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025',
    'af82',
    '6291d657deec24024827e69c3abe01a30ce548a284743a445e3680d7db5ac3ac'
        '18ff9b538d16f290ae67f760984dc6594a7c15e9716ed28dc027beceea1ec40a',
  ),
  (
    '833fe62409237b9d62ec77587520911e9a759cec1d19755b7da901b96dca3d42',
    'ec172b93ad5e563bf4932c70e1245034c35467ef2efd4d64ebf819683467e2bf',
    'ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a'
        '2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f',
    'dc2a4459e7369633a52b1bf277839a00201009a3efbf3ecb69bea2186c26b589'
        '09351fc9ac90b3ecfdfbc7c66431e0303dca179c138ac17ad9bef1177331a704',
  ),
];

/// Group order L, little-endian.
final _l = _hex(
  'edd3f55c1a631258d69cf7a2def9de1400000000000000000000000000000010',
);

/// S + L (little-endian, 32 bytes; fits because S < L < 2^253).
Uint8List _addL(List<int> s) {
  final out = Uint8List(32);
  var carry = 0;
  for (var i = 0; i < 32; i++) {
    final v = s[i] + _l[i] + carry;
    out[i] = v & 0xFF;
    carry = v >> 8;
  }
  return out;
}

/// Encodings that are not acceptable public keys: small-order points
/// (canonical and with the sign bit set) and non-canonical encodings.
final _badKeys = <String, Uint8List>{
  'all zero (order 4)': Uint8List(32),
  'identity (order 1)': _hex('01${'00' * 31}'),
  'identity with sign bit': _hex('01${'00' * 30}80'),
  'y = p - 1 (order 2)': _hex('ec${'ff' * 30}7f'),
  'order 8 (a)': _hex(
    'c7176a703d4dd84fba3c0b760d10670f2a2053fa2c39ccc64ec7fd7792ac037a',
  ),
  'order 8 (b)': _hex(
    '26e8958fc2b227b045c3f489f2ef98f0d5dfac05d3c63339b13802886d53fc05',
  ),
  'order 8 (b), sign bit flipped': _hex(
    '26e8958fc2b227b045c3f489f2ef98f0d5dfac05d3c63339b13802886d53fc85',
  ),
  'y = p (non-canonical 0)': _hex('ed${'ff' * 30}7f'),
  'y = p + 1 (non-canonical identity)': _hex('ee${'ff' * 30}7f'),
  'not on the curve': _hex('02${'00' * 31}'),
};

late Directory _tmp;
late Directory _base;
late TestSigningKey _firstParty;
late TestSigningKey _other;
late PublisherKeyring _keyring;

Future<StagedPackage> _stage(List<ZipEntry> entries) =>
    ArchiveReader(stagingBase: _base).readBytes(buildZip(entries));

Future<VerifiedPackage> _verify(
  List<ZipEntry> entries, {
  PublisherKeyring? keyring,
}) async =>
    PackageVerifier(keyring: keyring ?? _keyring).verify(await _stage(entries));

/// Verifies [staged] expecting [code]; asserts that no result escaped and
/// that the staging directory was removed. Returns the error.
Future<PackageError> _rejectStaged(
  StagedPackage staged,
  PackageErrorCode code, {
  PublisherKeyring? keyring,
}) async {
  VerifiedPackage? result;
  try {
    result = await PackageVerifier(keyring: keyring ?? _keyring).verify(staged);
  } on PackageException catch (e) {
    expect(result, isNull);
    expect(
      e.error.code,
      code,
      reason: 'got ${e.errors.map((x) => '$x').join(', ')}',
    );
    expect(staged.directory.existsSync(), isFalse, reason: 'staging kept');
    expect(_base.listSync(), isEmpty);
    return e.error;
  }
  fail('expected ${code.code} but got a verified package (${result.trust})');
}

Future<PackageError> _reject(
  List<ZipEntry> entries,
  PackageErrorCode code, {
  PublisherKeyring? keyring,
}) async => _rejectStaged(await _stage(entries), code, keyring: keyring);

List<ZipEntry> _replace(List<ZipEntry> entries, String name, List<int> data) =>
    [for (final e in entries) e.name == name ? ZipEntry(name, data) : e];

List<int> _entry(List<ZipEntry> entries, String name) =>
    entries.firstWhere((e) => e.name == name).data;

Map<String, Object?> _manifestOf(List<ZipEntry> entries) =>
    jsonDecode(utf8.decode(_entry(entries, 'manifest.json')))
        as Map<String, Object?>;

/// Keys reversed at every level, pretty-printed: same values, other bytes.
Object? _reordered(Object? v) => switch (v) {
  final Map<String, Object?> m => {
    for (final k in m.keys.toList().reversed) k: _reordered(m[k]),
  },
  final List<Object?> l => [for (final x in l) _reordered(x)],
  _ => v,
};

void main() {
  setUpAll(() async {
    _firstParty = await TestSigningKey.fromLabel('first-party test key');
    _other = await TestSigningKey.fromLabel('another publisher');
    _keyring = InMemoryKeyring([
      KeyringEntry(_firstParty.key, TrustLevel.firstParty),
    ]);
  });

  setUp(() {
    _tmp = Directory.systemTemp.createTempSync('signature_test_');
    _base = Directory('${_tmp.path}/staging')..createSync();
  });
  tearDown(() => _tmp.deleteSync(recursive: true));

  group('Ed25519 (RFC 8032 section 7.1)', () {
    for (final (i, (secret, public, message, signature)) in _rfc8032.indexed) {
      test('test vector ${i + 1}', () async {
        final key = await TestSigningKey.fromSeed(_hex(secret));
        expect(key.key.publicKey, _hex(public));
        expect(await key.signBytes(_hex(message)), _hex(signature));
        expect(
          await verifyEd25519Strict(
            message: _hex(message),
            signature: _hex(signature),
            publicKey: _hex(public),
          ),
          isTrue,
        );
        final other = Uint8List.fromList([..._hex(message), 0]);
        expect(
          await verifyEd25519Strict(
            message: other,
            signature: _hex(signature),
            publicKey: _hex(public),
          ),
          isFalse,
        );
      });
    }
  });

  group('Ed25519 edge cases', () {
    final (_, public, message, signature) = _rfc8032[1];

    test(
      'the library alone accepts a small-order key; strict does not',
      () async {
        // Identity key, R = identity, S = 0: "valid" for every message.
        final identity = _hex('01${'00' * 31}');
        final trivial = Uint8List(64)..[0] = 1;
        final accepted = await DartEd25519().verify(
          utf8.encode('any manifest'),
          signature: Signature(
            trivial,
            publicKey: SimplePublicKey(identity, type: KeyPairType.ed25519),
          ),
        );
        expect(accepted, isTrue, reason: 'documents the library gap');
        expect(
          await verifyEd25519Strict(
            message: utf8.encode('any manifest'),
            signature: trivial,
            publicKey: identity,
          ),
          isFalse,
        );
      },
    );

    for (final MapEntry(key: name, value: bytes) in _badKeys.entries) {
      test('rejects public key: $name', () async {
        expect(isAcceptableEd25519PublicKey(bytes), isFalse);
        expect(PublisherKey.fromBytes(bytes), isNull);
        expect(
          PublisherKey.fromKeyId(
            '$keyIdPrefix${encodeBase64UrlUnpadded(bytes)}',
          ),
          isNull,
        );
        final rIdentity = Uint8List(64)..[0] = 1;
        expect(
          await verifyEd25519Strict(
            message: const [1, 2, 3],
            signature: rIdentity,
            publicKey: bytes,
          ),
          isFalse,
        );
      });
    }

    test('rejects a mutated S (S + L, same point equation)', () async {
      final sig = _hex(signature);
      final mutated = Uint8List.fromList([
        ...sig.sublist(0, 32),
        ..._addL(sig.sublist(32)),
      ]);
      expect(mutated, isNot(sig));
      expect(
        await verifyEd25519Strict(
          message: _hex(message),
          signature: mutated,
          publicKey: _hex(public),
        ),
        isFalse,
      );
    });

    test('rejects S with the top bit set and any flipped bit', () async {
      final sig = _hex(signature);
      for (final index in [0, 31, 32, 63]) {
        final flipped = Uint8List.fromList(sig)..[index] ^= 0x80;
        expect(
          await verifyEd25519Strict(
            message: _hex(message),
            signature: flipped,
            publicKey: _hex(public),
          ),
          isFalse,
          reason: 'byte $index',
        );
      }
    });

    test('rejects a small-order R and wrong lengths', () async {
      final sig = _hex(signature);
      final smallR = Uint8List.fromList([
        1,
        ...List.filled(31, 0),
        ...sig.sublist(32),
      ]);
      for (final (s, k) in [
        (smallR, _hex(public)),
        (sig.sublist(0, 63), _hex(public)),
        (Uint8List.fromList([...sig, 0]), _hex(public)),
        (sig, _hex(public).sublist(0, 31)),
        (Uint8List(64), _hex(public)),
      ]) {
        expect(
          await verifyEd25519Strict(
            message: _hex(message),
            signature: s,
            publicKey: k,
          ),
          isFalse,
        );
      }
    });
  });

  group('key ids', () {
    test('are ed25519: plus the unpadded base64url public key', () {
      final key = _firstParty.key;
      expect(key.keyId, startsWith('ed25519:'));
      expect(key.keyId.length, keyIdLength);
      expect(
        key.keyId.substring(8),
        base64Url.encode(key.publicKey).replaceAll('=', ''),
      );
      expect(PublisherKey.fromKeyId(key.keyId), key);
      expect(key.fingerprint, hexOf(sha256Of(key.publicKey)));
    });

    test('reject every other spelling', () {
      final id = _firstParty.keyId;
      final body = id.substring(8);
      // 32 bytes take 43 characters; the last one carries 4 data bits and 2
      // unused bits, so flipping its lowest bit spells the same bytes with
      // non-zero unused bits.
      final last = body.codeUnitAt(body.length - 1);
      const alphabet =
          'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
      final value = alphabet.indexOf(String.fromCharCode(last));
      final noisy = alphabet[value ^ 1];
      for (final bad in [
        '',
        body,
        'Ed25519:$body',
        'ed25519:$body=',
        'ed25519: $body',
        'ed25519:${body.substring(1)}',
        'ed25519:${body}A',
        'ed25519:${body.replaceAll('-', '+').replaceAll('_', '/')}x'.substring(
          0,
          keyIdLength,
        ),
        'ed25519:${body.substring(0, body.length - 1)}$noisy',
        'ed448:$body',
      ]) {
        if (bad == id) continue;
        expect(PublisherKey.fromKeyId(bad), isNull, reason: bad);
      }
    });

    test('a keyring refuses the same key twice', () {
      expect(
        () => InMemoryKeyring([
          KeyringEntry(_firstParty.key, TrustLevel.firstParty),
          KeyringEntry(_firstParty.key, TrustLevel.unverified),
        ]),
        throwsArgumentError,
      );
    });
  });

  group('signature file format', () {
    late String sig;
    setUpAll(() async {
      sig = encodeBase64UrlUnpadded(await _firstParty.signBytes([1]));
    });

    SignatureFile parse(String text) => SignatureFile.parse(utf8.encode(text));

    test('accepts the documented format in any member order', () {
      final id = _firstParty.keyId;
      for (final text in [
        '{"keyId":"$id","alg":"ed25519","sig":"$sig"}',
        '{ "sig" : "$sig",\n "alg": "ed25519", "keyId": "$id" }\n',
      ]) {
        final file = parse(text);
        expect(file.key, _firstParty.key);
        expect(encodeBase64UrlUnpadded(file.signature), sig);
      }
      expect(sig.length, 86);
    });

    test('rejects every deviation', () {
      final id = _firstParty.keyId;
      String file({
        Object? keyId,
        Object? alg = 'ed25519',
        Object? s,
        Map<String, Object?> extra = const {},
      }) => jsonEncode({
        'keyId': keyId ?? id,
        'alg': ?alg,
        'sig': s ?? sig,
        ...extra,
      });
      final bad = <String, List<int>>{
        'empty': const [],
        'garbage': [0xde, 0xad, 0xbe, 0xef],
        'not an object': utf8.encode('["$id","ed25519","$sig"]'),
        'truncated': utf8.encode(file().substring(0, 60)),
        'trailing data': utf8.encode('${file()}x'),
        'two objects': utf8.encode('${file()}${file()}'),
        'byte order mark': [0xEF, 0xBB, 0xBF, ...utf8.encode(file())],
        'invalid UTF-8': [...utf8.encode(file()).take(20), 0xC0, 0x80],
        'duplicate key': utf8.encode(
          '{"keyId":"$id","alg":"ed25519","alg":"ed25519","sig":"$sig"}',
        ),
        'missing alg': utf8.encode(file(alg: null)),
        'extra member': utf8.encode(file(extra: {'note': 'x'})),
        'nested value': utf8.encode(file(extra: {'x': <String, Object?>{}})),
        'alg Ed25519': utf8.encode(file(alg: 'Ed25519')),
        'alg EdDSA': utf8.encode(file(alg: 'EdDSA')),
        'alg ed25519ph': utf8.encode(file(alg: 'ed25519ph')),
        'alg not a string': utf8.encode(file(alg: 25519)),
        'keyId not a string': utf8.encode(file(keyId: 1)),
        'keyId malformed': utf8.encode(file(keyId: 'first-party')),
        'keyId small-order key': utf8.encode(
          file(keyId: '$keyIdPrefix${encodeBase64UrlUnpadded(Uint8List(32))}'),
        ),
        'sig padded': utf8.encode(file(s: '$sig==')),
        'sig standard base64': utf8.encode(
          file(s: base64.encode(base64Url.decode('$sig=='))),
        ),
        'sig hex': utf8.encode(file(s: 'ab' * 64)),
        'sig 63 bytes': utf8.encode(
          file(s: encodeBase64UrlUnpadded(Uint8List(63))),
        ),
        'sig 65 bytes': utf8.encode(
          file(s: encodeBase64UrlUnpadded(Uint8List(65))),
        ),
        'sig with whitespace': utf8.encode(
          file(s: '${sig.substring(0, 40)} ${sig.substring(41)}'),
        ),
        'oversized': utf8.encode(file(extra: {'pad': 'x' * maxSignatureBytes})),
      };
      for (final MapEntry(key: name, value: bytes) in bad.entries) {
        expect(
          () => SignatureFile.parse(bytes),
          throwsA(isA<SignatureFormatException>()),
          reason: name,
        );
      }
    });

    test('rejects a sig whose unused trailing bits are set', () {
      // 64 bytes take 86 characters; the last one carries 2 data bits and 4
      // unused bits, so flipping its lowest bit only sets an unused bit.
      final last = sig[sig.length - 1];
      const alphabet =
          'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
      final noisy = alphabet[alphabet.indexOf(last) ^ 1];
      final text = jsonEncode({
        'keyId': _firstParty.keyId,
        'alg': 'ed25519',
        'sig': '${sig.substring(0, sig.length - 1)}$noisy',
      });
      expect(() => parse(text), throwsA(isA<SignatureFormatException>()));
    });

    test('errors never echo file content', () {
      try {
        parse('{"keyId":"<script>","alg":"evil-alg","sig":"x"}');
        fail('accepted');
      } on SignatureFormatException catch (e) {
        expect(e.reason, isNot(contains('script')));
        expect(e.reason, isNot(contains('evil')));
      }
    });
  });

  group('verifying packages', () {
    test('a valid first-party package', () async {
      final entries = await signedPackageEntries(_firstParty);
      final verified = await _verify(entries);
      final trust = verified.trust;
      expect(trust, isA<FirstPartySigned>());
      expect(trust.level, TrustLevel.firstParty);
      expect(trust.publisherKey, _firstParty.key);
      expect(verified.publisherKeyFingerprint, _firstParty.key.fingerprint);
      expect(verified.manifest.id, 'org.librivox.catalog');
      expect(verified.manifest.keyId, _firstParty.keyId);
      expect(verified.hashes.bundle, sha256Hex(_entry(entries, 'plugin.js')));
      expect(verified.hashes.icon, sha256Hex(pngIcon));
      expect(verified.manifestBytes, _entry(entries, 'manifest.json'));
      expect(verified.canonicalManifest, canonicalJson(_manifestOf(entries)));
      expect(verified.staged.directory.existsSync(), isTrue);
    });

    test('a first-party package without an icon', () async {
      final verified = await _verify(
        await signedPackageEntries(_firstParty, withIcon: false),
      );
      expect(verified.trust, isA<FirstPartySigned>());
      expect(verified.hashes.icon, isNull);
    });

    test(
      're-serialised with other whitespace and key order still verifies',
      () async {
        final entries = await signedPackageEntries(
          _firstParty,
          manifestText: (m) =>
              const JsonEncoder.withIndent('\t  ').convert(_reordered(m)),
        );
        final text = utf8.decode(_entry(entries, 'manifest.json'));
        expect(text, isNot(jsonEncode(_manifestOf(entries))));
        expect(text.indexOf('"bundle"'), lessThan(text.indexOf('"id"')));
        final verified = await _verify(entries);
        expect(verified.trust, isA<FirstPartySigned>());
      },
    );

    test('escaped spellings of the same strings still verify', () async {
      final entries = await signedPackageEntries(
        _firstParty,
        manifestText: (m) => jsonEncode(m).replaceAll('"name"', r'"name"'),
      );
      expect((await _verify(entries)).trust, isA<FirstPartySigned>());
    });

    test('a key the host does not know: signed but unverified', () async {
      final verified = await _verify(await signedPackageEntries(_other));
      final trust = verified.trust;
      expect(trust, isA<PublisherSigned>());
      expect((trust as PublisherSigned).knownKey, isFalse);
      expect(trust.level, TrustLevel.unverified);
      expect(trust.publisherKey.keyId, _other.keyId);
      expect(verified.publisherKeyFingerprint, _other.key.fingerprint);
    });

    test('a key the keyring lists as unverified (pinned)', () async {
      final keyring = InMemoryKeyring([
        KeyringEntry(_firstParty.key, TrustLevel.firstParty),
        KeyringEntry(_other.key, TrustLevel.unverified),
      ]);
      final verified = await _verify(
        await signedPackageEntries(_other),
        keyring: keyring,
      );
      expect(verified.trust, isA<PublisherSigned>());
      expect((verified.trust as PublisherSigned).knownKey, isTrue);
      expect(verified.trust.level, TrustLevel.unverified);
    });

    test('an empty keyring makes the first-party key unverified', () async {
      final verified = await _verify(
        await signedPackageEntries(_firstParty),
        keyring: InMemoryKeyring.empty(),
      );
      expect(verified.trust.level, TrustLevel.unverified);
    });

    test('an unsigned package', () async {
      final verified = await _verify(await signedPackageEntries(null));
      expect(verified.trust, isA<Unsigned>());
      expect(verified.trust.level, TrustLevel.unverified);
      expect(verified.trust.publisherKey, isNull);
      expect(verified.publisherKeyFingerprint, isNull);
    });
  });

  group('tampering is a hard failure', () {
    test('bundle byte flipped', () async {
      final bundle = utf8.encode(bundleSource);
      final flipped = Uint8List.fromList(bundle)..[5] ^= 0x01;
      final error = await _reject(
        await signedPackageEntries(_firstParty, storedBundle: flipped),
        PackageErrorCode.packageHashMismatch,
      );
      expect(error.field, 'bundle.sha256');
      expect(error.value, isNull);
      expect(error.detail, isNot(contains(sha256Hex(bundle))));
      expect(error.detail, isNot(contains(sha256Hex(flipped))));
      expect(error.message, isNot(contains(sha256Hex(bundle))));
    });

    test('icon swapped', () async {
      final otherIcon = Uint8List.fromList([...pngIcon.take(8), 1, 2, 3]);
      final error = await _reject(
        await signedPackageEntries(_firstParty, storedIcon: otherIcon),
        PackageErrorCode.packageHashMismatch,
      );
      expect(error.field, 'icon.sha256');
    });

    test('manifest field edited after signing', () async {
      final entries = await signedPackageEntries(_firstParty);
      final edited = {..._manifestOf(entries), 'name': 'LibriVox Catalog!'};
      await _reject(
        _replace(entries, 'manifest.json', utf8.encode(jsonEncode(edited))),
        PackageErrorCode.packageBadSignature,
      );
    });

    test('manifest permission widened after signing', () async {
      final entries = await signedPackageEntries(_firstParty);
      final edited = {
        ..._manifestOf(entries),
        'permissions': {
          'network': ['librivox.org', 'evil.example'],
          'secureStorage': true,
        },
      };
      await _reject(
        _replace(entries, 'manifest.json', utf8.encode(jsonEncode(edited))),
        PackageErrorCode.packageBadSignature,
      );
    });

    test('an unknown member added after signing', () async {
      final entries = await signedPackageEntries(_firstParty);
      final edited = {..._manifestOf(entries), 'x-extra': true};
      await _reject(
        _replace(entries, 'manifest.json', utf8.encode(jsonEncode(edited))),
        PackageErrorCode.packageBadSignature,
      );
    });

    test('bundle and its hash both replaced after signing', () async {
      final evil = utf8.encode('globalThis.plugin = { evil: true };');
      final entries = await signedPackageEntries(_firstParty);
      final edited = {
        ..._manifestOf(entries),
        'bundle': {'file': 'plugin.js', 'sha256': sha256Hex(evil)},
      };
      await _reject(
        _replace(
          _replace(entries, 'plugin.js', evil),
          'manifest.json',
          utf8.encode(jsonEncode(edited)),
        ),
        PackageErrorCode.packageBadSignature,
      );
    });

    test('signature taken from another package', () async {
      final other = await signedPackageEntries(
        _firstParty,
        overrides: {'id': 'org.example.other'},
      );
      final entries = await signedPackageEntries(_firstParty);
      await _reject(
        _replace(entries, 'signature', _entry(other, 'signature')),
        PackageErrorCode.packageBadSignature,
      );
    });

    test('signed by another key claiming the first-party key id', () async {
      final manifest = packageManifest(keyId: _firstParty.keyId);
      final forged = await _other.signatureFileFor(
        manifest,
        keyId: _firstParty.keyId,
      );
      await _reject(
        await signedPackageEntries(_firstParty, signature: forged),
        PackageErrorCode.packageBadSignature,
      );
    });

    test('key id in the manifest differs from the signature file', () async {
      // A valid signature by another key over a manifest naming the
      // first-party key.
      final manifest = packageManifest(keyId: _firstParty.keyId);
      final signature = await _other.signatureFileFor(manifest);
      await _reject(
        await signedPackageEntries(_firstParty, signature: signature),
        PackageErrorCode.packageBadSignature,
      );
    });

    test('signature stripped from a manifest that names a key', () async {
      final entries = await signedPackageEntries(_firstParty);
      await _reject([
        for (final e in entries)
          if (e.name != 'signature') e,
      ], PackageErrorCode.packageBadSignature);
    });

    test('signature added to a manifest that names no key', () async {
      final unsigned = await signedPackageEntries(null);
      final signature = await _firstParty.signatureFileFor(
        _manifestOf(unsigned),
      );
      await _reject([
        ...unsigned,
        ZipEntry('signature', signature),
      ], PackageErrorCode.packageBadSignature);
    });

    test('S + L in the signature file', () async {
      final entries = await signedPackageEntries(_firstParty);
      final file = jsonDecode(
        utf8.decode(_entry(entries, 'signature')),
      ) as Map<String, Object?>;
      final sig = decodeBase64UrlUnpadded(file['sig']! as String, 64)!;
      final mutated = [...sig.sublist(0, 32), ..._addL(sig.sublist(32))];
      await _reject(
        _replace(
          entries,
          'signature',
          SignatureFile.encode(keyId: _firstParty.keyId, signature: mutated),
        ),
        PackageErrorCode.packageBadSignature,
      );
    });

    test('a small-order publisher key with a trivial signature', () async {
      final identity = _hex('01${'00' * 31}');
      final keyId = '$keyIdPrefix${encodeBase64UrlUnpadded(identity)}';
      final trivial = Uint8List(64)..[0] = 1;
      final entries = await signedPackageEntries(
        null,
        overrides: {'keyId': keyId},
        signature: SignatureFile.encode(keyId: keyId, signature: trivial),
      );
      final error = await _reject(
        entries,
        PackageErrorCode.manifestInvalidField,
      );
      expect(error.field, 'keyId');
    });

    final badFiles = <String, List<int> Function(List<int> good)>{
      'truncated signature file': (good) => good.sublist(0, good.length ~/ 2),
      'garbage signature file': (_) => utf8.encode('not a signature'),
      'empty signature file': (_) => const [],
      'wrong algorithm tag': (good) =>
          utf8.encode(utf8.decode(good).replaceFirst('"ed25519"', '"rsa"')),
      'signature one byte short': (good) {
        final m = jsonDecode(utf8.decode(good)) as Map<String, Object?>;
        final s = decodeBase64UrlUnpadded(m['sig']! as String, 64)!;
        return utf8.encode(
          jsonEncode({...m, 'sig': encodeBase64UrlUnpadded(s.sublist(1))}),
        );
      },
    };
    for (final MapEntry(key: name, value: mutate) in badFiles.entries) {
      test(name, () async {
        final entries = await signedPackageEntries(_firstParty);
        await _reject(
          _replace(entries, 'signature', mutate(_entry(entries, 'signature'))),
          PackageErrorCode.packageBadSignature,
        );
      });
    }

    test('oversized signature file (replaced after staging)', () async {
      final staged = await _stage(await signedPackageEntries(_firstParty));
      File(staged.signature!.path)
          .writeAsStringSync(' ' * (maxSignatureBytes + 1));
      await _rejectStaged(staged, PackageErrorCode.packageBadSignature);
    });

    test('bundle changed on disk after staging', () async {
      final staged = await _stage(await signedPackageEntries(_firstParty));
      File(staged.bundle.path).writeAsStringSync('globalThis.evil = 1;');
      await _rejectStaged(staged, PackageErrorCode.packageHashMismatch);
    });

    test('manifest changed on disk after staging', () async {
      final staged = await _stage(await signedPackageEntries(_firstParty));
      File(staged.manifest.path).writeAsStringSync('{}');
      await _rejectStaged(staged, PackageErrorCode.packageUnreadable);
    });

    test('a staged file that disappeared', () async {
      final staged = await _stage(await signedPackageEntries(_firstParty));
      File(staged.bundle.path).deleteSync();
      await _rejectStaged(staged, PackageErrorCode.packageUnreadable);
    });

    test('an unsigned package with a tampered bundle', () async {
      final flipped = Uint8List.fromList(utf8.encode(bundleSource))..[0] ^= 1;
      await _reject(
        await signedPackageEntries(null, storedBundle: flipped),
        PackageErrorCode.packageHashMismatch,
      );
    });
  });

  group('hash declarations and manifest validation', () {
    test('missing bundle.sha256 is package.hash-missing', () async {
      final entries = await signedPackageEntries(
        null,
        overrides: {
          'bundle': {'file': 'plugin.js'},
        },
      );
      final error = await _reject(entries, PackageErrorCode.packageHashMissing);
      expect(error.field, 'bundle.sha256');
    });

    test('missing icon.sha256 is package.hash-missing', () async {
      final entries = await signedPackageEntries(
        null,
        overrides: {
          'icon': {'file': 'icon.png'},
        },
      );
      final error = await _reject(entries, PackageErrorCode.packageHashMissing);
      expect(error.field, 'icon.sha256');
    });

    for (final bad in [
      'A' * 64,
      'a' * 63,
      'a' * 65,
      'g' * 64,
      ' ${'a' * 63}',
    ]) {
      test('malformed bundle.sha256 "${bad.substring(0, 3)}..." '
          '(${bad.length})', () async {
        final entries = await signedPackageEntries(
          _firstParty,
          overrides: {
            'bundle': {'file': 'plugin.js', 'sha256': bad},
          },
        );
        final error = await _reject(
          entries,
          PackageErrorCode.manifestInvalidField,
        );
        expect(error.field, 'bundle.sha256');
        expect(error.value, isNull);
      });
    }

    test('upper-case hash of the right bundle is still refused', () async {
      final upper = sha256Hex(utf8.encode(bundleSource)).toUpperCase();
      await _reject(
        await signedPackageEntries(
          _firstParty,
          overrides: {
            'bundle': {'file': 'plugin.js', 'sha256': upper},
          },
        ),
        PackageErrorCode.manifestInvalidField,
      );
    });

    test('a signed manifest that fails validation is rejected', () async {
      final error = await _reject(
        await signedPackageEntries(
          _firstParty,
          overrides: {'capabilities': <String>[]},
        ),
        PackageErrorCode.manifestMissingField,
      );
      expect(error.field, 'capabilities');
    });

    test('a malformed key id in the manifest', () async {
      final error = await _reject(
        await signedPackageEntries(null, overrides: {'keyId': 'first-party'}),
        PackageErrorCode.manifestInvalidField,
      );
      expect(error.field, 'keyId');
    });
  });
}

List<int> sha256Of(List<int> bytes) => const DartSha256().hashSync(bytes).bytes;

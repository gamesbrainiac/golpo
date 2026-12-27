import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel, unknownLabel;
import 'package:test/test.dart';

import '../support/package_archive.dart';
import '../support/package_signer.dart';
import '../support/zip_builder.dart';

/// Runs migration steps on a plain database.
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

Future<LibraryDatabase> _migratedMemoryDb() async {
  final db = LibraryDatabase(NativeDatabase.memory());
  for (final step in pluginLibraryFeature().steps) {
    await step.apply(_Ctx(db));
  }
  return db;
}

const _id = 'org.example.plugin';

late TestSigningKey _fp; // TEST ONLY first-party key (the placeholder)
late TestSigningKey _pub; // TEST ONLY publisher key
late TestSigningKey _other; // TEST ONLY unknown key
late TestSigningKey _k3;
late TestSigningKey _k4;
late FirstPartyKeys _firstParty;

/// Verified rotations `_pub -> _k3` at sequence 1 and 3, for the pure
/// comparePin table (a [RotationVerified] only comes from
/// [verifyRotationChain]).
late RotationCheck _verified1;
late RotationCheck _verified3;

/// [path] inside this package; tests run with the package or the
/// repository root as working directory.
File _packageFile(String path) => [
  File('packages/golpo_plugin_host/$path'),
  File(path),
].firstWhere((f) => f.existsSync(), orElse: () => File(path));

Uint8List _keyFile(Object? json) => utf8.encode(jsonEncode(json));

Map<String, Object?> _keyFileJson(List<String> keys) => {
  'format': firstPartyKeysFormat,
  'version': 1,
  'keys': keys,
};

/// A signed rotation statement file.
Future<Uint8List> _rotation(
  TestSigningKey signer, {
  required String from,
  required String to,
  required int sequence,
  String pluginId = _id,
  DateTime? notAfter,
}) async {
  final body = RotationStatement.body(
    pluginId: pluginId,
    fromKeyId: from,
    toKeyId: to,
    sequence: sequence,
    notAfter: notAfter,
  );
  return RotationStatement.encode(
    body,
    await signer.signBytes(RotationStatement.messageToSign(body)),
  );
}

KeyPin _pin(
  PublisherKey? key, {
  TrustLevel trust = TrustLevel.unverified,
  int sequence = 0,
  List<String> retired = const [],
  int revision = 1,
}) => KeyPin(
  pluginId: _id,
  key: key,
  trust: trust,
  sequence: sequence,
  retiredKeyIds: retired,
  revision: revision,
);

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    _fp = await TestSigningKey.fromLabel(firstPartyLabel);
    _pub = await TestSigningKey.fromLabel(pinnedLabel);
    _other = await TestSigningKey.fromLabel(unknownLabel);
    _k3 = await TestSigningKey.fromLabel('golpo TEST ONLY trust store key 3');
    _k4 = await TestSigningKey.fromLabel('golpo TEST ONLY trust store key 4');
    _firstParty = FirstPartyKeys.of([_fp.key], productBuild: false);
    Future<RotationCheck> verify(int sequence) async => verifyRotationChain(
      pluginId: _id,
      pinnedKey: _pub.key,
      pinnedSequence: sequence - 1,
      retiredKeyIds: const [],
      signer: _k3.key,
      statementFiles: [
        await _rotation(
          _pub,
          from: _pub.keyId,
          to: _k3.keyId,
          sequence: sequence,
        ),
      ],
      now: DateTime.utc(2026, 12, 10),
    );
    _verified1 = await verify(1);
    _verified3 = await verify(3);
    expect(_verified1, isA<RotationVerified>());
    expect(_verified3, isA<RotationVerified>());
  });

  group('shipped first-party key asset', () {
    final file = _packageFile(firstPartyKeysAssetPath);

    test('parses to one acceptable Ed25519 public key', () {
      final keys = FirstPartyKeys.parse(
        file.readAsBytesSync(),
        productBuild: false,
      );
      expect(keys.keys, hasLength(1));
      final key = keys.keys.single;
      expect(key.publicKey, hasLength(ed25519PublicKeyLength));
      expect(isAcceptableEd25519PublicKey(key.publicKey), isTrue);
      expect(PublisherKey.fromKeyId(key.keyId), key);
    });

    test('is none of the other public keys the tests sign with', () {
      // Only those in [testOnlyKeyIds] would be refused by a product build.
      final keys = FirstPartyKeys.parse(
        file.readAsBytesSync(),
        productBuild: false,
      );
      for (final testKey in [_pub, _other, _k3, _k4]) {
        expect(keys.contains(testKey.keyId), isFalse);
      }
      expect(keys.isDevelopmentPlaceholder, keys.contains(_fp.keyId));
    });

    test('a product build refuses the placeholder', () {
      for (final testKey in [_fp, _pub, _other]) {
        final bytes = _keyFile(_keyFileJson([testKey.keyId]));
        expect(
          FirstPartyKeys.parse(
            bytes,
            productBuild: false,
          ).isDevelopmentPlaceholder,
          isTrue,
        );
        expect(
          () => FirstPartyKeys.parse(bytes, productBuild: true),
          throwsA(isA<PlaceholderFirstPartyKeyError>()),
        );
        expect(
          () => FirstPartyKeys.of([testKey.key], productBuild: true),
          throwsA(isA<PlaceholderFirstPartyKeyError>()),
        );
      }
    });

    test('a product build accepts a key that is not a TEST ONLY key', () {
      final keys = FirstPartyKeys.parse(
        _keyFile(_keyFileJson([_k3.keyId])),
        productBuild: true,
      );
      expect(keys.isDevelopmentPlaceholder, isFalse);
      expect(keys.contains(_k3.keyId), isTrue);
    });

    test('this test run is not a product build', () {
      expect(isProductBuild, isFalse);
    });

    test('the package declares the asset for Flutter', () {
      final pubspec = _packageFile('pubspec.yaml').readAsStringSync();
      expect(
        pubspec,
        contains(
          'flutter:\n  assets:\n    - '
          '$firstPartyKeysAssetPath\n',
        ),
      );
      expect(
        firstPartyKeysAssetKey,
        'packages/golpo_plugin_host/$firstPartyKeysAssetPath',
      );
    });
  });

  group('first-party key file format', () {
    test('accepts up to four distinct keys in any member order', () {
      final keys = FirstPartyKeys.parse(
        utf8.encode(
          '{"keys":["${_k3.keyId}","${_k4.keyId}"],"version":1,'
          '"format":"$firstPartyKeysFormat"}',
        ),
        productBuild: true,
      );
      expect(keys.keys, [_k3.key, _k4.key]);
    });

    final identity = encodeBase64UrlUnpadded([1, ...List.filled(31, 0)]);
    final bad = <String, List<int> Function()>{
      'not JSON': () => utf8.encode('keys'),
      'not an object': () => _keyFile([_k3.keyId]),
      'byte order mark': () => [
        0xEF,
        0xBB,
        0xBF,
        ..._keyFile(_keyFileJson([_k3.keyId])),
      ],
      'duplicate member': () => utf8.encode(
        '{"format":"$firstPartyKeysFormat","version":1,'
        '"keys":["${_k3.keyId}"],"keys":["${_k4.keyId}"]}',
      ),
      'extra member': () => _keyFile({
        ..._keyFileJson([_k3.keyId]),
        'note': 'x',
      }),
      'missing format': () => _keyFile({
        'version': 1,
        'keys': [_k3.keyId],
      }),
      'wrong format': () => _keyFile({
        ..._keyFileJson([_k3.keyId]),
        'format': 'golpo-keys',
      }),
      'version 2': () => _keyFile({
        ..._keyFileJson([_k3.keyId]),
        'version': 2,
      }),
      'version 1.0': () => utf8.encode(
        '{"format":"$firstPartyKeysFormat","version":1.0,'
        '"keys":["${_k3.keyId}"]}',
      ),
      'version as text': () => _keyFile({
        ..._keyFileJson([_k3.keyId]),
        'version': '1',
      }),
      'no keys': () => _keyFile(_keyFileJson([])),
      'five keys': () => _keyFile(
        _keyFileJson([
          _fp.keyId,
          _pub.keyId,
          _other.keyId,
          _k3.keyId,
          _k4.keyId,
        ]),
      ),
      'a key twice': () => _keyFile(_keyFileJson([_k3.keyId, _k3.keyId])),
      'keys not a list': () =>
          _keyFile({..._keyFileJson([]), 'keys': _k3.keyId}),
      'a key that is not a string': () => _keyFile({
        ..._keyFileJson([]),
        'keys': [1],
      }),
      'a 31-byte key': () =>
          _keyFile(_keyFileJson([_k3.keyId.substring(0, 50)])),
      'a 33-byte key': () => _keyFile(
        _keyFileJson([
          '$keyIdPrefix${encodeBase64UrlUnpadded([..._k3.key.publicKey, 0])}',
        ]),
      ),
      'a padded key': () => _keyFile(_keyFileJson(['${_k3.keyId}='])),
      'a key with another prefix': () => _keyFile(
        _keyFileJson([_k3.keyId.replaceFirst('ed25519:', 'ed448:')]),
      ),
      'a raw hex key': () => _keyFile(
        _keyFileJson([
          [
            for (final b in _k3.key.publicKey)
              b.toRadixString(16).padLeft(2, '0'),
          ].join(),
        ]),
      ),
      'a small-order key': () =>
          _keyFile(_keyFileJson(['$keyIdPrefix$identity'])),
      'too large': () => utf8.encode(
        '{"format":"$firstPartyKeysFormat","version":1,'
        '"keys":["${_k3.keyId}"]}${' ' * maxFirstPartyKeysBytes}',
      ),
    };
    for (final MapEntry(key: name, value: bytes) in bad.entries) {
      test('refuses $name', () {
        expect(
          () => FirstPartyKeys.parse(bytes(), productBuild: false),
          throwsA(isA<FirstPartyKeysException>()),
        );
      });
    }

    test('FirstPartyKeys.of refuses none, five or repeated keys', () {
      for (final keys in [
        <PublisherKey>[],
        [_fp.key, _pub.key, _other.key, _k3.key, _k4.key],
        [_k3.key, _k3.key],
      ]) {
        expect(
          () => FirstPartyKeys.of(keys, productBuild: false),
          throwsArgumentError,
        );
      }
    });
  });

  group('classification', () {
    test('first-party only for a first-party key', () {
      expect(classifyTrust(_fp.key, _firstParty), TrustLevel.firstParty);
      expect(classifyTrust(_pub.key, _firstParty), TrustLevel.unverified);
      expect(classifyTrust(_other.key, _firstParty), TrustLevel.unverified);
      expect(classifyTrust(null, _firstParty), TrustLevel.unverified);
    });

    test('every key of a multi-key file is first-party', () {
      final keys = FirstPartyKeys.of([_k3.key, _k4.key], productBuild: true);
      expect(classifyTrust(_k3.key, keys), TrustLevel.firstParty);
      expect(classifyTrust(_k4.key, keys), TrustLevel.firstParty);
      expect(classifyTrust(_fp.key, keys), TrustLevel.unverified);
    });

    test('store-safe mode allows only first-party', () {
      expect(isTrustAllowed(TrustLevel.firstParty, storeSafe: true), isTrue);
      expect(isTrustAllowed(TrustLevel.unverified, storeSafe: true), isFalse);
      expect(isTrustAllowed(TrustLevel.firstParty, storeSafe: false), isTrue);
      expect(isTrustAllowed(TrustLevel.unverified, storeSafe: false), isTrue);
    });

    group('through the package verifier', () {
      late Directory tmp;
      setUp(() => tmp = Directory.systemTemp.createTempSync('golpo_trust_'));
      tearDown(() => tmp.deleteSync(recursive: true));

      Future<VerifiedPackage> verify(List<ZipEntry> entries) async {
        final staged = await ArchiveReader(stagingBase: tmp)
            .readBytes(buildZip(entries));
        return PackageVerifier(keyring: _firstParty.keyring).verify(staged);
      }

      Future<PackageError> reject(List<ZipEntry> entries) async {
        try {
          await verify(entries);
        } on PackageException catch (e) {
          return e.errors.first;
        }
        fail('the package was accepted');
      }

      test('signed by the first-party key', () async {
        final p = await verify(await signedPackageEntries(_fp));
        expect(p.trust, isA<FirstPartySigned>());
        expect(p.trust.publisherKey, _fp.key);
        expect(
          classifyPackageTrust(p.trust, _firstParty),
          TrustLevel.firstParty,
        );
      });

      test('signed by another key: unverified, key kept for pinning', () async {
        final p = await verify(await signedPackageEntries(_other));
        expect(p.trust, isA<PublisherSigned>());
        expect((p.trust as PublisherSigned).knownKey, isFalse);
        expect(p.trust.publisherKey, _other.key);
        expect(
          classifyPackageTrust(p.trust, _firstParty),
          TrustLevel.unverified,
        );
      });

      test('unsigned: unverified, no key', () async {
        final p = await verify(await signedPackageEntries(null));
        expect(p.trust, isA<Unsigned>());
        expect(p.trust.publisherKey, isNull);
        expect(
          classifyPackageTrust(p.trust, _firstParty),
          TrustLevel.unverified,
        );
      });

      test(
        'a corrupted first-party signature is refused, not unverified',
        () async {
          final good = await signedPackageEntries(_fp);
          final file = jsonDecode(
            utf8.decode(good.firstWhere((e) => e.name == 'signature').data),
          ) as Map<String, Object?>;
          final sig = decodeBase64UrlUnpadded(file['sig']! as String, 64)!;
          sig[10] ^= 0x01;
          final error = await reject(
            await signedPackageEntries(
              _fp,
              signature: SignatureFile.encode(keyId: _fp.keyId, signature: sig),
            ),
          );
          expect(error.code, PackageErrorCode.packageBadSignature);
        },
      );

      test('a first-party key id signed by another key is refused', () async {
        final manifest = packageManifest(
          bundle: utf8.encode(bundleSource),
          keyId: _fp.keyId,
        );
        final error = await reject(
          await signedPackageEntries(
            _fp,
            signature: await _other.signatureFileFor(
              manifest,
              keyId: _fp.keyId,
            ),
          ),
        );
        expect(error.code, PackageErrorCode.packageBadSignature);
      });

      test('a wrong-length key id is refused', () async {
        final short = _fp.keyId.substring(0, 50);
        final error = await reject(
          await signedPackageEntries(
            _fp,
            overrides: {'keyId': short},
            signature: await _fp.signatureFileFor(
              packageManifest(bundle: utf8.encode(bundleSource), keyId: short),
              keyId: short,
            ),
          ),
        );
        expect(error.code, PackageErrorCode.manifestInvalidField);
      });
    });
  });

  group('pin transitions (comparePin)', () {
    // (description, pin, signer, rotation, expected decision type,
    // full consent?)
    test('every transition', () {
      final verified = _verified1;
      final rows =
          <(String, KeyPin?, TestSigningKey?, RotationCheck?, Type, bool?)>[
            ('no pin, signed', null, _pub, null, NewPin, true),
            ('no pin, unsigned', null, null, null, NewPin, true),
            ('no pin, first-party', null, _fp, null, NewPin, true),
            ('key, same key', _pin(_pub.key), _pub, null, SamePublisher, false),
            (
              'key, other key',
              _pin(_pub.key),
              _other,
              null,
              DifferentPublisher,
              null,
            ),
            (
              'key, first-party key over unverified pin',
              _pin(_pub.key),
              _fp,
              null,
              DifferentPublisher,
              null,
            ),
            (
              'key, unsigned',
              _pin(_pub.key),
              null,
              null,
              UnsignedReplacingSigned,
              null,
            ),
            (
              'key, rotated key',
              _pin(_pub.key),
              _k3,
              verified,
              RotatedPublisher,
              false,
            ),
            (
              'key, rotation to another key',
              _pin(_pub.key),
              _k4,
              verified,
              DifferentPublisher,
              null,
            ),
            (
              'key, rejected rotation',
              _pin(_pub.key),
              _k3,
              const RotationRejected(RotationFailure.badSignature),
              DifferentPublisher,
              null,
            ),
            (
              'first-party pin, new first-party key',
              _pin(_k3.key, trust: TrustLevel.firstParty),
              _fp,
              null,
              FirstPartySuccessor,
              false,
            ),
            (
              'first-party pin, unverified key',
              _pin(_k3.key, trust: TrustLevel.firstParty),
              _other,
              null,
              DifferentPublisher,
              null,
            ),
            (
              'first-party pin, retired first-party key',
              _pin(_k3.key, trust: TrustLevel.firstParty, retired: [_fp.keyId]),
              _fp,
              null,
              DifferentPublisher,
              null,
            ),
            (
              'first-party pin, unsigned',
              _pin(_fp.key, trust: TrustLevel.firstParty),
              null,
              null,
              UnsignedReplacingSigned,
              null,
            ),
            (
              'unsigned pin, unsigned',
              _pin(null),
              null,
              null,
              UnsignedReconsent,
              true,
            ),
            (
              'unsigned pin, signed',
              _pin(null),
              _pub,
              null,
              SignedReplacingUnsigned,
              true,
            ),
            (
              'unsigned pin, first-party',
              _pin(null),
              _fp,
              null,
              SignedReplacingUnsigned,
              true,
            ),
          ];
      for (final (name, pin, signer, rotation, type, fullConsent) in rows) {
        final d = comparePin(
          pluginId: _id,
          pin: pin,
          signer: signer?.key,
          trust: classifyTrust(signer?.key, _firstParty),
          rotation: rotation,
        );
        expect(d.runtimeType, type, reason: name);
        expect(d.pin, pin, reason: name);
        expect(d.signer, signer?.key, reason: name);
        if (d is PinAccepted) {
          expect(d.requiresFullConsent, fullConsent, reason: name);
          expect(d.isUpdate, pin != null, reason: name);
        } else {
          expect(fullConsent, isNull, reason: name);
        }
      }
    });

    test('a different publisher reports why the rotation failed', () {
      final none = comparePin(
        pluginId: _id,
        pin: _pin(_pub.key),
        signer: _other.key,
        trust: TrustLevel.unverified,
      );
      expect((none as DifferentPublisher).rotationFailure, isNull);
      final rejected = comparePin(
        pluginId: _id,
        pin: _pin(_pub.key),
        signer: _other.key,
        trust: TrustLevel.unverified,
        rotation: const RotationRejected(RotationFailure.expired),
      );
      expect(
        (rejected as DifferentPublisher).rotationFailure,
        RotationFailure.expired,
      );
    });

    test('a revoked signer is refused with or without a pin', () {
      bool revoked(String id) => id == _pub.keyId;
      for (final pin in [null, _pin(_pub.key), _pin(null), _pin(_other.key)]) {
        final d = comparePin(
          pluginId: _id,
          pin: pin,
          signer: _pub.key,
          trust: TrustLevel.unverified,
          isRevoked: revoked,
        );
        expect(d, isA<RevokedPublisher>(), reason: '$pin');
      }
      // A first-party successor replaces a revoked first-party key.
      final d = comparePin(
        pluginId: _id,
        pin: _pin(_pub.key, trust: TrustLevel.firstParty),
        signer: _fp.key,
        trust: TrustLevel.firstParty,
        isRevoked: revoked,
      );
      expect(d, isA<FirstPartySuccessor>());
    });

    test('next pin state of each accepted decision', () {
      final rotated = comparePin(
        pluginId: _id,
        pin: _pin(_pub.key, sequence: 2, retired: [_other.keyId]),
        signer: _k3.key,
        trust: TrustLevel.unverified,
        rotation: _verified3,
      ) as PinAccepted;
      expect(rotated.nextSequence, 3);
      expect(rotated.nextRetiredKeyIds, [_other.keyId, _pub.keyId]);

      final same = comparePin(
        pluginId: _id,
        pin: _pin(_pub.key, sequence: 2, retired: [_other.keyId]),
        signer: _pub.key,
        trust: TrustLevel.unverified,
      ) as PinAccepted;
      expect(same.nextSequence, 2);
      expect(same.nextRetiredKeyIds, [_other.keyId]);

      final successor = comparePin(
        pluginId: _id,
        pin: _pin(_k3.key, trust: TrustLevel.firstParty),
        signer: _fp.key,
        trust: TrustLevel.firstParty,
      ) as PinAccepted;
      expect(successor.nextRetiredKeyIds, [_k3.keyId]);
    });

    test('argument errors', () {
      expect(
        () => comparePin(
          pluginId: _id,
          pin: null,
          signer: null,
          trust: TrustLevel.firstParty,
        ),
        throwsArgumentError,
      );
      expect(
        () => comparePin(
          pluginId: 'org.example.other',
          pin: _pin(_pub.key),
          signer: _pub.key,
          trust: TrustLevel.unverified,
        ),
        throwsArgumentError,
      );
    });
  });

  group('rotation statements', () {
    final now = DateTime.utc(2026, 12, 10);

    Future<RotationCheck> check(
      List<List<int>> files, {
      PublisherKey? pinned,
      bool unsigned = false,
      int sequence = 0,
      List<String> retired = const [],
      TestSigningKey? signer,
      KeyRevocationCheck isRevoked = noKeyRevoked,
    }) => verifyRotationChain(
      pluginId: _id,
      pinnedKey: unsigned ? null : (pinned ?? _pub.key),
      pinnedSequence: sequence,
      retiredKeyIds: retired,
      signer: (signer ?? _k3).key,
      statementFiles: files,
      now: now,
      isRevoked: isRevoked,
    );

    void expectFailure(RotationCheck c, RotationFailure f) {
      expect(c, isA<RotationRejected>());
      expect((c as RotationRejected).failure, f);
    }

    test('a single valid statement', () async {
      final c = await check([
        await _rotation(_pub, from: _pub.keyId, to: _k3.keyId, sequence: 1),
      ]);
      expect(c, isA<RotationVerified>());
      c as RotationVerified;
      expect(c.newKey, _k3.key);
      expect(c.sequence, 1);
      expect(c.retiredKeyIds, [_pub.keyId]);
    });

    test('a valid chain of two', () async {
      final c = await check(
        [
          await _rotation(_pub, from: _pub.keyId, to: _k3.keyId, sequence: 6),
          await _rotation(_k3, from: _k3.keyId, to: _k4.keyId, sequence: 7),
        ],
        sequence: 5,
        signer: _k4,
      );
      expect(c, isA<RotationVerified>());
      c as RotationVerified;
      expect(c.sequence, 7);
      expect(c.retiredKeyIds, [_pub.keyId, _k3.keyId]);
    });

    test(
      'notAfter in the future is accepted, in the past is expired',
      () async {
        final ok = await check([
          await _rotation(
            _pub,
            from: _pub.keyId,
            to: _k3.keyId,
            sequence: 1,
            notAfter: now.add(const Duration(seconds: 1)),
          ),
        ]);
        expect(ok, isA<RotationVerified>());
        expectFailure(
          await check([
            await _rotation(
              _pub,
              from: _pub.keyId,
              to: _k3.keyId,
              sequence: 1,
              notAfter: now.subtract(const Duration(seconds: 1)),
            ),
          ]),
          RotationFailure.expired,
        );
      },
    );

    test('another plugin id', () async {
      expectFailure(
        await check([
          await _rotation(
            _pub,
            from: _pub.keyId,
            to: _k3.keyId,
            sequence: 1,
            pluginId: 'org.example.other',
          ),
        ]),
        RotationFailure.wrongPlugin,
      );
    });

    test('signed and named by a key that is not pinned', () async {
      expectFailure(
        await check([
          await _rotation(
            _other,
            from: _other.keyId,
            to: _k3.keyId,
            sequence: 1,
          ),
        ]),
        RotationFailure.notFromPinnedKey,
      );
    });

    test('naming the pinned key but signed by another key', () async {
      expectFailure(
        await check([
          await _rotation(_other, from: _pub.keyId, to: _k3.keyId, sequence: 1),
        ]),
        RotationFailure.badSignature,
      );
    });

    test('a broken chain link', () async {
      expectFailure(
        await check([
          await _rotation(_pub, from: _pub.keyId, to: _k3.keyId, sequence: 1),
          await _rotation(
            _other,
            from: _other.keyId,
            to: _k4.keyId,
            sequence: 2,
          ),
        ], signer: _k4),
        RotationFailure.notFromPinnedKey,
      );
    });

    test('self-referential', () async {
      expectFailure(
        await check([
          await _rotation(_pub, from: _pub.keyId, to: _pub.keyId, sequence: 1),
        ], signer: _pub),
        RotationFailure.selfReferential,
      );
    });

    test('a loop back to the pinned key', () async {
      expectFailure(
        await check([
          await _rotation(_pub, from: _pub.keyId, to: _k3.keyId, sequence: 1),
          await _rotation(_k3, from: _k3.keyId, to: _pub.keyId, sequence: 2),
        ], signer: _pub),
        RotationFailure.loop,
      );
    });

    test('a loop to a key retired before', () async {
      expectFailure(
        await check(
          [await _rotation(_pub, from: _pub.keyId, to: _k3.keyId, sequence: 4)],
          sequence: 3,
          retired: [_k3.keyId],
        ),
        RotationFailure.loop,
      );
    });

    test('a replayed sequence', () async {
      expectFailure(
        await check([
          await _rotation(_pub, from: _pub.keyId, to: _k3.keyId, sequence: 2),
        ], sequence: 2),
        RotationFailure.replayed,
      );
    });

    test('a sequence gap', () async {
      expectFailure(
        await check([
          await _rotation(_pub, from: _pub.keyId, to: _k3.keyId, sequence: 3),
        ], sequence: 1),
        RotationFailure.sequenceGap,
      );
      expectFailure(
        await check([
          await _rotation(_pub, from: _pub.keyId, to: _k3.keyId, sequence: 1),
          await _rotation(_k3, from: _k3.keyId, to: _k4.keyId, sequence: 3),
        ], signer: _k4),
        RotationFailure.sequenceGap,
      );
    });

    test('the chain does not reach the package signer', () async {
      expectFailure(
        await check([
          await _rotation(_pub, from: _pub.keyId, to: _k3.keyId, sequence: 1),
        ], signer: _k4),
        RotationFailure.doesNotReachSigner,
      );
    });

    test('a revoked old, new or pinned key', () async {
      final file = await _rotation(
        _pub,
        from: _pub.keyId,
        to: _k3.keyId,
        sequence: 1,
      );
      expectFailure(
        await check([file], isRevoked: (id) => id == _pub.keyId),
        RotationFailure.revokedKey,
      );
      expectFailure(
        await check([file], isRevoked: (id) => id == _k3.keyId),
        RotationFailure.revokedKey,
      );
    });

    test('an unsigned pin cannot be rotated', () async {
      expectFailure(
        await check([
          await _rotation(_pub, from: _pub.keyId, to: _k3.keyId, sequence: 1),
        ], unsigned: true),
        RotationFailure.unsignedPin,
      );
    });

    test('no statements, too many statements', () async {
      expectFailure(await check([]), RotationFailure.notFromPinnedKey);
      final file = await _rotation(
        _pub,
        from: _pub.keyId,
        to: _k3.keyId,
        sequence: 1,
      );
      expectFailure(
        await check(List.filled(maxRotationChainLength + 1, file)),
        RotationFailure.chainTooLong,
      );
    });

    test('a pin that retired too many keys cannot rotate', () async {
      expectFailure(
        await check([
          await _rotation(_pub, from: _pub.keyId, to: _k3.keyId, sequence: 1),
        ], retired: List.filled(maxRetiredKeys, _other.keyId)),
        RotationFailure.tooManyRotations,
      );
    });

    test('a signature without the domain prefix does not verify', () async {
      final body = RotationStatement.body(
        pluginId: _id,
        fromKeyId: _pub.keyId,
        toKeyId: _k3.keyId,
        sequence: 1,
      );
      final file = RotationStatement.encode(
        body,
        await _pub.signBytes(canonicalJson(body)),
      );
      expectFailure(await check([file]), RotationFailure.badSignature);
    });

    test('a manifest signature is not a rotation signature', () async {
      // Sign the statement body as if it were a manifest (the package
      // signature's message): it must not verify as a rotation.
      final body = RotationStatement.body(
        pluginId: _id,
        fromKeyId: _pub.keyId,
        toKeyId: _k3.keyId,
        sequence: 1,
      );
      final sigFile = jsonDecode(
        utf8.decode(await _pub.signatureFileFor(body)),
      ) as Map<String, Object?>;
      final file = utf8.encode(
        jsonEncode({
          'statement': body,
          'alg': 'ed25519',
          'sig': sigFile['sig'],
        }),
      );
      expectFailure(await check([file]), RotationFailure.badSignature);
    });

    group('strict parsing', () {
      late Map<String, Object?> body;
      late String sig;
      setUp(() async {
        body = RotationStatement.body(
          pluginId: _id,
          fromKeyId: _pub.keyId,
          toKeyId: _k3.keyId,
          sequence: 1,
        );
        sig = encodeBase64UrlUnpadded(
          await _pub.signBytes(RotationStatement.messageToSign(body)),
        );
      });

      List<int> file(Map<String, Object?> b, {Map<String, Object?>? outer}) =>
          utf8.encode(
            jsonEncode(outer ?? {'statement': b, 'alg': 'ed25519', 'sig': sig}),
          );

      test('the well-formed file parses and verifies', () async {
        final s = RotationStatement.parse(file(body));
        expect(s.pluginId, _id);
        expect(s.fromKey, _pub.key);
        expect(s.toKey, _k3.key);
        expect(s.sequence, 1);
        expect(s.notAfter, isNull);
        expect(await s.verifySignature(), isTrue);
      });

      final cases = <String, List<int> Function(Map<String, Object?>, String)>{
        'not JSON': (b, s) => utf8.encode('rotation'),
        'extra outer member': (b, s) => utf8.encode(
          jsonEncode({'statement': b, 'alg': 'ed25519', 'sig': s, 'x': 1}),
        ),
        'missing sig': (b, s) =>
            utf8.encode(jsonEncode({'statement': b, 'alg': 'ed25519'})),
        'other alg': (b, s) => utf8.encode(
          jsonEncode({'statement': b, 'alg': 'Ed25519', 'sig': s}),
        ),
        'padded sig': (b, s) => utf8.encode(
          jsonEncode({'statement': b, 'alg': 'ed25519', 'sig': '$s=='}),
        ),
        'short sig': (b, s) => utf8.encode(
          jsonEncode({
            'statement': b,
            'alg': 'ed25519',
            'sig': s.substring(0, 80),
          }),
        ),
        'extra statement member': (b, s) => _wrap({...b, 'note': 'x'}, s),
        'missing sequence': (b, s) => _wrap({...b}..remove('sequence'), s),
        'wrong type': (b, s) => _wrap({...b, 'type': 'rotation'}, s),
        'version 2': (b, s) => _wrap({...b, 'version': 2}, s),
        'sequence 0': (b, s) => _wrap({...b, 'sequence': 0}, s),
        'sequence 1.0': (b, s) => utf8.encode(
          utf8
              .decode(_wrap(b, s))
              .replaceFirst('"sequence":1', '"sequence":1.0'),
        ),
        'sequence too large': (b, s) =>
            _wrap({...b, 'sequence': maxRotationSequence + 1}, s),
        'sequence as text': (b, s) => _wrap({...b, 'sequence': '1'}, s),
        'invalid plugin id': (b, s) => _wrap({...b, 'pluginId': 'Plugin'}, s),
        'bad from key': (b, s) =>
            _wrap({...b, 'fromKeyId': _pub.keyId.substring(0, 50)}, s),
        'bad to key': (b, s) => _wrap({...b, 'toKeyId': 'ed25519:'}, s),
        'notAfter without zone': (b, s) =>
            _wrap({...b, 'notAfter': '2027-01-01T00:00:00'}, s),
        'notAfter with fraction': (b, s) =>
            _wrap({...b, 'notAfter': '2027-01-01T00:00:00.000Z'}, s),
        'notAfter impossible date': (b, s) =>
            _wrap({...b, 'notAfter': '2027-02-30T00:00:00Z'}, s),
        'notAfter as number': (b, s) => _wrap({...b, 'notAfter': 1}, s),
        'duplicate member': (b, s) => utf8.encode(
          utf8
              .decode(_wrap(b, s))
              .replaceFirst('"sequence":1', '"sequence":1,"sequence":2'),
        ),
        'too large': (b, s) => [
          ..._wrap(b, s),
          ...List.filled(maxRotationStatementBytes, 0x20),
        ],
      };
      for (final MapEntry(key: name, value: make) in cases.entries) {
        test('refuses $name', () async {
          final bytes = make(body, sig);
          expect(
            () => RotationStatement.parse(bytes),
            throwsA(isA<RotationStatementFormatException>()),
          );
          expect(
            await check([bytes]),
            isA<RotationRejected>().having(
              (r) => r.failure,
              'failure',
              RotationFailure.malformed,
            ),
          );
        });
      }
    });
  });

  group('trust store', () {
    late LibraryDatabase db;
    late TrustStore store;
    late DateTime now;
    late Set<String> revoked;

    TrustStore open(LibraryDatabase on) => TrustStore(
      on,
      firstParty: _firstParty,
      clock: () => now,
      isRevoked: revoked.contains,
    );

    Future<KeyPin> install(TestSigningKey? signer, {String id = _id}) async {
      final d = await store.evaluate(pluginId: id, signer: signer?.key);
      return store.commit(d as PinAccepted);
    }

    setUp(() async {
      now = DateTime.utc(2026, 12, 10);
      revoked = {};
      db = await _migratedMemoryDb();
      store = open(db);
    });
    tearDown(() => db.close());

    test('first install pins the signing key', () async {
      expect(await store.pinFor(_id), isNull);
      final pin = await install(_pub);
      expect(pin.key, _pub.key);
      expect(pin.trust, TrustLevel.unverified);
      expect(pin.sequence, 0);
      expect(pin.revision, 1);
      final stored = await store.pinFor(_id);
      expect(stored!.key, _pub.key);
      expect(stored.isUnsigned, isFalse);
    });

    test(
      'first install of a first-party package pins it as first-party',
      () async {
        final pin = await install(_fp);
        expect(pin.trust, TrustLevel.firstParty);
      },
    );

    test(
      'first install of an unsigned package records the unsigned pin',
      () async {
        final pin = await install(null);
        expect(pin.isUnsigned, isTrue);
        expect((await store.pinFor(_id))!.isUnsigned, isTrue);
        final row = await db
            .customSelect('SELECT kind, key_id FROM plugin_key_pins')
            .getSingle();
        expect(row.data, {'kind': 'unsigned', 'key_id': null});
      },
    );

    test('trust comes from the first-party keys, not the caller', () async {
      final d = await store.evaluate(pluginId: _id, signer: _fp.key);
      expect(d.trust, TrustLevel.firstParty);
      final other = await store.evaluate(pluginId: _id, signer: _other.key);
      expect(other.trust, TrustLevel.unverified);
    });

    test('same key update keeps the pin and bumps the revision', () async {
      await install(_pub);
      final d = await store.evaluate(pluginId: _id, signer: _pub.key);
      expect(d, isA<SamePublisher>());
      final pin = await store.commit(d as PinAccepted);
      expect(pin.key, _pub.key);
      expect(pin.revision, 2);
    });

    test(
      'different key, unsigned over signed: refused, pin unchanged',
      () async {
        await install(_pub);
        expect(
          await store.evaluate(pluginId: _id, signer: _other.key),
          isA<DifferentPublisher>(),
        );
        expect(
          await store.evaluate(pluginId: _id, signer: null),
          isA<UnsignedReplacingSigned>(),
        );
        expect((await store.pinFor(_id))!.key, _pub.key);
      },
    );

    test(
      'unsigned over unsigned and signed over unsigned need full consent',
      () async {
        await install(null);
        final again = await store.evaluate(pluginId: _id, signer: null);
        expect(again, isA<UnsignedReconsent>());
        expect((again as PinAccepted).requiresFullConsent, isTrue);
        final signed = await store.evaluate(pluginId: _id, signer: _pub.key);
        expect(signed, isA<SignedReplacingUnsigned>());
        final pin = await store.commit(signed as PinAccepted);
        expect(pin.key, _pub.key);
        expect(
          await store.evaluate(pluginId: _id, signer: null),
          isA<UnsignedReplacingSigned>(),
        );
      },
    );

    test('a valid rotation moves the pin; replaying it fails', () async {
      await install(_pub);
      final statement = await _rotation(
        _pub,
        from: _pub.keyId,
        to: _k3.keyId,
        sequence: 1,
      );
      final d = await store.evaluate(
        pluginId: _id,
        signer: _k3.key,
        rotationStatements: [statement],
      );
      expect(d, isA<RotatedPublisher>());
      final pin = await store.commit(d as PinAccepted);
      expect(pin.key, _k3.key);
      expect(pin.sequence, 1);
      expect(pin.retiredKeyIds, [_pub.keyId]);

      // The old key no longer updates the plugin, even with the statement.
      final old = await store.evaluate(
        pluginId: _id,
        signer: _pub.key,
        rotationStatements: [statement],
      );
      expect(old, isA<DifferentPublisher>());
      // Replaying the applied statement does not apply again.
      final replay = await store.evaluate(
        pluginId: _id,
        signer: _k4.key,
        rotationStatements: [statement],
      );
      expect(
        (replay as DifferentPublisher).rotationFailure,
        RotationFailure.notFromPinnedKey,
      );
      // Rotating back to the retired key is a loop.
      final back = await store.evaluate(
        pluginId: _id,
        signer: _pub.key,
        rotationStatements: [
          await _rotation(_k3, from: _k3.keyId, to: _pub.keyId, sequence: 2),
        ],
      );
      expect(
        (back as DifferentPublisher).rotationFailure,
        RotationFailure.loop,
      );
      // The next rotation continues the sequence.
      final next = await store.evaluate(
        pluginId: _id,
        signer: _k4.key,
        rotationStatements: [
          await _rotation(_k3, from: _k3.keyId, to: _k4.keyId, sequence: 2),
        ],
      );
      final pin2 = await store.commit(next as PinAccepted);
      expect(pin2.sequence, 2);
      expect(pin2.retiredKeyIds, [_pub.keyId, _k3.keyId]);
    });

    test('an expired rotation is refused by the store clock', () async {
      await install(_pub);
      final statement = await _rotation(
        _pub,
        from: _pub.keyId,
        to: _k3.keyId,
        sequence: 1,
        notAfter: DateTime.utc(2026, 12, 31),
      );
      now = DateTime.utc(2027);
      final d = await store.evaluate(
        pluginId: _id,
        signer: _k3.key,
        rotationStatements: [statement],
      );
      expect(
        (d as DifferentPublisher).rotationFailure,
        RotationFailure.expired,
      );
    });

    test(
      'a revoked pinned key cannot rotate, its packages are refused',
      () async {
        await install(_pub);
        revoked.add(_pub.keyId);
        expect(
          await store.evaluate(pluginId: _id, signer: _pub.key),
          isA<RevokedPublisher>(),
        );
        final d = await store.evaluate(
          pluginId: _id,
          signer: _k3.key,
          rotationStatements: [
            await _rotation(_pub, from: _pub.keyId, to: _k3.keyId, sequence: 1),
          ],
        );
        expect(
          (d as DifferentPublisher).rotationFailure,
          RotationFailure.revokedKey,
        );
      },
    );

    test('statements are ignored when the signer is the pinned key', () async {
      await install(_pub);
      final d = await store.evaluate(
        pluginId: _id,
        signer: _pub.key,
        rotationStatements: [utf8.encode('not a statement')],
      );
      expect(d, isA<SamePublisher>());
    });

    test('a first-party key replaced by an app release', () async {
      await install(_fp);
      // The next release ships a new first-party key.
      final release = TrustStore(
        db,
        firstParty: FirstPartyKeys.of([_k3.key], productBuild: false),
        clock: () => now,
      );
      final d = await release.evaluate(pluginId: _id, signer: _k3.key);
      expect(d, isA<FirstPartySuccessor>());
      final pin = await release.commit(d as PinAccepted);
      expect(pin.key, _k3.key);
      expect(pin.trust, TrustLevel.firstParty);
      expect(pin.retiredKeyIds, [_fp.keyId]);
      // The old key's packages are no longer updates.
      expect(
        await release.evaluate(pluginId: _id, signer: _fp.key),
        isA<DifferentPublisher>(),
      );
    });

    test('removal clears the pin; the id is then a fresh install', () async {
      await install(_pub);
      expect(await store.removePin(_id), isTrue);
      expect(await store.removePin(_id), isFalse);
      expect(await store.pinFor(_id), isNull);
      final d = await store.evaluate(pluginId: _id, signer: _other.key);
      expect(d, isA<NewPin>());
      expect((d as PinAccepted).requiresFullConsent, isTrue);
    });

    test('pins are per plugin id', () async {
      await install(_pub);
      await install(_other, id: 'org.example.second');
      expect((await store.pinFor(_id))!.key, _pub.key);
      expect((await store.pinFor('org.example.second'))!.key, _other.key);
      await store.removePin('org.example.second');
      expect((await store.pinFor(_id))!.key, _pub.key);
    });

    test('invalid plugin ids are refused', () async {
      for (final id in ['', 'Plugin', 'org.example.plugin/../x', 'org']) {
        expect(() => store.pinFor(id), throwsArgumentError, reason: id);
        expect(() => store.removePin(id), throwsArgumentError, reason: id);
      }
    });

    group('atomic check-and-set', () {
      test('of two concurrent first installs exactly one pins', () async {
        final a = await store.evaluate(pluginId: _id, signer: _pub.key);
        final b = await store.evaluate(pluginId: _id, signer: _other.key);
        final results = await Future.wait([
          store
              .commit(a as PinAccepted)
              .then<Object>((p) => p, onError: (Object e) => e),
          store
              .commit(b as PinAccepted)
              .then<Object>((p) => p, onError: (Object e) => e),
        ]);
        expect(results.whereType<KeyPin>(), hasLength(1));
        expect(results.whereType<PinConflictException>(), hasLength(1));
        final winner = results.whereType<KeyPin>().single;
        expect((await store.pinFor(_id))!.key, winner.key);
      });

      test('many concurrent installs: one winner', () async {
        final keys = [_pub, _other, _k3, _k4, null];
        final decisions = [
          for (final k in keys)
            await store.evaluate(pluginId: _id, signer: k?.key) as PinAccepted,
        ];
        final results = await Future.wait([
          for (final d in decisions)
            store.commit(d).then<Object>((p) => p, onError: (Object e) => e),
        ]);
        expect(results.whereType<KeyPin>(), hasLength(1));
        expect(results.whereType<PinConflictException>(), hasLength(4));
      });

      test('a decision made before another commit is stale', () async {
        await install(_pub);
        final rotate = await store.evaluate(
          pluginId: _id,
          signer: _k3.key,
          rotationStatements: [
            await _rotation(_pub, from: _pub.keyId, to: _k3.keyId, sequence: 1),
          ],
        );
        final same = await store.evaluate(pluginId: _id, signer: _pub.key);
        await store.commit(rotate as PinAccepted);
        await expectLater(
          store.commit(same as PinAccepted),
          throwsA(isA<PinConflictException>()),
        );
        expect((await store.pinFor(_id))!.key, _k3.key);
      });

      test('a decision made before removal is stale', () async {
        await install(_pub);
        final d = await store.evaluate(pluginId: _id, signer: _pub.key);
        await store.removePin(_id);
        await expectLater(
          store.commit(d as PinAccepted),
          throwsA(isA<PinConflictException>()),
        );
        expect(await store.pinFor(_id), isNull);
      });

      test('a decision from other first-party keys cannot commit', () async {
        final other = TrustStore(
          db,
          firstParty: FirstPartyKeys.of([_other.key], productBuild: false),
        );
        final d = await other.evaluate(pluginId: _id, signer: _other.key);
        expect(d.trust, TrustLevel.firstParty);
        await expectLater(
          store.commit(d as PinAccepted),
          throwsA(isA<PinConflictException>()),
        );
        expect(await store.pinFor(_id), isNull);
      });
    });

    group('stored rows', () {
      Future<void> insert(Map<String, Object?> row) {
        final full = {
          'plugin_id': _id,
          'kind': 'key',
          'key_id': _pub.keyId,
          'trust': 'unverified',
          'sequence': 0,
          'retired_key_ids': '[]',
          'revision': 1,
          'updated_at_us': 0,
          ...row,
        };
        return db.customStatement(
          'INSERT INTO plugin_key_pins (${full.keys.join(', ')}) '
          'VALUES (${List.filled(full.length, '?').join(', ')})',
          full.values.toList(),
        );
      }

      test('the schema refuses inconsistent rows', () async {
        for (final row in <Map<String, Object?>>[
          {'kind': 'unsigned'},
          {'kind': 'key', 'key_id': null},
          {'kind': 'unsigned', 'key_id': null, 'trust': 'first-party'},
          {'kind': 'unsigned', 'key_id': null, 'sequence': 1},
          {'kind': 'other'},
          {'trust': 'verified'},
          {'sequence': -1},
          {'revision': 0},
        ]) {
          await expectLater(insert(row), throwsA(anything), reason: '$row');
        }
      });

      test('a corrupt row fails closed', () async {
        for (final row in <Map<String, Object?>>[
          {'key_id': 'ed25519:not-a-key'},
          {'retired_key_ids': 'not json'},
          {'retired_key_ids': '["ed25519:x"]'},
          {'retired_key_ids': '{}'},
        ]) {
          await db.customStatement('DELETE FROM plugin_key_pins');
          await insert(row);
          await expectLater(
            store.pinFor(_id),
            throwsA(isA<TrustStoreCorruptionException>()),
            reason: '$row',
          );
          await expectLater(
            store.evaluate(pluginId: _id, signer: _pub.key),
            throwsA(isA<TrustStoreCorruptionException>()),
            reason: '$row',
          );
        }
      });
    });

    test('pins survive closing and reopening the database', () async {
      final dir = Directory.systemTemp.createTempSync('golpo_pins_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/library.db');
      final first = LibraryDatabase(NativeDatabase(file));
      for (final step in pluginLibraryFeature().steps) {
        await step.apply(_Ctx(first));
      }
      final s1 = open(first);
      await s1.commit(
        await s1.evaluate(pluginId: _id, signer: _pub.key) as PinAccepted,
      );
      await s1.commit(
        await s1.evaluate(
          pluginId: _id,
          signer: _k3.key,
          rotationStatements: [
            await _rotation(_pub, from: _pub.keyId, to: _k3.keyId, sequence: 1),
          ],
        ) as PinAccepted,
      );
      await s1.commit(
        await s1.evaluate(pluginId: 'org.example.unsigned', signer: null)
            as PinAccepted,
      );
      await first.close();

      final second = LibraryDatabase(NativeDatabase(file));
      addTearDown(second.close);
      final s2 = open(second);
      final pin = await s2.pinFor(_id);
      expect(pin!.key, _k3.key);
      expect(pin.sequence, 1);
      expect(pin.retiredKeyIds, [_pub.keyId]);
      expect(pin.revision, 2);
      expect((await s2.pinFor('org.example.unsigned'))!.isUnsigned, isTrue);
      expect(
        await s2.evaluate(pluginId: _id, signer: _pub.key),
        isA<DifferentPublisher>(),
      );
    });
  });

  group('migration', () {
    test('version 2 with logs and storage becomes version 3', () async {
      final db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final steps = pluginLibraryFeature().steps;
      expect(steps.map((s) => s.toVersion).take(3), [1, 2, 3]);
      expect(steps[2].name, pluginKeyPinsStepName);
      await steps[0].apply(_Ctx(db));
      await steps[1].apply(_Ctx(db));
      await db.customStatement(
        'INSERT INTO plugin_logs (plugin_id, time_us, level, message, '
        'from_host, size_bytes) VALUES (?, ?, ?, ?, ?, ?)',
        ['p', 1, 'info', 'hello', 0, 70],
      );
      final kv = PluginStorageService(db);
      await kv.set(_id, 'k', {'v': 1});

      await steps[2].apply(_Ctx(db));

      final logs = await db
          .customSelect('SELECT message FROM plugin_logs')
          .get();
      expect(logs.single.read<String>('message'), 'hello');
      expect(await kv.get(_id, 'k'), {'v': 1});
      final store = TrustStore(db, firstParty: _firstParty);
      expect(await store.pinFor(_id), isNull);
      final pin = await store.commit(
        await store.evaluate(pluginId: _id, signer: _pub.key) as PinAccepted,
      );
      expect(pin.key, _pub.key);
    });

    test('the feature registers plugin_key_pins under the plugin prefix', () {
      final feature = pluginLibraryFeature();
      expect(feature.tables, contains(keyPinsTable));
      expect(feature.backupSections, isEmpty);
    });
  });
}

Uint8List _wrap(Map<String, Object?> body, String sig) =>
    utf8.encode(jsonEncode({'statement': body, 'alg': 'ed25519', 'sig': sig}));

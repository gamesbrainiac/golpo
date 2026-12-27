// Revocation list loader (PLG-503; design D9 "Revocation (v1)", D18;
// plugin-management spec, "Revocation"). Every key here is TEST ONLY.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel, unknownLabel;
import 'package:test/test.dart';

import '../support/package_signer.dart';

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

Future<LibraryDatabase> _migrated(LibraryDatabase db) async {
  for (final step in pluginLibraryFeature().steps) {
    await step.apply(_Ctx(db));
  }
  return db;
}

Future<LibraryDatabase> _memoryDb() async {
  final db = await _migrated(LibraryDatabase(NativeDatabase.memory()));
  addTearDown(db.close);
  return db;
}

/// [path] inside this package; tests run with the package or the
/// repository root as working directory.
File _packageFile(String path) => [
  File('packages/golpo_plugin_host/$path'),
  File(path),
].firstWhere((f) => f.existsSync(), orElse: () => File(path));

late TestSigningKey _fp; // TEST ONLY first-party key (the placeholder)
late TestSigningKey _fp2; // a second TEST ONLY first-party key
late TestSigningKey _pub; // TEST ONLY publisher key
late TestSigningKey _other; // TEST ONLY unknown key
late FirstPartyKeys _firstParty;

final _hashA = 'a' * 64;
final _hashB = '0123456789abcdef' * 4;
const _id = 'org.example.plugin';

SemanticVersion _v(String text) => SemanticVersion.tryParse(text)!;

Map<String, Object?> _body(
  int sequence, {
  List<Map<String, Object?>> packages = const [],
  List<Map<String, Object?>> keys = const [],
  List<Map<String, Object?>> plugins = const [],
}) => RevocationList.body(
  sequence: sequence,
  packages: packages,
  keys: keys,
  plugins: plugins,
);

Future<Uint8List> _signed(
  Map<String, Object?> body, {
  TestSigningKey? by,
  String? keyId,
}) => signRevocationList(body, by ?? _fp, keyId: keyId);

/// A list with one entry of each kind.
Future<Uint8List> _full(int sequence, {TestSigningKey? by}) => _signed(
  _body(
    sequence,
    packages: [
      {'bundleSha256': _hashA, 'reason': 'malicious behaviour'},
    ],
    keys: [
      {'keyId': _other.keyId, 'reason': 'publisher key compromised'},
    ],
    plugins: [
      {'pluginId': _id, 'reason': 'removed by its author'},
      {
        'pluginId': 'org.example.versioned',
        'versions': ['1.2.3', '2.0.0-beta.1'],
        'reason': 'leaks tokens',
      },
    ],
  ),
  by: by,
);

/// Replaces the signed `list` with [edit]'s result, keeping the signature.
Uint8List _tamper(
  Uint8List file,
  Map<String, Object?> Function(Map<String, Object?> list) edit,
) {
  final json = jsonDecode(utf8.decode(file)) as Map<String, Object?>;
  json['list'] = edit(
    Map<String, Object?>.of(json['list']! as Map<String, Object?>),
  );
  return utf8.encode(jsonEncode(json));
}

Uint8List _rewrite(
  Uint8List file,
  void Function(Map<String, Object?> json) edit,
) {
  final json = jsonDecode(utf8.decode(file)) as Map<String, Object?>;
  edit(json);
  return utf8.encode(jsonEncode(json));
}

Future<int> _storedSequence(LibraryDatabase db) async {
  final rows = await db
      .customSelect('SELECT sequence FROM plugin_revocation_state')
      .get();
  return rows.isEmpty ? 0 : rows.single.read<int>('sequence');
}

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    _fp = await TestSigningKey.fromLabel(firstPartyLabel);
    _fp2 = await TestSigningKey.fromLabel('golpo TEST ONLY revocation key 2');
    _pub = await TestSigningKey.fromLabel(pinnedLabel);
    _other = await TestSigningKey.fromLabel(unknownLabel);
    _firstParty = FirstPartyKeys.of([_fp.key], productBuild: false);
  });

  group('the shipped list', () {
    final file = _packageFile(revocationListAssetPath);

    test('is declared as an asset of this package', () {
      final pubspec = _packageFile('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('    - $revocationListAssetPath\n'));
      expect(
        revocationListAssetKey,
        'packages/golpo_plugin_host/assets/trust/revoked.json',
      );
    });

    // Fails on purpose when first_party_keys.json changes and the list is
    // not re-signed with the new key (docs/first-party-key.md).
    test('verifies under the shipped first-party keys', () async {
      final keys = FirstPartyKeys.parse(
        _packageFile(firstPartyKeysAssetPath).readAsBytesSync(),
        productBuild: false,
      );
      final list = RevocationList.parse(file.readAsBytesSync());
      expect(await list.verify(keys), isNull);
      expect(list.sequence, greaterThanOrEqualTo(1));
    });

    test('loads into a fresh database as the list in force', () async {
      final keys = FirstPartyKeys.parse(
        _packageFile(firstPartyKeysAssetPath).readAsBytesSync(),
        productBuild: false,
      );
      final service = RevocationService(await _memoryDb(), firstParty: keys);
      final result = await service.load(file.readAsBytesSync());
      expect(result.failures, isEmpty);
      expect(result.snapshot.source, RevocationSource.shipped);
    });

    test('is written exactly as the signing tools write a list', () {
      final bytes = file.readAsBytesSync();
      final json = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
      final written = RevocationList.encode(
        json['list']! as Map<String, Object?>,
        keyId: json['keyId']! as String,
        signature: base64Url.decode(
          base64Url.normalize(json['sig']! as String),
        ),
      );
      expect(utf8.decode(bytes), utf8.decode(written));
    });
  });

  test('signing an empty list gives the same signature every time', () async {
    // The development list as it was first shipped, signed by the TEST ONLY
    // first-party key.
    final json = jsonDecode(
      utf8.decode(await _signed(_body(1))),
    ) as Map<String, Object?>;
    expect(json['keyId'], _fp.keyId);
    expect(
      json['sig'],
      'e5M1B51rBBvxGPqpmnESzcHMjzmMHw_l9nLa8z9Y2lankjghcXxfesGzjuNkPkwKZ0R8'
      'yOfsIUkStJkl0pfNCQ',
    );
  });

  group('format', () {
    test('a valid list parses, verifies and indexes every kind', () async {
      final list = RevocationList.parse(await _full(3));
      expect(await list.verify(_firstParty), isNull);
      expect(list.sequence, 3);
      expect(list.signerKeyId, _fp.keyId);
      expect(list.length, 4);
      expect(list.packageRevocation(_hashA)?.reason, 'malicious behaviour');
      expect(list.packageRevocation(_hashB), isNull);
      expect(list.keyRevocation(_other.keyId)?.reason, contains('compromised'));
      expect(list.keyRevocation(_pub.keyId), isNull);
      expect(list.pluginRevocation(_id)?.versions, isNull);
      expect(list.digest, hasLength(64));
    });

    test('the digest ignores formatting and the signing key', () async {
      final two = FirstPartyKeys.of([_fp.key, _fp2.key], productBuild: false);
      final a = RevocationList.parse(await _full(3));
      final b = RevocationList.parse(await _full(3, by: _fp2));
      final compact = RevocationList.parse(
        utf8.encode(jsonEncode(jsonDecode(utf8.decode(await _full(3))))),
      );
      expect(await b.verify(two), isNull);
      expect(b.digest, a.digest);
      expect(compact.digest, a.digest);
      expect(RevocationList.parse(await _full(4)).digest, isNot(a.digest));
    });

    test('an empty list is valid', () async {
      final list = RevocationList.parse(await _signed(_body(1)));
      expect(await list.verify(_firstParty), isNull);
      expect(list.length, 0);
    });

    test('a valid reason keeps non-Latin text', () async {
      final list = RevocationList.parse(
        await _signed(
          _body(
            1,
            packages: [
              {'bundleSha256': _hashA, 'reason': 'ক্ষতিকর আচরণ – malicious'},
            ],
          ),
        ),
      );
      expect(list.packages.single.reason, 'ক্ষতিকর আচরণ – malicious');
    });

    final ok = {'bundleSha256': _hashA, 'reason': 'r'};
    Map<String, Object?> plugin(Object? versions) => {
      'pluginId': _id,
      'versions': versions,
      'reason': 'r',
    };
    final malformedBodies = <String, Map<String, Object?> Function()>{
      'type wrong': () => {..._body(1), 'type': 'golpo-key-rotation'},
      'type missing': () => _body(1)..remove('type'),
      'version 1.0': () => {..._body(1), 'version': 1.0},
      'version as text': () => {..._body(1), 'version': '1'},
      'version missing': () => _body(1)..remove('version'),
      'unknown member': () => {..._body(1), 'issued': '2026-12-10'},
      'packages missing': () => _body(1)..remove('packages'),
      'keys missing': () => _body(1)..remove('keys'),
      'plugins missing': () => _body(1)..remove('plugins'),
      'sequence 0': () => _body(0),
      'sequence negative': () => _body(-1),
      'sequence too large': () => _body(maxRevocationSequence + 1),
      'sequence fractional': () => {..._body(1), 'sequence': 1.5},
      'sequence as text': () => {..._body(1), 'sequence': '1'},
      'sequence missing': () => _body(1)..remove('sequence'),
      'packages not an array': () => {..._body(1), 'packages': ok},
      'keys null': () => {..._body(1), 'keys': null},
      'entry not an object': () => {
        ..._body(1),
        'packages': ['x'],
      },
      'package entry extra member': () => _body(
        1,
        packages: [
          {...ok, 'note': 'x'},
        ],
      ),
      'package entry without reason': () => _body(
        1,
        packages: [
          {'bundleSha256': _hashA},
        ],
      ),
      'package hash upper case': () => _body(
        1,
        packages: [
          {'bundleSha256': 'A' * 64, 'reason': 'r'},
        ],
      ),
      'package hash short': () => _body(
        1,
        packages: [
          {'bundleSha256': 'a' * 63, 'reason': 'r'},
        ],
      ),
      'package hash twice': () => _body(1, packages: [ok, ok]),
      'key entry with a malformed key id': () => _body(
        1,
        keys: [
          {'keyId': 'ed25519:short', 'reason': 'r'},
        ],
      ),
      'key entry with a small-order key': () => _body(
        1,
        keys: [
          {
            'keyId':
                'ed25519:${encodeBase64UrlUnpadded([1, ...List.filled(31, 0)])}',
            'reason': 'r',
          },
        ],
      ),
      'key twice': () => _body(
        1,
        keys: [
          {'keyId': _pub.keyId, 'reason': 'r'},
          {'keyId': _pub.keyId, 'reason': 'other'},
        ],
      ),
      'plugin id invalid': () => _body(
        1,
        plugins: [
          {'pluginId': 'Not An Id', 'reason': 'r'},
        ],
      ),
      'plugin twice': () => _body(
        1,
        plugins: [
          {'pluginId': _id, 'reason': 'r'},
          plugin(['1.0.0']),
        ],
      ),
      'versions empty': () => _body(1, plugins: [plugin(<String>[])]),
      'versions not an array': () => _body(1, plugins: [plugin('1.0.0')]),
      'version with build metadata': () => _body(
        1,
        plugins: [
          plugin(['1.0.0+b1']),
        ],
      ),
      'version not semantic': () => _body(
        1,
        plugins: [
          plugin(['1.0']),
        ],
      ),
      'version with leading zero': () => _body(
        1,
        plugins: [
          plugin(['01.0.0']),
        ],
      ),
      'version twice': () => _body(
        1,
        plugins: [
          plugin(['1.0.0', '1.0.0']),
        ],
      ),
      'too many versions': () => _body(
        1,
        plugins: [
          plugin([
            for (var i = 0; i <= maxRevokedVersionsPerPlugin; i++) '1.0.$i',
          ]),
        ],
      ),
      'versions nested too deep': () => _body(
        1,
        plugins: [
          plugin([
            ['1.0.0'],
          ]),
        ],
      ),
      'reason empty': () => _body(
        1,
        packages: [
          {'bundleSha256': _hashA, 'reason': ''},
        ],
      ),
      'reason not text': () => _body(
        1,
        packages: [
          {'bundleSha256': _hashA, 'reason': 7},
        ],
      ),
      'reason with a line break': () => _body(
        1,
        packages: [
          {'bundleSha256': _hashA, 'reason': 'bad\nplugin'},
        ],
      ),
      'reason with a control character': () => _body(
        1,
        packages: [
          {'bundleSha256': _hashA, 'reason': 'bad\u0007'},
        ],
      ),
      'reason with a bidi override': () => _body(
        1,
        packages: [
          {'bundleSha256': _hashA, 'reason': 'safe \u202Eeulav'},
        ],
      ),
      'reason with a zero-width space': () => _body(
        1,
        packages: [
          {'bundleSha256': _hashA, 'reason': 'sa\u200Bfe'},
        ],
      ),
      'reason with surrounding space': () => _body(
        1,
        packages: [
          {'bundleSha256': _hashA, 'reason': ' bad '},
        ],
      ),
      'reason too long': () => _body(
        1,
        packages: [
          {
            'bundleSha256': _hashA,
            'reason': 'x' * (maxRevocationReasonLength + 1),
          },
        ],
      ),
      'too many entries': () => _body(
        1,
        plugins: [
          for (var i = 0; i <= maxRevocationEntries; i++)
            {'pluginId': 'p.x$i', 'reason': 'r'},
        ],
      ),
    };

    for (final MapEntry(key: name, value: make) in malformedBodies.entries) {
      test('refuses a list with $name', () async {
        final bytes = await _signed(make());
        expect(
          () => RevocationList.parse(bytes),
          throwsA(
            isA<RevocationListFormatException>().having(
              (e) => e.failure,
              'failure',
              RevocationListFailure.malformed,
            ),
          ),
        );
      });
    }

    test('the reason at its length limit is accepted', () async {
      final list = RevocationList.parse(
        await _signed(
          _body(
            1,
            packages: [
              {
                'bundleSha256': _hashA,
                'reason': 'é' * maxRevocationReasonLength,
              },
            ],
          ),
        ),
      );
      expect(list.packages.single.reason.runes, hasLength(200));
    });

    test('a newer version is unsupported, not malformed', () async {
      final bytes = await _signed({
        ..._body(1),
        'version': 2,
        'revokedAt': '2027-01-01',
      });
      expect(
        () => RevocationList.parse(bytes),
        throwsA(
          isA<RevocationListFormatException>().having(
            (e) => e.failure,
            'failure',
            RevocationListFailure.unsupportedVersion,
          ),
        ),
      );
    });

    final malformedFiles = <String, Future<List<int>> Function()>{
      'empty file': () async => const [],
      'not JSON': () async => utf8.encode('revoked'),
      'a JSON array': () async => utf8.encode('[]'),
      'a byte order mark': () async => [0xEF, 0xBB, 0xBF, ...await _full(1)],
      'trailing data': () async => [...await _full(1), ...utf8.encode('{}')],
      'invalid UTF-8': () async => [...await _full(1), 0xFF],
      'a duplicate member': () async {
        final text = utf8.decode(await _full(1));
        return utf8.encode(
          text.replaceFirst(
            '"alg": "ed25519"',
            '"alg": "ed25519", "alg": "ed25519"',
          ),
        );
      },
      'a duplicate list member': () async {
        final text = utf8.decode(await _full(1));
        return utf8.encode(
          text.replaceFirst('"sequence": 1', '"sequence": 9, "sequence": 1'),
        );
      },
      'more than the size limit': () async => [
        ...await _full(1),
        ...List.filled(maxRevocationListBytes, 0x20),
      ],
      'an extra top-level member': () async =>
          _rewrite(await _full(1), (j) => j['comment'] = 'x'),
      'no signature': () async =>
          _rewrite(await _full(1), (j) => j.remove('sig')),
      'no key id': () async =>
          _rewrite(await _full(1), (j) => j.remove('keyId')),
      'another algorithm': () async =>
          _rewrite(await _full(1), (j) => j['alg'] = 'ed448'),
      'a malformed key id': () async =>
          _rewrite(await _full(1), (j) => j['keyId'] = 'ed25519:abc'),
      'a padded signature': () async =>
          _rewrite(await _full(1), (j) => j['sig'] = '${j['sig']}=='),
      'a short signature': () async => _rewrite(
        await _full(1),
        (j) => j['sig'] = (j['sig']! as String).substring(4),
      ),
      'a list that is not an object': () async =>
          _rewrite(await _full(1), (j) => j['list'] = 'x'),
    };
    for (final MapEntry(key: name, value: make) in malformedFiles.entries) {
      test('refuses a file with $name', () async {
        final bytes = await make();
        expect(
          () => RevocationList.parse(bytes),
          throwsA(
            isA<RevocationListFormatException>().having(
              (e) => e.failure,
              'failure',
              RevocationListFailure.malformed,
            ),
          ),
        );
      });
    }
  });

  group('signature', () {
    Future<RevocationListFailure?> verify(List<int> bytes) =>
        RevocationList.parse(bytes).verify(_firstParty);

    test('a list signed by a key that is not first-party', () async {
      expect(
        await verify(await _signed(_body(1), by: _pub)),
        RevocationListFailure.unknownSigner,
      );
    });

    test('a list naming the first-party key but signed by another', () async {
      expect(
        await verify(await _signed(_body(1), by: _pub, keyId: _fp.keyId)),
        RevocationListFailure.badSignature,
      );
    });

    test('tampered content keeps nothing of the signature', () async {
      final good = await _full(2);
      for (final edit in <Map<String, Object?> Function(Map<String, Object?>)>[
        (l) => l..['sequence'] = 3,
        (l) => l..['packages'] = <Object?>[],
        (l) => l..['keys'] = <Object?>[],
        (l) => l
          ..['plugins'] = [
            {
              'pluginId': 'org.example.other',
              'reason': 'removed by its author',
            },
          ],
      ]) {
        expect(
          await verify(_tamper(good, edit)),
          RevocationListFailure.badSignature,
        );
      }
    });

    test('a flipped signature bit fails', () async {
      final good = await _full(1);
      final bad = _rewrite(good, (j) {
        final sig = decodeBase64UrlUnpadded(j['sig']! as String, 64)!;
        sig[10] ^= 1;
        j['sig'] = encodeBase64UrlUnpadded(sig);
      });
      expect(await verify(bad), RevocationListFailure.badSignature);
    });

    test('a key rotation signature over the same canonical list is not a '
        'list signature', () async {
      final body = _body(5);
      final rotationSig = await _fp.signBytes([
        ...utf8.encode(rotationSignaturePrefix),
        ...canonicalJson(body),
      ]);
      final bytes = RevocationList.encode(
        body,
        keyId: _fp.keyId,
        signature: rotationSig,
      );
      expect(await verify(bytes), RevocationListFailure.badSignature);
    });

    test('a signature over the bare canonical list (manifest style) is not a '
        'list signature', () async {
      final body = _body(5);
      final bytes = RevocationList.encode(
        body,
        keyId: _fp.keyId,
        signature: await _fp.signBytes(canonicalJson(body)),
      );
      expect(await verify(bytes), RevocationListFailure.badSignature);
    });

    test('a list signature replayed as a rotation statement fails', () async {
      final statement = RotationStatement.body(
        pluginId: _id,
        fromKeyId: _fp.keyId,
        toKeyId: _pub.keyId,
        sequence: 1,
      );
      final listSig = await _fp.signBytes([
        ...utf8.encode(revocationSignaturePrefix),
        ...canonicalJson(statement),
      ]);
      final parsed = RotationStatement.parse(
        RotationStatement.encode(statement, listSig),
      );
      expect(await parsed.verifySignature(), isFalse);
    });

    test('the prefixes differ', () {
      expect(revocationSignaturePrefix, isNot(rotationSignaturePrefix));
      expect(revocationSignaturePrefix.startsWith('{'), isFalse);
    });

    test('a list that revokes its own signer', () async {
      final bytes = await _signed(
        _body(
          1,
          keys: [
            {'keyId': _fp.keyId, 'reason': 'key compromised'},
          ],
        ),
      );
      expect(await verify(bytes), RevocationListFailure.revokedSigner);
    });
  });

  group('loader', () {
    late LibraryDatabase db;
    late RevocationService service;

    setUp(() async {
      db = await _memoryDb();
      service = RevocationService(
        db,
        firstParty: _firstParty,
        clock: () => DateTime.utc(2026, 12, 10),
      );
      addTearDown(service.close);
    });

    test('before any load nothing is known and everything is blocked', () {
      expect(service.current.isAvailable, isFalse);
      expect(service.checkKey(_pub.keyId), isA<RevocationUnknown>());
      expect(service.isKeyRevoked(_pub.keyId), isTrue);
    });

    test('a valid shipped list is accepted and stored', () async {
      final result = await service.load(await _full(1));
      expect(result.failures, isEmpty);
      expect(result.stored, isTrue);
      expect(result.snapshot.source, RevocationSource.shipped);
      expect(service.current.list?.sequence, 1);
      expect(await _storedSequence(db), 1);
      final row =
          (await db.customSelect('SELECT * FROM plugin_revocation_state').get())
              .single;
      expect(row.read<String>('digest'), result.snapshot.list!.digest);
      expect(
        row.read<int>('accepted_at_us'),
        DateTime.utc(2026, 12, 10).microsecondsSinceEpoch,
      );
    });

    test('the same list again changes nothing', () async {
      await service.load(await _full(1));
      final again = await service.load(await _full(1));
      expect(again.failures, isEmpty);
      expect(again.stored, isFalse);
      expect(again.snapshot.source, RevocationSource.shipped);
    });

    test('a higher sequence replaces the last-good list', () async {
      await service.load(await _signed(_body(1)));
      final result = await service.load(await _full(2));
      expect(result.failures, isEmpty);
      expect(result.stored, isTrue);
      expect(await _storedSequence(db), 2);
      expect(service.checkBundle(_hashA), isA<Revoked>());
    });

    test('app downgrade: an older shipped list is a rollback and the '
        'last-good list stays in force', () async {
      await service.load(await _full(2));
      final result = await service.load(await _signed(_body(1)));
      expect(result.failures, [RevocationListFailure.rollback]);
      expect(result.stored, isFalse);
      expect(result.snapshot.source, RevocationSource.lastGood);
      expect(result.snapshot.list?.sequence, 2);
      expect(await _storedSequence(db), 2);
      expect(service.checkBundle(_hashA), isA<Revoked>());
      expect(service.isKeyRevoked(_other.keyId), isTrue);
    });

    test('the same sequence with other content is refused', () async {
      await service.load(await _full(2));
      final result = await service.load(await _signed(_body(2)));
      expect(result.failures, [RevocationListFailure.sequenceReused]);
      expect(result.snapshot.source, RevocationSource.lastGood);
      expect(service.checkBundle(_hashA), isA<Revoked>());
    });

    test('the same list re-signed by another first-party key is the same '
        'list', () async {
      final two = RevocationService(
        db,
        firstParty: FirstPartyKeys.of([_fp.key, _fp2.key], productBuild: false),
      );
      addTearDown(two.close);
      await two.load(await _full(2));
      final result = await two.load(await _full(2, by: _fp2));
      expect(result.failures, isEmpty);
      expect(result.stored, isFalse);
    });

    test('a shipped list signed by a key the last-good list revokes is '
        'refused', () async {
      final two = RevocationService(
        db,
        firstParty: FirstPartyKeys.of([_fp.key, _fp2.key], productBuild: false),
      );
      addTearDown(two.close);
      await two.load(
        await _signed(
          _body(
            1,
            keys: [
              {'keyId': _fp2.keyId, 'reason': 'first-party key replaced'},
            ],
          ),
        ),
      );
      final result = await two.load(await _signed(_body(9), by: _fp2));
      expect(result.failures, [RevocationListFailure.revokedSigner]);
      expect(result.snapshot.list?.sequence, 1);
      expect(await _storedSequence(db), 1);
    });

    final failing =
        <String, (Future<List<int>?> Function(), RevocationListFailure)>{
          'missing': (() async => null, RevocationListFailure.missing),
          'malformed': (
            () async => utf8.encode('{"list":'),
            RevocationListFailure.malformed,
          ),
          'of a newer version': (
            () async => _signed({..._body(9), 'version': 2}),
            RevocationListFailure.unsupportedVersion,
          ),
          'signed by an unknown key': (
            () async => _signed(_body(9), by: _other),
            RevocationListFailure.unknownSigner,
          ),
          'tampered': (
            () async =>
                _tamper(await _full(9), (l) => l..['packages'] = <Object?>[]),
            RevocationListFailure.badSignature,
          ),
          'revoking its own signer': (
            () async => _signed(
              _body(
                9,
                keys: [
                  {'keyId': _fp.keyId, 'reason': 'r'},
                ],
              ),
            ),
            RevocationListFailure.revokedSigner,
          ),
        };

    for (final MapEntry(key: name, value: (make, failure)) in failing.entries) {
      test('a shipped list that is $name keeps the last-good list', () async {
        await service.load(await _full(2));
        final result = await service.load(await make());
        expect(result.failures, [failure]);
        expect(result.stored, isFalse);
        expect(result.snapshot.source, RevocationSource.lastGood);
        expect(result.snapshot.list?.sequence, 2);
        expect(await _storedSequence(db), 2);
        expect(service.checkBundle(_hashA), isA<Revoked>());
        expect(service.checkKey(_pub.keyId), isA<NotRevoked>());
      });

      test('a shipped list that is $name with no last-good list fails '
          'closed', () async {
        final result = await service.load(await make());
        expect(result.failures, [failure]);
        expect(result.stored, isFalse);
        expect(result.snapshot.source, RevocationSource.none);
        expect(result.snapshot.isAvailable, isFalse);
        expect(await _storedSequence(db), 0);
        for (final verdict in [
          service.checkKey(_pub.keyId),
          service.checkBundle(_hashB),
          service.checkPlugin('org.example.any'),
          service.checkPackage(
            pluginId: 'org.example.any',
            version: _v('1.0.0'),
            bundleSha256: _hashB,
          ),
        ]) {
          expect(verdict, isA<RevocationUnknown>());
          expect(verdict.blocks, isTrue);
        }
        expect(service.isKeyRevoked(_fp.keyId), isTrue);
      });
    }

    test('a corrupt stored list is reported and replaced by a valid shipped '
        'one', () async {
      await service.load(await _full(2));
      await db.customStatement(
        'UPDATE plugin_revocation_state SET list_bytes = ?',
        [Uint8List.fromList(utf8.encode('{"x":1}'))],
      );
      final result = await service.load(await _signed(_body(1)));
      expect(result.failures, [RevocationListFailure.storedStateCorrupt]);
      expect(result.stored, isTrue);
      expect(result.snapshot.list?.sequence, 1);
      expect(await _storedSequence(db), 1);
    });

    test('a stored list whose sequence or digest does not match its bytes '
        'is corrupt', () async {
      for (final sql in [
        'UPDATE plugin_revocation_state SET sequence = 7',
        "UPDATE plugin_revocation_state SET digest = '${'0' * 64}'",
      ]) {
        await service.load(await _full(2));
        await db.customStatement(sql);
        final result = await service.load(null);
        expect(result.failures, [
          RevocationListFailure.missing,
          RevocationListFailure.storedStateCorrupt,
        ]);
        expect(result.snapshot.isAvailable, isFalse);
        await db.customStatement('DELETE FROM plugin_revocation_state');
      }
    });

    test('concurrent loads keep the highest sequence', () async {
      final a = RevocationService(db, firstParty: _firstParty);
      final b = RevocationService(db, firstParty: _firstParty);
      addTearDown(a.close);
      addTearDown(b.close);
      final lists = [for (var s = 1; s <= 4; s++) await _signed(_body(s))];
      await Future.wait([
        a.load(lists[3]),
        b.load(lists[0]),
        a.load(lists[1]),
        b.load(lists[2]),
      ]);
      expect(await _storedSequence(db), 4);
    });

    test('changes emits when the list in force changes, only then', () async {
      final seen = <int?>[];
      final sub = service.changes.listen((s) => seen.add(s.list?.sequence));
      addTearDown(sub.cancel);
      await service.load(await _signed(_body(1)));
      await service.load(await _signed(_body(1)));
      await service.load(await _full(2));
      await service.load(await _signed(_body(1))); // rollback: no change
      await service.load(null); // last-good, same list: no change
      expect(seen, [1, 2]);
    });

    test('a load that fails closed after an available list emits', () async {
      final seen = <bool>[];
      final sub = service.changes.listen((s) => seen.add(s.isAvailable));
      addTearDown(sub.cancel);
      await service.load(null); // unavailable before and after: no change
      expect(seen, isEmpty);
      await service.load(await _signed(_body(1)));
      expect(seen, [true]);
      await db.customStatement(
        'UPDATE plugin_revocation_state SET sequence = 5',
      );
      await service.load(null);
      expect(seen, [true, false]);
      expect(service.isKeyRevoked(_pub.keyId), isTrue);
    });
  });

  group('last-good persistence', () {
    test('survives closing and reopening the database, offline', () async {
      final dir = Directory.systemTemp.createTempSync('revocation_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/library.db');

      final first = await _migrated(LibraryDatabase(NativeDatabase(file)));
      final s1 = RevocationService(first, firstParty: _firstParty);
      await s1.load(await _full(3));
      await s1.close();
      await first.close();

      // The next launch ships an older list (app downgrade), then none.
      final second = LibraryDatabase(NativeDatabase(file));
      addTearDown(second.close);
      final s2 = RevocationService(second, firstParty: _firstParty);
      addTearDown(s2.close);
      final downgraded = await s2.load(await _signed(_body(1)));
      expect(downgraded.failures, [RevocationListFailure.rollback]);
      expect(s2.checkBundle(_hashA), isA<Revoked>());
      final missing = await s2.load(null);
      expect(missing.failures, [RevocationListFailure.missing]);
      expect(missing.snapshot.source, RevocationSource.lastGood);
      expect((s2.checkBundle(_hashA) as Revoked).reason, 'malicious behaviour');
    });

    test(
      'a replaced first-party key does not void the last-good list',
      () async {
        final db = await _memoryDb();
        final before = RevocationService(db, firstParty: _firstParty);
        addTearDown(before.close);
        await before.load(await _full(3));
        // The next release ships only a new first-party key and a list that
        // was not re-signed: the old revocations keep holding.
        final after = RevocationService(
          db,
          firstParty: FirstPartyKeys.of([_fp2.key], productBuild: false),
        );
        addTearDown(after.close);
        final result = await after.load(await _full(4));
        expect(result.failures, [RevocationListFailure.unknownSigner]);
        expect(result.snapshot.list?.sequence, 3);
        expect(after.checkBundle(_hashA), isA<Revoked>());
      },
    );
  });

  group('lookups', () {
    late RevocationService service;

    setUp(() async {
      service = RevocationService(await _memoryDb(), firstParty: _firstParty);
      addTearDown(service.close);
      await service.load(await _full(1));
    });

    test('by plugin id: an all-versions entry matches with or without a '
        'version', () {
      expect(service.checkPlugin(_id), isA<Revoked>());
      expect(service.checkPlugin(_id, version: _v('9.9.9')), isA<Revoked>());
      expect(
        (service.checkPlugin(_id) as Revoked).reason,
        'removed by its author',
      );
      expect(service.checkPlugin('org.example.unlisted'), isA<NotRevoked>());
    });

    test('by plugin id and version: only the listed versions match', () {
      const id = 'org.example.versioned';
      expect(service.checkPlugin(id), isA<NotRevoked>());
      expect(service.checkPlugin(id, version: _v('1.2.3')), isA<Revoked>());
      expect(service.checkPlugin(id, version: _v('1.2.4')), isA<NotRevoked>());
      expect(
        service.checkPlugin(id, version: _v('2.0.0-beta.1')),
        isA<Revoked>(),
      );
      expect(service.checkPlugin(id, version: _v('2.0.0')), isA<NotRevoked>());
    });

    test('build metadata does not escape a version revocation', () {
      expect(
        service.checkPlugin(
          'org.example.versioned',
          version: _v('1.2.3+rebuilt'),
        ),
        isA<Revoked>(),
      );
    });

    test('by signer key', () {
      expect(service.checkKey(_other.keyId), isA<Revoked>());
      expect(service.isKeyRevoked(_other.keyId), isTrue);
      expect(service.isKeyRevoked(_pub.keyId), isFalse);
      expect(service.isKeyRevoked(_fp.keyId), isFalse);
      expect(service.isKeyRevoked('not a key id'), isFalse);
    });

    test('by bundle hash', () {
      expect(service.checkBundle(_hashA), isA<Revoked>());
      expect(service.checkBundle(_hashB), isA<NotRevoked>());
      expect(service.checkBundle(_hashA.toUpperCase()), isA<NotRevoked>());
    });

    test('a package is checked by key, hash, then id and version', () {
      Revocation? hit({String? key, String hash = '', String id = 'a.b.c'}) =>
          switch (service.checkPackage(
            pluginId: id,
            version: _v('1.2.3'),
            bundleSha256: hash.isEmpty ? _hashB : hash,
            signerKeyId: key,
          )) {
            Revoked(:final revocation) => revocation,
            _ => null,
          };
      expect(hit(key: _other.keyId, hash: _hashA), isA<KeyRevocation>());
      expect(hit(key: _pub.keyId, hash: _hashA), isA<PackageRevocation>());
      expect(hit(id: 'org.example.versioned'), isA<PluginRevocation>());
      expect(hit(key: _pub.keyId), isNull);
      expect(hit(), isNull);
    });

    test('the trust store refuses a package signed by a revoked key', () async {
      final db = await _memoryDb();
      final revocations = RevocationService(db, firstParty: _firstParty);
      addTearDown(revocations.close);
      await revocations.load(await _full(1));
      final store = TrustStore(
        db,
        firstParty: _firstParty,
        isRevoked: revocations.isKeyRevoked,
      );
      expect(
        await store.evaluate(pluginId: _id, signer: _other.key),
        isA<RevokedPublisher>(),
      );
      expect(
        await store.evaluate(pluginId: _id, signer: _pub.key),
        isA<NewPin>(),
      );
    });

    test('the service fits the installer and trust store seams', () async {
      final PackageRevocationCheck packages = service.isPackageRevoked;
      final KeyRevocationCheck keys = service.isKeyRevoked;
      expect(packages(_hashA), isTrue);
      expect(packages(_hashB), isFalse);
      expect(keys(_other.keyId), isTrue);
      expect(keys(_pub.keyId), isFalse);
      final unloaded = RevocationService(
        await _memoryDb(),
        firstParty: _firstParty,
      );
      addTearDown(unloaded.close);
      expect(unloaded.isPackageRevoked(_hashB), isTrue);
    });

    test('a trust store built before the first load fails closed', () async {
      final db = await _memoryDb();
      final revocations = RevocationService(db, firstParty: _firstParty);
      addTearDown(revocations.close);
      final store = TrustStore(
        db,
        firstParty: _firstParty,
        isRevoked: revocations.isKeyRevoked,
      );
      expect(
        await store.evaluate(pluginId: _id, signer: _pub.key),
        isA<RevokedPublisher>(),
      );
      await revocations.load(await _full(1));
      expect(
        await store.evaluate(pluginId: _id, signer: _pub.key),
        isA<NewPin>(),
      );
    });
  });

  group('migration', () {
    test('version 5 with data becomes version $pluginRevocationVersion and '
        'keeps the data', () async {
      final db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final steps = pluginLibraryFeature().steps;
      final index = steps.indexWhere((s) => s.name == pluginRevocationStepName);
      expect(pluginRevocationVersion, 6);
      expect(steps[index].toVersion, pluginRevocationVersion);
      expect(steps[index - 1].name, pluginInstallsStepName);
      expect(steps.take(index).map((s) => s.toVersion).last, 5);
      for (final step in steps.take(index)) {
        await step.apply(_Ctx(db));
      }
      await db.customStatement(
        'INSERT INTO plugin_logs (plugin_id, time_us, level, message, '
        'from_host, size_bytes) VALUES (?, ?, ?, ?, ?, ?)',
        ['p', 1, 'info', 'hello', 0, 70],
      );
      final pins = TrustStore(db, firstParty: _firstParty);
      await pins.commit(
        await pins.evaluate(pluginId: _id, signer: _pub.key) as PinAccepted,
      );
      await db.customStatement(
        'INSERT INTO plugin_installs (plugin_id, version, trust, key_id, '
        'source_kind, source_value, installed_at_us, enabled, manifest_json, '
        'manifest_sha256, bundle_file, bundle_sha256) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          _id,
          '1.0.0',
          'unverified',
          _pub.keyId,
          'file',
          '',
          0,
          1,
          '{}',
          '0' * 64,
          'plugin.js',
          _hashA,
        ],
      );
      await expectLater(
        db.customSelect('SELECT * FROM plugin_revocation_state').get(),
        throwsA(anything),
      );

      await steps[index].apply(_Ctx(db));

      expect(
        (await db.customSelect('SELECT message FROM plugin_logs').get()).single
            .read<String>('message'),
        'hello',
      );
      expect((await pins.pinFor(_id))?.key, _pub.key);
      expect(
        (await db
                .customSelect('SELECT bundle_sha256 FROM plugin_installs')
                .get())
            .single
            .read<String>('bundle_sha256'),
        _hashA,
      );
      final service = RevocationService(db, firstParty: _firstParty);
      addTearDown(service.close);
      expect((await service.load(await _full(1))).stored, isTrue);
    });

    test('the feature lists the table, outside the backup', () {
      final feature = pluginLibraryFeature();
      expect(feature.tables, contains(revocationStateTable));
      expect(feature.backupSections, isEmpty);
    });

    test('the table holds one row at most', () async {
      final db = await _memoryDb();
      await expectLater(
        db.customInsert(
          'INSERT INTO plugin_revocation_state VALUES (2, 1, ?, ?, 0)',
          variables: [
            Variable<String>('0' * 64),
            Variable<Uint8List>(Uint8List(1)),
          ],
        ),
        throwsA(anything),
      );
    });
  });

  test('every failure has a stable name for the app log', () {
    expect(RevocationListFailure.values.map((f) => f.name), [
      'missing',
      'malformed',
      'unsupportedVersion',
      'unknownSigner',
      'revokedSigner',
      'badSignature',
      'rollback',
      'sequenceReused',
      'storedStateCorrupt',
    ]);
    // Load results never throw for list problems and say nothing secret.
    expect(
      const RevocationListFormatException('x').toString(),
      'RevocationListFormatException: x',
    );
  });

  test(
    'the loader returns a value, never throws, for every failure kind',
    () async {
      final service = RevocationService(
        await _memoryDb(),
        firstParty: _firstParty,
      );
      addTearDown(service.close);
      unawaited(service.changes.drain<void>());
      await expectLater(service.load(const [1, 2, 3]), completes);
    },
  );
}

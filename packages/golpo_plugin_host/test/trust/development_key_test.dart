// The owner signs Golpo's plugins only before a release (add-reference-plugins
// task 2.13). Until then a changed plugin is bundled with a TEST ONLY
// signature, which a development build accepts beside the owner's key and a
// finished build never does.
@Timeout(Duration(seconds: 60))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel, unknownLabel;
import 'package:test/test.dart';

import '../support/host_world.dart';
import '../support/package_signer.dart';
import '../support/test_only_app.dart' show testOnlyKeyBytes;
import '../support/zip_builder.dart';

const _signed = 'org.golpo.librivox';
const _changed = 'org.golpo.openlibrary';

/// A bundle that lists [_signed] and [_changed] with these packages.
final class _Bundle implements BundledPluginCatalog {
  _Bundle(this.files, this.versions);
  final Map<String, Uint8List> files;
  final Map<String, String> versions;

  @override
  Future<Set<String>> reservedIds() async => files.keys.toSet();

  @override
  Future<List<BundledPluginPackage>> packages() async => [
    for (final MapEntry(key: id, value: bytes) in files.entries)
      BundledPluginPackage(
        id: id,
        version: versions[id]!,
        open: () => Stream.value(bytes),
      ),
  ];
}

void main() {
  late TestSigningKey owner;
  late TestSigningKey testOnly;
  late Uint8List keyFile;

  setUpAll(() async {
    owner = await TestSigningKey.generate(); // a throwaway one
    testOnly = await TestSigningKey.fromLabel(firstPartyLabel);
    keyFile = utf8.encode(
      jsonEncode({
        'format': firstPartyKeysFormat,
        'version': firstPartyKeysVersion,
        'keys': [owner.keyId],
      }),
    );
  });

  List<String> trusted(List<int> bytes, {required bool productBuild}) => [
    for (final k in FirstPartyKeys.ofApp(
      bytes,
      productBuild: productBuild,
    ).keys)
      k.keyId,
  ];

  group('the keys the app trusts', () {
    test('a development build adds the TEST ONLY first-party key, a finished '
        'one trusts the shipped key alone', () {
      expect(developmentKeyId, testOnly.keyId);
      expect(testOnlyKeyIds, contains(developmentKeyId));
      expect(trusted(keyFile, productBuild: false), [
        owner.keyId,
        testOnly.keyId,
      ]);
      expect(trusted(keyFile, productBuild: true), [owner.keyId]);
    });

    test('while the app ships the TEST ONLY key a development build trusts '
        'just that, and a finished one stops', () async {
      final bytes = await testOnlyKeyBytes();
      expect(trusted(bytes, productBuild: false), [testOnly.keyId]);
      expect(
        () => trusted(bytes, productBuild: true),
        throwsA(isA<PlaceholderFirstPartyKeyError>()),
      );
    });

    test('a compiled finished program never adds it, even when its caller '
        'claims a development build', () async {
      final dir = Directory.systemTemp.createTempSync('golpo-finished-keys-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final source = [
        File('test/support/finished_build_keys.dart'),
        File(
          'packages/golpo_plugin_host/test/support/finished_build_keys.dart',
        ),
      ].firstWhere((f) => f.existsSync());
      final program = '${dir.path}/keys';
      final compiled = await Process.run(Platform.resolvedExecutable, [
        'compile',
        'exe',
        source.path,
        '-o',
        program,
      ]);
      expect(compiled.exitCode, 0, reason: '${compiled.stderr}');
      final file = File('${dir.path}/keys.json')..writeAsBytesSync(keyFile);
      final run = await Process.run(program, [file.path]);
      expect(run.exitCode, 0, reason: '${run.stderr}');
      expect(const LineSplitter().convert(run.stdout as String), [
        owner.keyId,
        owner.keyId,
      ]);
    });
  });

  group('a bundle with one plugin that changed after the owner signed', () {
    late HostWorld world;
    late Map<String, String> versions;
    late Map<String, Uint8List> shipped;

    setUp(() async {
      world = await HostWorld.create();
      addTearDown(world.close);
      final packages = {
        for (final p in await world.catalog.packages()) p.id: p,
      };
      versions = {
        for (final id in [_signed, _changed]) id: packages[id]!.version,
      };
      shipped = {
        _signed: await signPackageAgain(packages[_signed]!.open(), owner),
        _changed: await signPackageAgain(packages[_changed]!.open(), testOnly),
      };
      final list = await signRevocationList(
        RevocationList.body(sequence: 1),
        owner,
      );
      world
        ..keys = (() async =>
            FirstPartyKeys.ofApp(keyFile, productBuild: world.productBuild))
        ..revocationList = (() => list)
        ..catalog = _Bundle(shipped, versions);
    });

    Future<Map<String, BundledSeedStatus>> launch() async {
      final ready = await world.launch() as PluginHostReady;
      return {for (final r in ready.seeding!.results) r.pluginId: r.status};
    }

    test('a development build installs both as Golpo plugins', () async {
      expect(await launch(), {
        _signed: BundledSeedStatus.installed,
        _changed: BundledSeedStatus.installed,
      });
      expect((await world.installedRows()).map((p) => p.trust).toSet(), {
        TrustLevel.firstParty,
      });
    });

    test('a finished build that is installed over a development build switches '
        'the changed one off, until it comes with the signature of the '
        'owner', () async {
      await launch();
      await world.host!.dispose();
      world.productBuild = true;
      await launch();
      expect(world.ready.state.stateOf(_signed), isA<PluginEnabled>());
      expect(world.ready.state.stateOf(_changed), isA<PluginLocked>());
      expect(world.ready.scheduler.pluginIds, [_signed]);

      expect(await world.ready.remove(_changed), isA<Removed>());
      shipped[_changed] = await signPackageAgain(
        Stream.value(shipped[_changed]!),
        owner,
      );
      await world.host!.dispose();
      await launch();
      final restored = await world.ready.restoreBuiltIns();
      expect(restored.of(_changed)!.status, BundledSeedStatus.installed);
      expect(world.ready.state.stateOf(_changed), isA<PluginEnabled>());
    });

    // The index marks such a package as a placeholder and a finished build
    // does not even list it; this bundle says nothing of the kind.
    test('a finished build refuses the changed one, although the bundle does '
        'not mark it', () async {
      world.productBuild = true;
      expect(await launch(), {
        _signed: BundledSeedStatus.installed,
        _changed: BundledSeedStatus.failed,
      });
      expect((await world.installedRows()).map((p) => p.pluginId), [_signed]);
    });

    test('a finished build refuses it from a file too', () async {
      world.productBuild = true;
      await launch();
      final outcome = await world.ready.install(
        PackageBytesSource(shipped[_changed]!, name: 'changed.golpo'),
        consent: (_) async => ConsentDecision.accept,
      );
      expect((outcome as PublisherRefused).decision, isA<RevokedPublisher>());
      expect((await world.installedRows()).map((p) => p.pluginId), [_signed]);
    });

    test('no build installs one that has no signature, or that of another '
        'TEST ONLY key', () async {
      final packages = {
        for (final p in await FolderBundledCatalog.app().packages()) p.id: p,
      };
      final unsigned = buildZip(
        await signedPackageEntries(
          null,
          overrides: {'id': _changed, 'version': versions[_changed]},
        ),
      );
      final others = [
        for (final label in [pinnedLabel, unknownLabel])
          await signPackageAgain(
            packages[_changed]!.open(),
            await TestSigningKey.fromLabel(label),
          ),
      ];
      for (final productBuild in [false, true]) {
        world.productBuild = productBuild;
        for (final bytes in [unsigned, ...others]) {
          world.catalog = _Bundle({_changed: bytes}, versions);
          // A finished build refuses the TEST ONLY keys by name.
          expect(await launch(), {
            _changed: productBuild && bytes != unsigned
                ? BundledSeedStatus.failed
                : BundledSeedStatus.notFirstParty,
          });
          await world.host!.dispose();
        }
      }
      expect(await world.installedRows(), isEmpty);
    });
  });
}

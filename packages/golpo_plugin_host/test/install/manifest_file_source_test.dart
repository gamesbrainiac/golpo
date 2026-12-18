// Tests for manifest-file installs (task 5.25 of add-plugin-runtime; design
// D15): a shared manifest.json plus a user-picked bundle go through the
// unpacked-source adapter and the installer's one code path, like a manifest
// link, with no network. A picked bundle that does not match the manifest is
// refused like a bad download.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart' show firstPartyLabel;
import 'package:plugin_fixtures/zip_builder.dart' show ZipEntry;
import 'package:test/test.dart';

import '../support/install_residue.dart';
import '../support/package_archive.dart' show bundleSource, manifestBytes;
import '../support/package_signer.dart';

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

Matcher _invalid(PackageErrorCode code) =>
    isA<PackageInvalid>().having((o) => o.error.code, 'code', code);

/// A stream that counts what was read from it and never ends by itself
/// (chunks of [chunk] bytes, forever).
Stream<List<int>> _endless(int chunk, void Function(int total) onRead) async* {
  var total = 0;
  while (true) {
    total += chunk;
    onRead(total);
    yield Uint8List(chunk);
  }
}

void main() {
  late Directory tmp;
  late LibraryDatabase db;
  late PluginInstaller installer;
  late List<InstallStage> stages;
  late List<ConsentRequest> consents;
  late InstallState before;
  late TestSigningKey firstParty;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('golpo-manifest-file-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    firstParty = await TestSigningKey.fromLabel(firstPartyLabel);
    stages = [];
    consents = [];
    installer = PluginInstaller(
      db: db,
      trustStore: TrustStore(
        db,
        firstParty: FirstPartyKeys.of([firstParty.key], productBuild: false),
      ),
      root: tmp,
      storeSafe: false,
      onStage: (stage) async => stages.add(stage),
    );
    before = await InstallState.capture(tmp, db);
  });

  Future<InstallOutcome> install(ManifestFileSource source) =>
      installer.install(
        source,
        consent: (request) async {
          consents.add(request);
          return ConsentDecision.decline;
        },
      );

  group('a manifest file with a picked bundle', () {
    test('a matching pair is validated and asks consent as a file', () async {
      final source = ManifestFileSource.bytes(
        manifest: manifestBytes(),
        bundle: utf8.encode(bundleSource),
        manifestName: 'manifest.json',
      );

      final outcome = await install(source);

      expect(outcome, isA<InstallCancelled>());
      expect(
        stages,
        containsAllInOrder([
          InstallStage.staging,
          InstallStage.validating,
          InstallStage.trust,
          InstallStage.consent,
        ]),
      );
      final request = consents.single;
      expect(request.sourceKind, InstallSourceKind.file);
      expect(request.sourceOrigin, 'manifest.json');
      expect(request.disclosesUpdateChecks, isFalse);
      expect(request.trust, TrustLevel.unverified);
      await expectNoResidue(tmp, db, before);
    });

    test('is a local source without an update source', () {
      final source = ManifestFileSource.bytes(
        manifest: manifestBytes(),
        bundle: utf8.encode(bundleSource),
        manifestName: 'a' * 500,
      );

      expect(source.kind, InstallSourceKind.file);
      expect(source.kind.checksForUpdates, isFalse);
      expect(source.origin.length, lessThanOrEqualTo(maxInstallOriginChars));
    });

    test('the picked file may have any name: the manifest names it', () async {
      final bytes = utf8.encode(bundleSource);
      final source = ManifestFileSource.bytes(
        manifest: manifestBytes(bundleName: 'store.js', bundle: bytes),
        bundle: bytes,
      );

      expect(await install(source), isA<InstallCancelled>());
      expect(consents, hasLength(1));
    });

    test('files on the device are read as streams', () async {
      final dir = Directory.systemTemp.createTempSync('golpo-picked-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final manifest = File('${dir.path}/manifest.json')
        ..writeAsBytesSync(manifestBytes());
      final bundle = File('${dir.path}/plugin.js')
        ..writeAsStringSync(bundleSource);

      final outcome = await install(
        ManifestFileSource.files(manifest: manifest, bundle: bundle),
      );

      expect(outcome, isA<InstallCancelled>());
      expect(consents.single.sourceOrigin, 'manifest.json');
    });

    test('a bundle that does not match the manifest is damaged', () async {
      final source = ManifestFileSource.bytes(
        manifest: manifestBytes(),
        bundle: utf8.encode('// swapped\n'),
      );

      final outcome = await install(source);

      expect(outcome, _invalid(PackageErrorCode.packageHashMismatch));
      expect((outcome as InstallRefused).userMessage, damagedPackageMessage);
      expect(consents, isEmpty);
      await expectNoResidue(tmp, db, before);
    });

    test('an empty bundle does not match either', () async {
      final outcome = await install(
        ManifestFileSource.bytes(
          manifest: manifestBytes(),
          bundle: const <int>[],
        ),
      );

      expect(outcome, isA<InstallRefused>());
      expect(consents, isEmpty);
      await expectNoResidue(tmp, db, before);
    });

    test('a manifest that is not JSON is refused', () async {
      final outcome = await install(
        ManifestFileSource.bytes(
          manifest: utf8.encode('this is not json'),
          bundle: utf8.encode(bundleSource),
        ),
      );

      expect(outcome, isA<InstallRefused>());
      expect(consents, isEmpty);
      await expectNoResidue(tmp, db, before);
    });

    test('an empty manifest is refused', () async {
      final outcome = await install(
        ManifestFileSource.bytes(
          manifest: const <int>[],
          bundle: utf8.encode(bundleSource),
        ),
      );

      expect(outcome, isA<InstallRefused>());
      await expectNoResidue(tmp, db, before);
    });

    test('a bundle name that leaves the manifest directory is refused '
        'before the bundle is read', () async {
      var bundleRead = false;
      final source = ManifestFileSource(
        manifest: Stream.value(manifestBytes(bundleName: '../plugin.js')),
        bundle: _endless(1024, (_) => bundleRead = true),
      );

      final outcome = await install(source);

      expect(outcome, _invalid(PackageErrorCode.packageBundlePathInvalid));
      expect(bundleRead, isFalse);
      await expectNoResidue(tmp, db, before);
    });

    test('a bundle name on another host is refused', () async {
      final outcome = await install(
        ManifestFileSource.bytes(
          manifest: manifestBytes(bundleName: 'https://evil.example/p.js'),
          bundle: utf8.encode(bundleSource),
        ),
      );

      expect(outcome, _invalid(PackageErrorCode.packageBundleOtherHost));
      await expectNoResidue(tmp, db, before);
    });
  });

  group('size limits', () {
    test('an oversized manifest is refused without reading it all', () async {
      var read = 0;
      final source = ManifestFileSource(
        manifest: _endless(64 * 1024, (total) => read = total),
        bundle: Stream.value(utf8.encode(bundleSource)),
      );

      final outcome = await install(source);

      expect(outcome, _invalid(PackageErrorCode.packageTooLarge));
      expect(read, lessThanOrEqualTo(maxManifestBytes + 128 * 1024));
      expect(consents, isEmpty);
      await expectNoResidue(tmp, db, before);
    });

    test('an oversized bundle is refused without reading it all', () async {
      var read = 0;
      final source = ManifestFileSource(
        manifest: Stream.value(manifestBytes()),
        bundle: _endless(256 * 1024, (total) => read = total),
      );

      final outcome = await install(source);

      expect(outcome, _invalid(PackageErrorCode.packageTooLarge));
      expect(read, lessThanOrEqualTo(maxPackageBytes + 512 * 1024));
      expect(consents, isEmpty);
      await expectNoResidue(tmp, db, before);
    });
  });

  group('trust', () {
    test('a manifest signed by the first-party key is first-party', () async {
      final entries = await signedPackageEntries(firstParty, withIcon: false);
      final source = _fromEntries(entries);

      final outcome = await install(source);

      expect(outcome, isA<InstallCancelled>());
      expect(consents.single.trust, TrustLevel.firstParty);
      await expectNoResidue(tmp, db, before);
    });

    test('a manifest signed by another key stays unverified', () async {
      final other = await TestSigningKey.fromLabel('someone-else');
      final source = _fromEntries(
        await signedPackageEntries(other, withIcon: false),
      );

      final outcome = await install(source);

      expect(outcome, isA<InstallCancelled>());
      expect(consents.single.trust, TrustLevel.unverified);
    });

    test(
      'a signature that does not belong to the manifest is refused',
      () async {
        final other = await TestSigningKey.fromLabel('someone-else');
        final good = await signedPackageEntries(firstParty, withIcon: false);
        final foreign = await signedPackageEntries(
          other,
          overrides: {'version': '9.9.9'},
        );
        final source = ManifestFileSource.bytes(
          manifest: _data(good, 'manifest.json'),
          bundle: _data(good, 'plugin.js'),
          signature: _data(foreign, 'signature'),
        );

        final outcome = await install(source);

        expect(outcome, _invalid(PackageErrorCode.packageBadSignature));
        expect(consents, isEmpty);
        await expectNoResidue(tmp, db, before);
      },
    );

    test('an unsigned manifest is unverified', () async {
      final outcome = await install(
        ManifestFileSource.bytes(
          manifest: manifestBytes(),
          bundle: utf8.encode(bundleSource),
        ),
      );

      expect(outcome, isA<InstallCancelled>());
      expect(consents.single.trust, TrustLevel.unverified);
    });
  });
}

List<int> _data(List<ZipEntry> entries, String name) =>
    entries.firstWhere((e) => e.name == name).data;

ManifestFileSource _fromEntries(List<ZipEntry> entries) =>
    ManifestFileSource.bytes(
      manifest: _data(entries, 'manifest.json'),
      bundle: _data(entries, 'plugin.js'),
      signature: entries.any((e) => e.name == 'signature')
          ? _data(entries, 'signature')
          : null,
    );

// Tests for the stored update source and the per-plugin update-check flag
// (task 5.17 of add-plugin-runtime; design D14).
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart' show firstPartyLabel;
import 'package:test/test.dart';

import '../support/fake_release_server.dart';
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

/// A source of any kind over fixed package bytes.
final class _Source implements InstallSource {
  _Source(this.kind, this.origin, this._bytes);

  @override
  final InstallSourceKind kind;
  @override
  final String origin;
  final Uint8List _bytes;

  @override
  Stream<List<int>> open() => Stream.value(_bytes);
}

String _hex(int n) => n.toRadixString(16).padLeft(64, '0');

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('version 14 adds update_checks (default on) to a version-13 database '
      'and keeps existing rows and their source', () async {
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final steps = pluginLibraryFeature().steps;
    expect(pluginUpdateChecksVersion, 14);
    expect(pluginUpdateChecksStepName, 'plugin_m0014_update_checks');
    final step14 = steps.indexWhere((s) => s.toVersion == 14);
    expect(steps[step14].name, pluginUpdateChecksStepName);
    expect(steps[step14 - 1].toVersion, 13);

    // The version-13 fixture: every earlier step, with an install row.
    for (final step in steps.take(step14)) {
      await step.apply(_Ctx(db));
    }
    Future<void> insert(String id, String kind, String value) =>
        db.customStatement(
          'INSERT INTO plugin_installs (plugin_id, version, trust, key_id, '
          'source_kind, source_value, installed_at_us, enabled, '
          'manifest_json, manifest_sha256, bundle_file, bundle_sha256) '
          "VALUES (?, '1.0.0', 'unverified', NULL, ?, ?, 1, 1, '{}', ?, "
          "'bundle.js', ?)",
          [id, kind, value, _hex(1), _hex(2)],
        );
    await insert('org.example.a', 'url', 'https://example.org/a.golpo');
    await insert('org.example.b', 'file', 'b.golpo');
    final before = await db
        .customSelect("SELECT name FROM pragma_table_info('plugin_installs')")
        .get();
    expect(
      before.map((r) => r.read<String>('name')),
      isNot(contains('update_checks')),
    );

    await steps[step14].apply(_Ctx(db));

    final rows = await db
        .customSelect(
          'SELECT plugin_id, source_kind, source_value, update_checks '
          'FROM plugin_installs ORDER BY plugin_id',
        )
        .get();
    expect(
      [
        for (final r in rows)
          (
            r.read<String>('plugin_id'),
            r.read<String>('source_kind'),
            r.read<String>('source_value'),
            r.read<int>('update_checks'),
          ),
      ],
      [
        ('org.example.a', 'url', 'https://example.org/a.golpo', 1),
        ('org.example.b', 'file', 'b.golpo', 1),
      ],
    );
    // The flag only accepts 0 and 1.
    await expectLater(
      db.customStatement('UPDATE plugin_installs SET update_checks = 2'),
      throwsA(anything),
    );
  });

  group('installing records the source', () {
    late FakeReleaseServer server;
    late LibraryDatabase db;
    late PluginInstaller installer;

    setUp(() async {
      server = await FakeReleaseServer.start();
      addTearDown(server.close);
      db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      for (final step in pluginLibraryFeature().steps) {
        await step.apply(_Ctx(db));
      }
      final firstParty = await TestSigningKey.fromLabel(firstPartyLabel);
      final scratch = Directory.systemTemp.createTempSync('golpo-usrc-');
      addTearDown(() => scratch.deleteSync(recursive: true));
      installer = PluginInstaller(
        db: db,
        trustStore: TrustStore(
          db,
          firstParty: FirstPartyKeys.of([firstParty.key], productBuild: false),
        ),
        root: scratch,
        storeSafe: false,
      );
    });

    Future<InstalledPlugin> install(InstallSource source) async {
      final outcome = await installer.install(
        source,
        consent: (_) async => ConsentDecision.accept,
      );
      expect(outcome, isA<Installed>());
      return (outcome as Installed).plugin;
    }

    test('a file install has no update source', () async {
      final plugin = await install(
        PackageBytesSource(server.package('unsigned-minimal'), name: 'x.golpo'),
      );
      expect(plugin.sourceKind, InstallSourceKind.file);
      expect(plugin.sourceValue, 'x.golpo');
      expect(plugin.updateSource, isNull);
      expect(plugin.mayCheckForUpdates, isFalse);
      expect(plugin.updateChecks, isTrue);
    });

    for (final (kind, origin) in [
      (InstallSourceKind.url, 'https://example.org/p/latest.golpo'),
      (InstallSourceKind.repo, 'https://github.com/acme/store-plugin'),
    ]) {
      test('a ${kind.name} install records its address and checks by '
          'default', () async {
        final plugin = await install(
          _Source(
            kind,
            origin,
            Uint8List.fromList(server.package('unsigned-minimal')),
          ),
        );
        expect(plugin.sourceKind, kind);
        expect(plugin.sourceValue, origin);
        expect(plugin.updateSource?.kind, kind);
        expect(plugin.updateSource?.value, origin);
        expect(plugin.mayCheckForUpdates, isTrue);

        final store = InstalledPluginStore(db);
        expect(
          await store.setUpdateChecks(plugin.pluginId, enabled: false),
          isTrue,
        );
        final off = (await store.byId(plugin.pluginId))!;
        expect(off.updateChecks, isFalse);
        expect(off.updateSource?.value, origin);
        expect(off.mayCheckForUpdates, isFalse);
        expect(await store.setUpdateChecks('org.none', enabled: true), isFalse);
      });
    }

    test('a bundled install has no update source', () async {
      final plugin = await install(
        _Source(
          InstallSourceKind.bundled,
          'bundled',
          Uint8List.fromList(server.package('unsigned-minimal')),
        ),
      );
      expect(plugin.sourceKind, InstallSourceKind.bundled);
      expect(plugin.updateSource, isNull);
    });
  });

  test('a URL is stored without userinfo, query string and fragment', () {
    expect(
      displayPackageUrl('https://user:pw@example.org:8443/a/b.golpo?t=s#f'),
      'https://example.org:8443/a/b.golpo',
    );
  });
}

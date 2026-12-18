/// Steps for the "Installed from a file" scenario of
/// `features/plugin-management/link-updates.feature` (task PLG-517): a
/// package file is installed through the real [PluginInstaller] on a scratch
/// root and an in-memory database, and the stored record is read back.
library;

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart' show firstPartyLabel;
import 'package:test/test.dart';

import '../support/fake_release_server.dart';
import '../support/package_signer.dart';

const _plugin = 'installedFilePlugin';
const _source = 'updateSourceLookup';

/// Registers the update-source steps.
void registerUpdateSourceSteps(StepRegistry registry) {
  registry
    ..define('a plugin installed from a package file', (ctx, args) async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final server = await FakeReleaseServer.start();
      addTearDown(server.close);
      final scratch = Directory.systemTemp.createTempSync('golpo_bdd_file_');
      addTearDown(() => scratch.deleteSync(recursive: true));
      final db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      for (final step in pluginLibraryFeature().steps) {
        await step.apply(_Migration(db));
      }
      final firstParty = await TestSigningKey.fromLabel(firstPartyLabel);
      final installer = PluginInstaller(
        db: db,
        trustStore: TrustStore(
          db,
          firstParty: FirstPartyKeys.of([firstParty.key], productBuild: false),
        ),
        root: scratch,
        storeSafe: false,
      );
      final outcome = await installer.install(
        PackageBytesSource(
          server.package('unsigned-minimal'),
          name: 'store.golpo',
        ),
        consent: (_) async => ConsentDecision.accept,
      );
      if (outcome is! Installed) throw StateError('Not installed: $outcome');
      ctx[_plugin] = outcome.plugin;
    })
    ..define('the host looks up the update source of that plugin', (ctx, args) {
      final plugin = ctx[_plugin];
      if (plugin is! InstalledPlugin) throw StateError('No plugin installed');
      ctx[_source] = (plugin.updateSource,);
    })
    ..define('the plugin has no update source', (ctx, args) {
      final lookup = ctx[_source];
      if (lookup is! (UpdateSource?,)) throw StateError('No lookup was made');
      expect(lookup.$1, isNull);
      expect((ctx[_plugin]! as InstalledPlugin).mayCheckForUpdates, isFalse);
    })
    ..define('the plugin states that updates must be installed by hand', (
      ctx,
      args,
    ) {
      final plugin = ctx[_plugin];
      if (plugin is! InstalledPlugin) throw StateError('No plugin installed');
      // The detail screen shows [updatesByHandNotice] exactly when there is
      // no update source.
      expect(plugin.updateSource, isNull);
      expect(updatesByHandNotice, contains('installed by hand'));
    });
}

final class _Migration implements MigrationContext {
  _Migration(this.db);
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

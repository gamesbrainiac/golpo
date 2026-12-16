// A small rig for import-time enrichment tests and steps: a real library
// database with the plugin feature, the real service, and a fake metadata
// lookup that records its calls and can be held back.
import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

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

PluginMetadataCandidate candidateOf(
  String title,
  String author,
  double confidence, {
  String id = 'c1',
}) => PluginMetadataCandidate(
  confidence: confidence,
  details: PluginBookDetails(
    item: PluginBookItem(
      id: id,
      title: title,
      authors: [author],
      availability: const FreeAvailability(),
    ),
    description: 'About $title',
  ),
);

final class FixedPlugins implements EnrichmentPlugins {
  FixedPlugins(this.ids);
  List<String> ids;

  @override
  Future<List<String>> metadataPluginIds() async => ids;
}

/// One enrichment world. [answer] is what each plugin returns; set [gate] to
/// hold every answer back until it completes; [fail] makes every call fail.
final class EnrichmentRig {
  EnrichmentRig._(this.db, this.library, this.store, this.plugins);

  static Future<EnrichmentRig> open({
    List<String> pluginIds = const ['a'],
  }) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    return EnrichmentRig._(
      db,
      DriftLibraryRepository(db),
      LibraryBookMetadataStore(db),
      FixedPlugins(pluginIds),
    );
  }

  final LibraryDatabase db;
  final DriftLibraryRepository library;
  final LibraryBookMetadataStore store;
  final FixedPlugins plugins;

  /// Every call: plugin id and the query it was sent.
  final calls = <(String, PluginMetadataQuery)>[];
  List<PluginMetadataCandidate> answer = [];
  Completer<void>? gate;
  GatewayErrorCode? fail;
  bool offline = false;
  Object? throwing;

  /// Internal errors the service reported (none expected).
  final errors = <Object>[];

  late final BookEnrichmentService service = BookEnrichmentService(
    library: library,
    plugins: plugins,
    store: store,
    onError: (e, _) => errors.add(e),
    lookup: (pluginId, query) async {
      calls.add((pluginId, query));
      final g = gate;
      if (g != null) await g.future;
      if (throwing != null) throw throwing!;
      final code = offline ? GatewayErrorCode.network : fail;
      if (code != null) {
        return GatewayFailure(GatewayError(code: code, pluginId: pluginId));
      }
      return GatewaySuccess(answer);
    },
  );

  /// Imports a book as the importer would (persisted before any lookup) and
  /// hands it to the service without awaiting.
  Future<LibraryBook> importBook(String title, {String? author}) async {
    final book = await library.createBook(
      NewBook(title: title, author: author),
    );
    service.afterImport([book.id]);
    return book;
  }

  Future<LibraryBook> book(String id) async =>
      (await library.getItem(id))! as LibraryBook;

  Future<void> close() => db.close();
}

// A small rig for import-time enrichment tests and steps: a real library
// database with the plugin feature, the real service, and a fake metadata
// lookup that records its calls and can be held back; [CoverWorld] adds a
// hermetic HTTPS server for candidate covers and a storage root.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:image/image.dart' as img;

import 'https_harness.dart';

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
  Uri? coverUrl,
  Duration? length,
  List<String> narrators = const [],
  String? description,
  String? publisher,
  PluginReleaseDate? releaseDate,
  String? language,
  PluginSeries? series,
}) => PluginMetadataCandidate(
  confidence: confidence,
  details: PluginBookDetails(
    item: PluginBookItem(
      id: id,
      title: title,
      authors: [author],
      availability: const FreeAvailability(),
      coverUrl: coverUrl,
      durationSeconds: length?.inSeconds,
      narrators: narrators,
    ),
    description: description,
    publisher: publisher,
    releaseDate: releaseDate,
    language: language,
    series: series,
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

  /// What a plugin returns instead of [answer].
  final answers = <String, List<PluginMetadataCandidate>>{};
  Completer<void>? gate;
  GatewayErrorCode? fail;

  /// The error of a single plugin.
  final failures = <String, GatewayError>{};
  bool offline = false;
  Object? throwing;

  /// Internal errors the service reported (none expected).
  final errors = <Object>[];

  /// The cover fetcher the service gets; set before [service] is first used.
  EnrichmentCoverFetcher? covers;

  late final BookEnrichmentService service = BookEnrichmentService(
    library: library,
    plugins: plugins,
    store: store,
    covers: covers,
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
      if (failures[pluginId] case final error?) return GatewayFailure(error);
      return GatewaySuccess(answers[pluginId] ?? answer);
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

  /// A book in the library with audio of [length] in two files, not looked up
  /// yet.
  Future<LibraryBook> addBook(
    String title, {
    String? author,
    Duration length = const Duration(hours: 10),
  }) => library.createBook(
    NewBook(
      title: title,
      author: author,
      files: [
        for (final part in [1, 2])
          NewBookFile(
            relativePath: '$part.mp3',
            durationMs: length.inMilliseconds ~/ 2,
          ),
      ],
    ),
  );

  /// Looks [bookId] up and waits for the end.
  Future<void> lookUp(String bookId) {
    service.afterImport([bookId]);
    return service.whenIdle();
  }

  Future<BookMetadata> metadata(String id) async =>
      (await library.getMetadata(id))!;

  Future<LibraryBook> book(String id) async =>
      (await library.getItem(id))! as LibraryBook;

  Future<void> close() => db.close();
}

/// A PNG of [width] by [height] pixels.
Uint8List pngOf(int width, int height) => img.encodePng(
  img.Image(width: width, height: height)..clear(img.ColorRgb8(200, 30, 30)),
);

/// The host every test cover is served from (covered by the TEST ONLY
/// certificate of [HttpsHarness]).
const coverHost = 'cdn.example.org';

/// A hermetic world for enrichment covers: a loopback HTTPS server behind a
/// fake resolver, a temporary storage root, and a fetcher whose plugin `a`
/// may reach [allowlist] (any other plugin is not installed).
final class CoverWorld {
  CoverWorld._(this.https, this.root, this.fetcher);

  static Future<CoverWorld> start({
    List<String> allowlist = const [coverHost],
    Duration timeout = enrichmentCoverTimeout,
    int maxBytes = enrichmentCoverMaxBytes,
  }) async {
    final https = await HttpsHarness.start();
    final root = Directory.systemTemp.createTempSync('golpo-enrich-covers-');
    final fetcher = EnrichmentCoverFetcher(
      allowlistOf: (id) async => id == 'a'
          ? DomainAllowlist.parse(allowlist, allowAnyHost: true)
          : null,
      storageRoot: FixedStorageRoot(root.resolveSymbolicLinksSync()),
      clientFor: (allow) => SecureHttpClient(
        allowlist: allow,
        resolver: https.resolver,
        connector: https.connector,
        trustedRootsForTesting: testCaContext(),
      ),
      timeout: timeout,
      maxBytes: maxBytes,
    );
    return CoverWorld._(https, root, fetcher);
  }

  final HttpsHarness https;
  final Directory root;
  final EnrichmentCoverFetcher fetcher;

  /// Serves [bytes] as `https://cdn.example.org/<name>` and returns the URL.
  Uri serve(String name, List<int> bytes) {
    final url = 'https://$coverHost/$name';
    https.on(url, (r) {
      r.response.add(bytes);
      return r.response.close();
    });
    return Uri.parse(url);
  }

  /// `Covers/<bookId>.jpg` under the root.
  File coverFile(String bookId) => File('${root.path}/Covers/$bookId.jpg');

  /// Every name in `Covers/` (temp files included).
  List<String> coverNames() {
    final dir = Directory('${root.path}/Covers');
    if (!dir.existsSync()) return const [];
    return [for (final e in dir.listSync()) e.uri.pathSegments.last]..sort();
  }

  Future<void> close() async {
    await https.close();
    root.deleteSync(recursive: true);
  }
}

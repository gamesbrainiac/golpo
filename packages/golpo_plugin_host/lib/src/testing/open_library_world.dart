// The real Open Library bundle behind the real host, for the enrichment
// steps (task REF-308 of add-reference-plugins). A started `PluginHost` seeds
// the app's bundled copy (`app/assets/plugins/org.golpo.openlibrary.golpo`)
// and enriches imported books of a real library database; the plugin's
// `host.fetch` goes through the real fetch service and secure client to the
// hermetic HTTPS harness, whose openlibrary.org routes replay the plugin's
// recorded fixtures (`plugins/org.golpo.openlibrary/fixtures/`). No request
// ever leaves the machine.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import 'host_world.dart';
import 'https_harness.dart';

const openLibraryId = 'org.golpo.openlibrary';
const openLibraryHost = 'openlibrary.org';

Directory _fixturesDir() => [
  Directory('../plugins/org.golpo.openlibrary/fixtures'),
  Directory('../../plugins/org.golpo.openlibrary/fixtures'),
  Directory('plugins/org.golpo.openlibrary/fixtures'),
].firstWhere((d) => d.existsSync());

/// The canonical form of a request URL: path and the query as a sorted set.
String _key(Uri url) {
  final pairs = [
    for (final e in url.queryParametersAll.entries)
      for (final v in e.value) '${e.key}=$v',
  ]..sort();
  return '${url.path}?${pairs.join('&')}';
}

final class _Recorded {
  _Recorded(this.json);
  final Map<String, Object?> json;

  Map<String, Object?>? get response =>
      json['response'] as Map<String, Object?>?;
}

/// A started host over a fresh device, by default with Open Library seeded and
/// enabled.
final class OpenLibraryWorld {
  OpenLibraryWorld._(
    this.device,
    this.https,
    this.library,
    this.host,
    this.storageRoot,
  );

  /// Starts the world. With [coverImage] the host also gets the library's
  /// storage folder (so it downloads covers) and every cover address of the
  /// recorded answers serves [coverImage] (JPEG or PNG bytes). With
  /// [bundledPlugins] `offer` it starts as the store edition does, without a
  /// plugin.
  static Future<OpenLibraryWorld> start({
    Uint8List? coverImage,
    BundledPluginMode bundledPlugins = BundledPluginMode.seed,
  }) async {
    final device = await HostWorld.create();
    final https = await HttpsHarness.start();
    _serveFixtures(https);
    StorageRoot? storageRoot;
    if (coverImage != null) {
      _serveCovers(https, coverImage);
      final dir = Directory('${device.tmp.path}/storage')
        ..createSync(recursive: true);
      storageRoot = FixedStorageRoot(dir.path);
    }
    final library = DriftLibraryRepository(device.db);
    final host = PluginHost(
      database: device.db,
      root: device.root,
      firstPartyKeys: () async =>
          FirstPartyKeys.ofApp(shippedKeyBytes(), productBuild: false),
      revocationList: () async => shippedRevocationBytes(),
      catalog: FolderBundledCatalog.app(),
      bundledPlugins: bundledPlugins,
      secureStore: device.secureStore,
      signInPresenter: NoSignInPresenter(),
      signInFlavour: SignInFlavour.open,
      appVersion: '1.0.0',
      productBuild: false,
      httpClientFor: (allowlist) => SecureHttpClient(
        allowlist: allowlist,
        resolver: https.resolver,
        connector: https.connector,
        trustedRootsForTesting: testCaContext(),
      ),
      library: library,
      storageRoot: storageRoot,
      onProblem: (message, [error, stack]) => device.problems.add(message),
    );
    final handle = await host.start();
    if (handle is! PluginHostReady) {
      throw StateError('the host did not start: $handle');
    }
    return OpenLibraryWorld._(device, https, library, host, storageRoot);
  }

  final HostWorld device;
  final HttpsHarness https;
  final DriftLibraryRepository library;
  final PluginHost host;

  /// The library's storage folder when the world downloads covers.
  final StorageRoot? storageRoot;

  /// Requests that reached Open Library's API host.
  List<ReceivedRequest> get apiRequests => https.requestsTo(openLibraryHost);

  BookEnrichmentService get enrichment => host.enrichment!;

  /// Imports a book as the importer ends (persisted, then handed to the
  /// service without awaiting) and waits for the queue to settle.
  Future<LibraryBook> importAndEnrich(String title, {String? author}) async {
    final book = await library.createBook(
      NewBook(title: title, author: author),
    );
    enrichment.afterImport([book.id]);
    await enrichment.whenIdle();
    return book;
  }

  Future<LibraryBook> book(String id) async =>
      (await library.getItem(id))! as LibraryBook;

  Future<BookMetadataRecord?> record(String bookId) =>
      LibraryBookMetadataStore(device.db).load(bookId, openLibraryId);

  Future<void> close() async {
    await host.dispose();
    await https.close();
    await device.close();
  }
}

/// Routes every recorded fixture request of the plugin: the first unused
/// answer for a request replies and the last one repeats, matching by path
/// and by the query as a set (the fixtures README). A recorded failure
/// closes the connection.
void _serveFixtures(HttpsHarness https) {
  final byKey = <String, List<_Recorded>>{};
  final paths = <String>{};
  for (final file in _fixturesDir().listSync().whereType<File>()) {
    if (!file.path.endsWith('.json') || file.path.endsWith('README.md')) {
      continue;
    }
    final doc = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    for (final entry
        in (doc['fixtures']! as List<Object?>).cast<Map<String, Object?>>()) {
      final url = Uri.parse(
        (entry['request']! as Map<String, Object?>)['url']! as String,
      );
      if (url.host != openLibraryHost) continue;
      paths.add(url.path);
      byKey
          .putIfAbsent('${url.host}${_key(url)}', () => [])
          .add(_Recorded(entry));
    }
  }
  final used = <String, int>{};
  for (final path in paths) {
    https.on('https://$openLibraryHost$path', (r) async {
      final key = '$openLibraryHost${_key(r.uri)}';
      final answers = byKey[key];
      if (answers == null) {
        r.response.statusCode = 404;
        return r.response.close();
      }
      final n = used[key] ?? 0;
      used[key] = n + 1;
      final answer = answers[n < answers.length ? n : answers.length - 1];
      final response = answer.response;
      if (response == null) {
        (await r.response.detachSocket()).destroy();
        return;
      }
      r.response.statusCode = response['status']! as int;
      final headers = (response['headers'] as Map<String, Object?>?) ?? {};
      for (final h in headers.entries) {
        r.response.headers.set(h.key, h.value! as String);
      }
      final body = response['body'] as Map<String, Object?>?;
      final json = body?['json'];
      if (json != null) r.response.write(jsonEncode(json));
      return r.response.close();
    });
  }
}

/// Serves [image] at every cover address (`cover_i`) of the recorded answers.
void _serveCovers(HttpsHarness https, Uint8List image) {
  final ids = <String>{};
  for (final file in _fixturesDir().listSync().whereType<File>()) {
    if (!file.path.endsWith('.json')) continue;
    ids.addAll(
      RegExp(r'"cover_i"\s*:\s*(\d+)')
          .allMatches(file.readAsStringSync())
          .map((m) => m.group(1)!),
    );
  }
  for (final id in ids) {
    https.on('https://covers.openlibrary.org/b/id/$id-L.jpg', (r) {
      r.response
        ..statusCode = 200
        ..headers.set('content-type', 'image/jpeg')
        ..add(image);
      return r.response.close();
    });
  }
}

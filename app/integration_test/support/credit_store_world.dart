// A store that sells a title for a credit, for the download journeys: the
// conformance fixture plugin as a plugin the app brings along, the store it
// talks to (the plugin host's own `MockStore`, which keeps the session, the
// balance and every charge) and the title's audio files, answered with byte
// ranges by the fake range server's own code.
//
// The faults a journey can cause:
//  - a slow or stuck file: `ServedFile.holdAfter` and `release`;
//  - a connection that breaks: `ServedFile.drop`;
//  - links that no longer work: [CreditStoreWorld.expireLinks], for good, as a
//    signed link does; [CreditStoreWorld.descriptors] counts the new links and
//    [CreditStoreWorld.refused] the requests with an old one;
//  - an ended session: `store.revokeSessions()`; [SignsInAtOnce] signs in
//    again.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';

import '../../../packages/golpo_plugin_host/test/support/mock_store.dart';
import '../../test/support/plugin_package.dart';
import '../../test/support/range_file_server.dart';
import 'plugin_world.dart';

export '../../../packages/golpo_plugin_host/test/support/mock_store.dart'
    show MockStore;

const creditStoreId = 'test.conformance.store';
const creditStoreName = 'Credit Store';

/// The one title that is for sale: `Persuasion` in the mock store's
/// catalogue, 1 credit.
const creditItemId = 'B005';
const creditTitle = 'Persuasion';

/// One second of silence as an MP3 without a header frame, so that copies in
/// a row are one longer file.
const _second =
    '../packages/golpo_core/test/fixtures/audio/untagged-noxing.mp3';

/// How long [_second] really is: 30 frames of 36 ms.
const _secondLength = Duration(milliseconds: 1080);

/// The plugin as a signed package that only this journey's host trusts.
Future<JourneyPlugins> creditStorePlugins() async {
  const fixture = '../packages/golpo_plugin_host/test/fixtures/conformance';
  final signer = await TestSigningKey.fromLabel('credit store journey');
  final manifest = jsonDecode(
    File('$fixture/manifest.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final archive = buildZip(
    await signedPackageEntries(
      signer,
      bundle: File('$fixture/plugin.js').readAsBytesSync(),
      withIcon: false,
      overrides: {...manifest, 'name': creditStoreName},
    ),
  );
  return JourneyPlugins(
    [
      BundledPluginPackage(
        id: creditStoreId,
        version: manifest['version']! as String,
        open: () => Stream.value(archive),
      ),
    ],
    FirstPartyKeys.of([signer.key]),
    await signRevocationList({
      'type': 'golpo-revocation-list',
      'version': 1,
      'sequence': 1,
      'packages': <Object?>[],
      'keys': <Object?>[],
      'plugins': <Object?>[],
    }, signer),
  );
}

/// Stands in for the store's sign-in page: the listener signs in at once.
final class SignsInAtOnce implements SignInPresenter {
  /// How many times the page was shown.
  var shown = 0;

  @override
  Future<SignInWarningChoice> warnUnverified(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async => SignInWarningChoice.continueToSignIn;

  @override
  Future<SignInSheetResult> present(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async {
    shown++;
    return SignInSheetCompleted(
      callbackUrl: '${request.callback.url}?code=$mockStoreSignInCode',
    );
  }
}

/// The store and the files of [creditTitle], mounted on an HTTPS server.
final class CreditStoreWorld {
  CreditStoreWorld._(this.store, this.fileLengths);

  /// Mounts the store on [https]; the account owns nothing and has 3 credits.
  /// [creditTitle] has one file of about each of [lengths].
  static Future<CreditStoreWorld> mount(
    HttpsHarness https, {
    required List<Duration> lengths,
  }) async {
    final copies = [
      for (final l in lengths)
        (l.inMilliseconds / _secondLength.inMilliseconds).ceil(),
    ];
    final world = CreditStoreWorld._(MockStore(https), [
      for (final n in copies) _secondLength * n,
    ]);
    world.store.owned.clear();
    final second = File(_second).readAsBytesSync();
    final offered = <Map<String, Object?>>[];
    Future<void> serve(HttpRequest r) {
      final link = int.tryParse(r.uri.queryParameters['link'] ?? '') ?? 0;
      if (link > world._expired) return world.files.handle(r);
      world.refused++;
      r.response.statusCode = HttpStatus.forbidden;
      return r.response.close();
    }

    for (final (i, n) in copies.indexed) {
      final bytes = Uint8List.fromList([for (var c = 0; c < n; c++) ...second]);
      final name = fileName(i);
      world.files.files[name] = ServedFile(bytes);
      final url = 'https://cdn.example.org/$name';
      https.on(url, serve);
      offered.add({
        'url': url,
        'size': bytes.length,
        'mime': 'audio/mpeg',
        'sha256': await _sha256(bytes),
      });
    }
    world.store.detailOverrides[creditItemId] = {
      'chapters': world._chapters,
      'durationSeconds': world._seconds.reduce((a, b) => a + b),
      'sizeBytes': [for (final f in world.files.files.values) f.bytes.length]
          .reduce((a, b) => a + b),
    };
    // The mock store's own answer names files it does not have.
    https.on('https://$mockStoreApiHost/v1/books/$creditItemId/download', (r) {
      final token = r.headers.value('authorization')?.split(' ').last;
      final status = !world.store.tokens.contains(token)
          ? HttpStatus.unauthorized
          : !world.store.owned.contains(creditItemId)
          ? HttpStatus.forbidden
          : HttpStatus.ok;
      r.response
        ..statusCode = status
        ..headers.contentType = ContentType.json;
      if (status == HttpStatus.ok) {
        world.descriptors++;
        r.response.write(
          jsonEncode({
            'files': [
              for (final f in offered)
                {...f, 'url': '${f['url']}?link=${world.descriptors}'},
            ],
            'chapters': world._chapters,
            'expiresAt': DateTime.now()
                .toUtc()
                .add(const Duration(hours: 1))
                .toIso8601String(),
          }),
        );
      }
      return r.response.close();
    });
    return world;
  }

  /// The name of file [i] in [files].
  static String fileName(int i) => 'audio/$creditItemId/part${i + 1}.mp3';

  /// The account and what the plugin asked for.
  final MockStore store;

  /// How long each file sounds.
  final List<Duration> fileLengths;

  /// The files and every request for them.
  final files = RangeFiles();

  /// How many times the store handed out links.
  var descriptors = 0;

  /// How many requests came with a link that had expired.
  var refused = 0;

  /// The newest link that no longer works.
  var _expired = 0;

  /// Every link handed out so far stops working.
  void expireLinks() => _expired = descriptors;

  ServedFile file(int i) => files.files[fileName(i)]!;

  List<int> get _seconds => [for (final l in fileLengths) l.inSeconds];

  List<Map<String, Object?>> get _chapters => [
    for (final (i, s) in _seconds.indexed)
      {'title': 'Volume ${i + 1}', 'seconds': s},
  ];

  static Future<String> _sha256(Uint8List bytes) async {
    final folder = Directory.systemTemp.createTempSync('golpo-hash-');
    try {
      final file = File('${folder.path}/file')..writeAsBytesSync(bytes);
      final hash = await fullContentHash(
        const IoImportFileSystem(),
        file.path,
        bytes.length,
      );
      return hash.split(':').last;
    } finally {
      folder.deleteSync(recursive: true);
    }
  }
}

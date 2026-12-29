// Enrichment covers (task 8.8 of add-plugin-runtime, design W11): a
// confident candidate's cover is downloaded through the producing plugin's
// allowlist with the secure HTTP client, bounded, checked, re-encoded and
// stored as `Covers/<book id>.jpg` only while the book has no cover. Every
// refusal leaves the book and `Covers/` as they were.
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

import '../support/enrichment_rig.dart';

void main() {
  late EnrichmentRig rig;
  CoverWorld? started;
  CoverWorld world() => started!;
  late String bookId;

  Future<void> start({
    List<String> allowlist = const [coverHost],
    Duration timeout = enrichmentCoverTimeout,
  }) async {
    started = await CoverWorld.start(allowlist: allowlist, timeout: timeout);
  }

  setUp(() async {
    rig = await EnrichmentRig.open();
    bookId = (await rig.library.createBook(const NewBook(title: 'dracula'))).id;
  });
  tearDown(() async {
    await rig.service.whenIdle();
    await rig.close();
    await started?.close();
    started = null;
  });

  Future<bool> fill(Uri url, {String pluginId = 'a'}) =>
      world().fetcher.fillCover(rig.library, bookId, pluginId, url);

  /// The book has no cover and nothing (not even a temp file) is in Covers/.
  Future<void> expectUntouched() async {
    expect((await rig.book(bookId)).coverPath, isNull);
    expect(world().coverNames(), isEmpty);
  }

  test('the limits are 5 MB and 15 seconds', () {
    expect(enrichmentCoverMaxBytes, 5 * 1024 * 1024);
    expect(enrichmentCoverTimeout, const Duration(seconds: 15));
  });

  test(
    'a cover is re-encoded, bounded and stored as Covers/<id>.jpg',
    () async {
      await start();
      final url = world().serve('dracula.png', pngOf(2048, 1024));
      expect(await fill(url), isTrue);
      expect((await rig.book(bookId)).coverPath, 'Covers/$bookId.jpg');
      expect(
        (await rig.metadata(bookId)).cover.source,
        const DetailSource.plugin('a'),
      );
      expect(world().coverNames(), ['$bookId.jpg']);
      final stored = world().coverFile(bookId).readAsBytesSync();
      expect(stored.sublist(0, 3), [0xFF, 0xD8, 0xFF]);
      final decoded = img.decodeJpg(stored)!;
      expect((decoded.width, decoded.height), (CoverLimits.maxEdge, 512));
      expect(world().https.requestsTo(coverHost), hasLength(1));
    },
  );

  group('the address is the plugin\'s', () {
    test(
      'a host off the producing plugin\'s allowlist is never asked',
      () async {
        await start();
        world().https.ok('https://example.net/c.png', 'x');
        expect(await fill(Uri.parse('https://example.net/c.png')), isFalse);
        expect(world().https.requests, isEmpty);
        expect(world().https.resolver.lookups, isEmpty);
        await expectUntouched();
      },
    );

    test('another plugin\'s allowlist is not used', () async {
      await start();
      final url = world().serve('c.png', pngOf(10, 10));
      // Plugin "b" is not installed: it has no allowlist at all.
      expect(await fill(url, pluginId: 'b'), isFalse);
      expect(world().https.requests, isEmpty);
      await expectUntouched();
    });

    test('plain http is refused before any lookup', () async {
      await start();
      world().serve('c.png', pngOf(10, 10));
      expect(await fill(Uri.parse('http://$coverHost/c.png')), isFalse);
      expect(world().https.resolver.lookups, isEmpty);
      expect(world().https.requests, isEmpty);
      await expectUntouched();
    });

    test('a redirect off the allowlist is not followed', () async {
      await start();
      world().https
        ..redirect('https://$coverHost/r', 'https://example.net/c.png')
        ..on('https://example.net/c.png', (r) {
          r.response.add(pngOf(10, 10));
          return r.response.close();
        });
      expect(await fill(Uri.parse('https://$coverHost/r')), isFalse);
      expect(world().https.requestsTo('example.net'), isEmpty);
      await expectUntouched();
    });

    test('any-website access follows it, but not to a local name, another '
        'port or a private address', () async {
      await start(allowlist: const ['*']);
      world().https.resolver.answers['www.example.org'] = () => [
        InternetAddress('10.1.2.3'),
      ];
      for (final bad in [
        'https://www.example.org/c.png',
        'https://nas.local/c.png',
        'https://example.net:8443/c.png',
        'https://93.184.215.14/c.png',
        'http://example.net/c.png',
      ]) {
        world().https.redirect('https://$coverHost/bad', bad);
        expect(await fill(Uri.parse('https://$coverHost/bad')), isFalse);
      }
      await expectUntouched();
      world().https
        ..redirect('https://$coverHost/r', 'https://example.net/c.png')
        ..on('https://example.net/c.png', (r) {
          r.response.add(pngOf(10, 10));
          return r.response.close();
        });
      expect(await fill(Uri.parse('https://$coverHost/r')), isTrue);
    });

    test('a redirect to http is not followed', () async {
      await start();
      world().https.redirect('https://$coverHost/r', 'http://$coverHost/c.png');
      expect(await fill(Uri.parse('https://$coverHost/r')), isFalse);
      expect(world().https.requests, hasLength(1));
      await expectUntouched();
    });

    test('a redirect to a private address is not connected to', () async {
      await start(allowlist: const [coverHost, 'www.example.org']);
      final private = InternetAddress('10.1.2.3');
      world().https.resolver.answers['www.example.org'] = () => [private];
      world().https
        ..redirect('https://$coverHost/r', 'https://www.example.org/c.png')
        ..on('https://www.example.org/c.png', (r) {
          r.response.add(pngOf(10, 10));
          return r.response.close();
        });
      expect(await fill(Uri.parse('https://$coverHost/r')), isFalse);
      expect(world().https.connector.connected, isNot(contains(private)));
      expect(world().https.requestsTo('www.example.org'), isEmpty);
      await expectUntouched();
    });

    test('a private address of the first host is not connected to', () async {
      await start();
      world().https.resolver.answers[coverHost] = () => [
        InternetAddress.loopbackIPv4,
      ];
      final url = world().serve('c.png', pngOf(10, 10));
      expect(await fill(url), isFalse);
      expect(world().https.connector.connected, isEmpty);
      await expectUntouched();
    });
  });

  group('the body is bounded', () {
    // A real, decodable PNG over 5 MB (noise does not compress), so only
    // the size limit can refuse it.
    late final big = () {
      final random = Random(7);
      final image = img.Image(width: 1400, height: 1400);
      for (final p in image) {
        p.setRgb(random.nextInt(256), random.nextInt(256), random.nextInt(256));
      }
      final png = img.encodePng(image, level: 0);
      expect(png.length, greaterThan(enrichmentCoverMaxBytes));
      expect(reencodeCover(png), isNotNull);
      return png;
    }();
    Uint8List oversized() => big;

    test('a declared length above 5 MB fails before the body', () async {
      await start();
      final body = oversized();
      world().https.on('https://$coverHost/big.png', (r) {
        r.response
          ..contentLength = body.length
          ..add(body);
        return r.response.close();
      });
      expect(await fill(Uri.parse('https://$coverHost/big.png')), isFalse);
      await expectUntouched();
    });

    test('an undeclared body above 5 MB is cut off', () async {
      await start();
      final body = oversized();
      world().https.on('https://$coverHost/big.png', (r) async {
        // Chunked, no Content-Length.
        for (var i = 0; i < body.length; i += 256 * 1024) {
          r.response.add(
            Uint8List.sublistView(
              body,
              i,
              (i + 256 * 1024).clamp(0, body.length),
            ),
          );
          await r.response.flush();
        }
        await r.response.close();
      });
      expect(await fill(Uri.parse('https://$coverHost/big.png')), isFalse);
      await expectUntouched();
    });

    test('a body slower than the timeout is abandoned', () async {
      await start(timeout: const Duration(milliseconds: 400));
      final png = pngOf(64, 64);
      world().https.on('https://$coverHost/slow.png', (r) async {
        // Each byte is well within the idle timeout; the whole is not.
        for (final b in png) {
          r.response.add([b]);
          await r.response.flush();
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        await r.response.close();
      });
      final watch = Stopwatch()..start();
      expect(await fill(Uri.parse('https://$coverHost/slow.png')), isFalse);
      expect(watch.elapsed, lessThan(budget(const Duration(seconds: 5))));
      await expectUntouched();
      await world().https.relay.allClosed;
    });
  });

  group('the bytes must be an image', () {
    test('a non-image body is not stored', () async {
      await start();
      final url = world().serve('c.png', '<html>not a cover</html>'.codeUnits);
      expect(await fill(url), isFalse);
      await expectUntouched();
    });

    test('a corrupt PNG is not stored', () async {
      await start();
      final png = pngOf(32, 32);
      final url = world().serve('c.png', png.sublist(0, png.length ~/ 2));
      expect(await fill(url), isFalse);
      await expectUntouched();
    });

    test(
      'an image declaring too many pixels is not decoded or stored',
      () async {
        await start();
        // A PNG header declaring 20000 x 20000 pixels.
        final png = pngOf(1, 1);
        final bytes = ByteData.sublistView(png)
          ..setUint32(16, 20000)
          ..setUint32(20, 20000);
        final url = world().serve('c.png', bytes.buffer.asUint8List());
        expect(await fill(url), isFalse);
        await expectUntouched();
      },
    );

    test('a status other than 200 is not stored', () async {
      await start();
      world().https.on('https://$coverHost/c.png', (r) {
        r.response
          ..statusCode = 404
          ..add(pngOf(10, 10));
        return r.response.close();
      });
      expect(await fill(Uri.parse('https://$coverHost/c.png')), isFalse);
      await expectUntouched();
    });
  });

  group('a cover the book has wins', () {
    test('no download when the book already has a cover', () async {
      await start();
      await rig.db.customStatement(
        'UPDATE items SET cover_path = ? WHERE id = ?',
        ['Covers/own.jpg', bookId],
      );
      final url = world().serve('c.png', pngOf(10, 10));
      expect(await fill(url), isFalse);
      expect(world().https.requests, isEmpty);
      expect((await rig.book(bookId)).coverPath, 'Covers/own.jpg');
    });

    test('a cover the user set while the download ran is kept', () async {
      await start();
      final release = Completer<void>();
      final asked = Completer<void>();
      world().https.on('https://$coverHost/c.png', (r) async {
        asked.complete();
        await release.future;
        r.response.add(pngOf(10, 10));
        await r.response.close();
      });
      final result = fill(Uri.parse('https://$coverHost/c.png'));
      await asked.future;
      // The user's edit writes its file at the same path and sets the row.
      final userFile = world().coverFile(bookId)
        ..createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3]);
      await rig.db.customStatement(
        'UPDATE items SET cover_path = ? WHERE id = ?',
        ['Covers/$bookId.jpg', bookId],
      );
      release.complete();
      expect(await result, isFalse);
      expect((await rig.book(bookId)).coverPath, 'Covers/$bookId.jpg');
      expect(userFile.readAsBytesSync(), [1, 2, 3]);
      expect(world().coverNames(), ['$bookId.jpg']);
    });

    test('a cover the user set elsewhere meanwhile is kept', () async {
      await start();
      final release = Completer<void>();
      final asked = Completer<void>();
      world().https.on('https://$coverHost/c.png', (r) async {
        asked.complete();
        await release.future;
        r.response.add(pngOf(10, 10));
        await r.response.close();
      });
      final result = fill(Uri.parse('https://$coverHost/c.png'));
      await asked.future;
      await rig.db.customStatement(
        'UPDATE items SET cover_path = ? WHERE id = ?',
        ['Covers/user.jpg', bookId],
      );
      release.complete();
      expect(await result, isFalse);
      expect((await rig.book(bookId)).coverPath, 'Covers/user.jpg');
      expect(world().coverNames(), isEmpty);
    });
  });

  group('through the enrichment service', () {
    test('a confident match fills the author and the cover', () async {
      await start();
      rig
        ..covers = world().fetcher
        ..answer = [
          candidateOf(
            'Dracula',
            'Bram Stoker',
            0.9,
            coverUrl: world().serve('dracula.png', pngOf(300, 450)),
          ),
        ];
      final book = await rig.importBook('dracula');
      await rig.service.whenIdle();
      final after = await rig.book(book.id);
      expect(after.author, 'Bram Stoker');
      expect(after.coverPath, 'Covers/${book.id}.jpg');
      expect(after.title, 'dracula');
      expect(world().coverFile(book.id).existsSync(), isTrue);
      expect(rig.errors, isEmpty);
    });

    test('a failed cover leaves the author filled', () async {
      await start();
      rig
        ..covers = world().fetcher
        ..answer = [
          candidateOf(
            'Dracula',
            'Bram Stoker',
            0.9,
            coverUrl: Uri.parse('https://example.net/c.png'),
          ),
        ];
      final book = await rig.importBook('dracula');
      await rig.service.whenIdle();
      final after = await rig.book(book.id);
      expect(after.author, 'Bram Stoker');
      expect(after.coverPath, isNull);
      expect(rig.errors, isEmpty);
    });

    test('a candidate below the threshold downloads nothing', () async {
      await start();
      rig
        ..covers = world().fetcher
        ..answer = [
          candidateOf(
            'Dracula',
            'Bram Stoker',
            0.5,
            coverUrl: world().serve('c.png', pngOf(10, 10)),
          ),
        ];
      final book = await rig.importBook('dracula');
      await rig.service.whenIdle();
      expect((await rig.book(book.id)).coverPath, isNull);
      expect(world().https.requests, isEmpty);
    });
  });
}

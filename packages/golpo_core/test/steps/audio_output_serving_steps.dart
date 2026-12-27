/// Step definitions for "Serving local files to Cast" (PLY-710): a real
/// [LocalFileServer] on loopback, where the simulated receiver also runs, so
/// the requests come from the receiver's address. The Wi-Fi loss and format
/// scenarios (PLY-711) are in `audio_output_error_steps.dart`.
library;

import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_core/playback_output_io.dart';
import 'package:test/test.dart';

import '../support/cast_session_world.dart';
import 'playback_world.dart';
import 'registry.dart';

final class _ServingWorld {
  _ServingWorld._(this.dir, this.network, this.server);

  final Directory dir;
  final FakeLocalNetworkMonitor network;
  final LocalFileServer server;
  late CastFileSession session;
  late Uri url;

  /// The status of the last request, or null when the connection was
  /// refused.
  int? status;

  static _ServingWorld of(ScenarioContext ctx) =>
      ctx['serving']! as _ServingWorld;

  static Future<_ServingWorld> cast(ScenarioContext ctx) async {
    final dir = await Directory.systemTemp.createTemp('golpo_bdd_serve_');
    final network = FakeLocalNetworkMonitor();
    final world = _ServingWorld._(
      dir,
      network,
      LocalFileServer(network: network, clock: FakeClock()),
    );
    addTearDown(world._dispose);
    final file = File('${dir.path}/book.mp3');
    await file.writeAsBytes(List<int>.filled(64, 1));
    world
      ..session = await world.server.start(
        receiverAddress: '127.0.0.1',
        files: [CastFileMedia(file.path)],
      )
      ..url = world.session.urlFor(0);
    ctx['serving'] = world;
    return world;
  }

  /// GETs [path] on the session's port and records the status.
  Future<void> request(String path) async {
    final client = HttpClient();
    try {
      final request = await client.get('127.0.0.1', url.port, path);
      final response = await request.close();
      await response.drain<void>();
      status = response.statusCode;
    } on SocketException {
      status = null;
    } on OSError {
      // macOS now and then answers a connection to a port that has just been
      // closed with a bare "Connection reset by peer", not a SocketException.
      status = null;
    } on HttpException {
      status = null;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _dispose() async {
    await server.stop();
    await network.dispose();
    await dir.delete(recursive: true);
  }
}

/// Two files of a book served for real to a simulated receiver on loopback:
/// the Cast session over [ServedMediaAddresses] (PLY-711).
final class _CastBook {
  _CastBook._(this.dir, this.network, this.server, this.world);

  final Directory dir;
  final FakeLocalNetworkMonitor network;
  final LocalFileServer server;
  final CastWorld world;
  late Uri first;

  static _CastBook of(ScenarioContext ctx) => ctx['castBook']! as _CastBook;

  static Future<_CastBook> create(ScenarioContext ctx) async {
    final dir = await Directory.systemTemp.createTemp('golpo_bdd_cast_');
    for (final n in [1, 2]) {
      await File('${dir.path}/$n.mp3').writeAsString('file $n');
    }
    final network = FakeLocalNetworkMonitor();
    final server = LocalFileServer(network: network, clock: FakeClock());
    final served = ServedMediaAddresses(
      server: server,
      network: network,
      receiverAddress: (_) async => '127.0.0.1',
      mediaOf: (source) =>
          CastFileMedia('${dir.path}/${source.location.split('/').last}'),
    );
    final book = _CastBook._(
      dir,
      network,
      server,
      CastWorld(
        PlaybackWorld.of(ctx),
        files: const [Duration(hours: 1), Duration(hours: 1)],
        served: served,
      ),
    );
    addTearDown(() async {
      await served.dispose();
      await server.stop();
      await network.dispose();
      await dir.delete(recursive: true);
    });
    return ctx['castBook'] = book;
  }

  /// The status of a GET of [url] by the receiver, null when refused.
  Future<int?> fetch(Uri url) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(url);
      final response = await request.close();
      await response.drain<void>();
      return response.statusCode;
    } on SocketException {
      return null;
    } on OSError {
      return null;
    } on HttpException {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Gives the real I/O time until [done] holds.
  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await world.settle();
    }
    expect(done(), isTrue, reason: 'waited for I/O');
  }
}

/// Registers the PLY-710 scenarios of `serving-local-files-to-cast.feature`.
void registerAudioOutputServingSteps(StepRegistry registry) {
  registry
    ..given('a local book is cast', (ctx, args) async {
      final world = await _ServingWorld.cast(ctx);
      await world.request(world.url.path);
      expect(world.status, HttpStatus.ok);
    })
    ..when('a request uses a path without the session token', (
      ctx,
      args,
    ) async {
      final world = _ServingWorld.of(ctx);
      // The right port and file index, but no token.
      await world.request('/${world.url.pathSegments.last}');
    })
    ..then('the server returns a not-found response', (ctx, args) {
      expect(_ServingWorld.of(ctx).status, HttpStatus.notFound);
    })
    ..given('a book was cast and the session ended', (ctx, args) async {
      final world = await _ServingWorld.cast(ctx);
      await world.session.stop();
    })
    ..when('the old URL is requested', (ctx, args) async {
      final world = _ServingWorld.of(ctx);
      await world.request(world.url.path);
    })
    ..given(
      'a book of two files is cast and its first file plays on "Kitchen"',
      (ctx, args) async {
        final book = await _CastBook.create(ctx);
        await book.world.playOnKitchen(const Duration(minutes: 20));
        book.first = book.world.receiver.url!;
        expect(await book.fetch(book.first), HttpStatus.ok);
      },
    )
    ..when('the book moves on to the second file', (ctx, args) async {
      final book = _CastBook.of(ctx);
      await book.world.playback.seek(const Duration(minutes: 65));
      await book.until(() => book.world.receiver.url != book.first);
    })
    ..then(
      'only the second file can be fetched and the address of the first no longer works',
      (ctx, args) async {
        final book = _CastBook.of(ctx);
        final second = book.world.receiver.url!;
        expect(await book.fetch(second), HttpStatus.ok);
        expect(
          await book.fetch(book.first),
          isNull,
          reason: 'the first address is dead',
        );
        // The first file's index under the second file's token finds nothing
        // either: one file is served at a time.
        final other = second.replace(
          pathSegments: [...second.pathSegments.take(2), '1'],
        );
        expect(await book.fetch(other), HttpStatus.notFound);
        expect(book.server.current?.fileCount, 1);
      },
    )
    ..then('the request is refused and no listener remains', (ctx, args) async {
      final world = _ServingWorld.of(ctx);
      expect(world.status, isNull, reason: 'the connection is refused');
      expect(world.session.isServing, isFalse);
      expect(world.server.current, isNull);
      await expectLater(
        Socket.connect(InternetAddress.loopbackIPv4, world.url.port),
        throwsA(isA<SocketException>()),
      );
    });
}

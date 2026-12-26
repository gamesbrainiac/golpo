/// Step definitions for "Serving local files to Cast" (PLY-710): a real
/// [LocalFileServer] on loopback, where the simulated receiver also runs, so
/// the requests come from the receiver's address. The Wi-Fi loss and format
/// scenarios wait for PLY-711 and keep their stubs in
/// `audio_output_steps.dart`.
library;

import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_core/playback_output_io.dart';
import 'package:test/test.dart';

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

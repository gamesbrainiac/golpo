@Tags(['audio-output'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_core/playback_output_io.dart';
import 'package:test/test.dart';

import '../../steps/playback_world.dart';
import '../../support/cast_session_world.dart';

/// The Cast session over the REAL local file server (on loopback, where the
/// simulated receiver also "is"): what the receiver can fetch, and when.
Duration _m(int m, [int s = 0]) => Duration(minutes: m, seconds: s);
Duration _s(int s) => Duration(seconds: s);

final class _Rig {
  _Rig._(this.dir, this.network, this.server, this.served, this.w);

  final Directory dir;
  final FakeLocalNetworkMonitor network;
  final LocalFileServer server;
  final ServedMediaAddresses served;
  final CastWorld w;

  static Future<_Rig> create({
    List<Duration> files = const [Duration(hours: 1), Duration(hours: 1)],
    String extension = 'mp3',
  }) async {
    final dir = await Directory.systemTemp.createTemp('golpo_cast_serve_');
    for (var i = 1; i <= files.length; i++) {
      await File('${dir.path}/$i.$extension').writeAsString('file $i');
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
    final rig = _Rig._(
      dir,
      network,
      server,
      served,
      CastWorld.standalone(files: files, served: served, extension: extension),
    );
    addTearDown(rig._dispose);
    return rig;
  }

  Future<void> _dispose() async {
    await served.dispose();
    await server.stop();
    await network.dispose();
    await dir.delete(recursive: true);
  }

  Uri get url => w.receiver.url!;

  /// What a GET of [uri] on the loopback receiver gets: the status and body,
  /// or null when the connection is refused.
  Future<({int status, String body})?> fetch(Uri uri) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(uri);
      final response = await request.close();
      final body = await response
          .transform(const SystemEncoding().decoder)
          .join();
      return (status: response.statusCode, body: body);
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

  /// Gives real I/O time until [done] holds.
  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await w.settle();
    }
    expect(done(), isTrue, reason: 'waited for I/O');
  }
}

void main() {
  test('nothing is served before a book is cast', () async {
    final r = await _Rig.create();
    await r.w.playOnPhone(_m(20));
    await r.w.openPicker();
    expect(r.server.current, isNull);
  });

  test(
    'the receiver fetches the playing file under an unguessable address',
    () async {
      final r = await _Rig.create();
      await r.w.playOnKitchen(_m(20));
      final url = r.url;
      expect(url.host, '127.0.0.1');
      expect(url.pathSegments.first, 's');
      expect(url.pathSegments[1], matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(url.pathSegments.last, '0');
      expect((await r.fetch(url))?.body, 'file 1');
      // The path without its token finds nothing.
      final bare = url.replace(pathSegments: ['0']);
      expect((await r.fetch(bare))?.status, 404);
      expect(r.w.client.loadedContentType, 'audio/mpeg');
    },
  );

  test(
    'only the file being played is served, and only until the next',
    () async {
      final r = await _Rig.create();
      await r.w.playOnKitchen(_m(20));
      final first = r.url;
      // A second file of the book is not reachable under the same session.
      final second = first.replace(
        pathSegments: [...first.pathSegments.take(2), '1'],
      );
      expect((await r.fetch(second))?.status, 404);
      expect((await r.fetch(first))?.status, 200);
      // The book moves to its second file: a new session, a new token.
      await r.w.playback.seek(_m(65));
      await r.w.settle();
      await r.until(() => r.w.receiver.url != first);
      final next = r.url;
      expect(next.pathSegments[1], isNot(first.pathSegments[1]));
      expect((await r.fetch(next))?.body, 'file 2');
      expect(await r.fetch(first), isNull, reason: 'the old address is dead');
      expect(
        (await r.fetch(
          next.replace(pathSegments: [...next.pathSegments.take(2), '1']),
        ))?.status,
        404,
      );
      r.w.expectOnKitchen(playing: true);
    },
  );

  test(
    'an address handed out twice for the same file is the same one',
    () async {
      final r = await _Rig.create();
      await r.w.playOnKitchen(_m(20));
      final first = r.url;
      final again = await r.served.addressOf(kitchen, [
        const BackendSource('/books/book/1.mp3'),
      ], 0);
      expect(again, first);
    },
  );

  test('ending the session closes the listener', () async {
    final r = await _Rig.create();
    await r.w.playOnKitchen(_m(20));
    final url = r.url;
    expect((await r.fetch(url))?.status, 200);
    expect(
      await r.w.coordinator.select('local:speaker'),
      OutputSwitchOutcome.moved,
    );
    await r.w.settle();
    expect(r.server.current, isNull);
    expect(await r.fetch(url), isNull);
    await expectLater(
      Socket.connect(InternetAddress.loopbackIPv4, url.port),
      throwsA(isA<SocketException>()),
    );
    await r.w.expectPausedOnPhone(_m(20), within: _s(2));
  });

  test('a session lost for good closes the listener too', () async {
    final r = await _Rig.create();
    await r.w.playOnKitchen(_m(20));
    final url = r.url;
    r.w.client.dropConnection();
    await r.w.advance(CastSessionLimits.reconnectTimeout);
    await r.until(() => r.server.current == null);
    expect(await r.fetch(url), isNull);
  });

  test('a start that fails leaves no listener behind', () async {
    final r = await _Rig.create();
    await r.w.playOnPhone(_m(20));
    await r.w.openPicker();
    r.w.client.refuse.add('load');
    expect(
      await r.w.coordinator.select('remote:kitchen'),
      OutputSwitchOutcome.failed,
    );
    await r.until(() => r.server.current == null);
    expect(r.w.phone.status.isSounding, isTrue);
  });

  test('a format the receiver cannot play never opens a listener', () async {
    final r = await _Rig.create(extension: 'wma');
    await r.w.playOnPhone(_m(20));
    await r.w.openPicker();
    expect(
      await r.w.coordinator.select('remote:kitchen'),
      OutputSwitchOutcome.failed,
    );
    expect(r.server.current, isNull);
    expect(
      r.w.session.state.failure?.kind,
      RemoteStartFailureKind.unsupportedFormat,
    );
    expect(r.w.client.calls, isEmpty);
  });

  group('the phone leaves Wi-Fi', () {
    test('serving stops, the receiver pauses, the book is paused', () async {
      final r = await _Rig.create();
      await r.w.playOnKitchen(_m(20));
      final url = r.url;
      r.network.wifiAddress = null;
      await r.until(() => r.server.current == null);
      await r.w.settle();
      expect(await r.fetch(url), isNull);
      expect(r.w.receiver.isPlaying, isFalse);
      expect(r.w.state.status, PlaybackStatus.paused);
      expect(
        r.w.session.state.statusText,
        'Phone is no longer on the same network',
      );
      // Still the speaker's session, not the phone's: nothing sounds.
      expect(r.w.session.state.phase, RemoteSessionPhase.active);
      expect(r.w.phone.status.playing, isFalse);
      await r.w.advance(_m(1));
      expect(r.w.state.status, PlaybackStatus.paused);
      expect((r.w.state.position - _m(20)).abs(), lessThan(_s(2)));
      expect(r.w.overlapped, isFalse);
    });

    test(
      'back on Wi-Fi: a new address, the same place, playing again',
      () async {
        final r = await _Rig.create();
        await r.w.playOnKitchen(_m(20));
        final old = r.url;
        r.network.wifiAddress = null;
        await r.until(() => r.server.current == null);
        await r.w.advance(_s(20));
        r.network.wifiAddress = '127.0.0.1';
        await r.until(() => r.w.receiver.isPlaying);
        expect(r.url, isNot(old));
        expect(await r.fetch(old), isNull);
        expect((await r.fetch(r.url))?.body, 'file 1');
        expect(r.w.session.state.statusText, isNull);
        r.w.expectOnKitchen(playing: true);
        expect((r.w.state.position - _m(20)).abs(), lessThan(_s(2)));
        await r.w.advance(_s(10));
        expect((r.w.state.position - _m(20, 10)).abs(), lessThan(_s(2)));
      },
    );

    test('a pause pressed meanwhile stays a pause after the return', () async {
      final r = await _Rig.create();
      await r.w.playOnKitchen(_m(20));
      r.network.wifiAddress = null;
      await r.until(() => r.server.current == null);
      // The book shows paused while the phone is away; a play asks for sound
      // on return and the pause after it takes that back.
      await r.w.engine.play();
      await r.w.settle();
      await r.w.engine.pause();
      await r.w.settle();
      r.network.wifiAddress = '127.0.0.1';
      await r.until(() => r.w.session.state.statusText == null);
      await r.w.advance(_m(1));
      expect(r.w.receiver.isPlaying, isFalse);
      expect(r.w.state.status, PlaybackStatus.paused);
      expect(r.w.phone.status.playing, isFalse);
    });

    test('a book paused before stays paused after the return', () async {
      final r = await _Rig.create();
      await r.w.playOnKitchen(_m(20));
      await r.w.engine.pause();
      r.network.wifiAddress = null;
      await r.until(() => r.server.current == null);
      r.network.wifiAddress = '127.0.0.1';
      await r.until(() => r.w.session.state.statusText == null);
      await r.w.advance(_m(1));
      expect(r.w.receiver.isPlaying, isFalse);
      expect(r.w.phone.status.playing, isFalse);
    });

    test('a play pressed meanwhile starts when the phone is back', () async {
      final r = await _Rig.create();
      await r.w.playOnKitchen(_m(20));
      await r.w.engine.pause();
      r.network.wifiAddress = null;
      await r.until(() => r.server.current == null);
      await r.w.engine.play();
      await r.w.settle();
      expect(r.w.receiver.isPlaying, isFalse);
      expect(r.w.phone.status.playing, isFalse);
      r.network.wifiAddress = '127.0.0.1';
      await r.until(() => r.w.receiver.isPlaying);
      r.w.expectOnKitchen(playing: true);
    });

    test('a seek made while away is where it plays on return', () async {
      final r = await _Rig.create();
      await r.w.playOnKitchen(_m(20));
      r.network.wifiAddress = null;
      await r.until(() => r.server.current == null);
      await r.w.playback.seek(_m(70));
      await r.w.settle();
      expect(r.w.receiver.isPlaying, isFalse);
      r.network.wifiAddress = '127.0.0.1';
      await r.until(() => r.w.receiver.isPlaying);
      expect((r.w.state.position - _m(70)).abs(), lessThan(_s(2)));
      expect((await r.fetch(r.url))?.body, 'file 2');
    });

    test(
      'the receiver gone too: the session ends paused on the phone',
      () async {
        final r = await _Rig.create();
        await r.w.playOnKitchen(_m(20));
        r.network.wifiAddress = null;
        r.w.client.dropConnection();
        await r.w.advance(CastSessionLimits.reconnectTimeout);
        await r.until(() => r.w.session.state.phase == RemoteSessionPhase.idle);
        await r.w.expectPausedOnPhone(_m(20), within: _s(2));
        expect(r.server.current, isNull);
      },
    );

    test('Wi-Fi and the session both return: it plays again', () async {
      final r = await _Rig.create();
      await r.w.playOnKitchen(_m(20));
      r.network.wifiAddress = null;
      r.w.client.dropConnection();
      await r.until(() => r.server.current == null);
      await r.w.advance(_s(10));
      r.network.wifiAddress = '127.0.0.1';
      r.w.client.restoreConnection();
      await r.until(
        () =>
            r.w.state.status == PlaybackStatus.playing &&
            r.w.session.state.statusText == null,
      );
      r.w.expectOnKitchen(playing: true);
      // The book was held where it was confirmed, not carried on unheard.
      expect((r.w.state.position - _m(20)).abs(), lessThan(_s(3)));
    });
  });

  test('a new Wi-Fi address counts as leaving and returning', () async {
    final network = FakeLocalNetworkMonitor();
    addTearDown(network.dispose);
    final server = LocalFileServer(network: network, clock: FakeClock());
    final served = ServedMediaAddresses(
      server: server,
      network: network,
      receiverAddress: (_) async => '127.0.0.1',
    );
    addTearDown(served.dispose);
    final events = <bool>[];
    served.networkChanges.listen(events.add);
    network.wifiAddress = '192.168.1.20';
    network.wifiAddress = '192.168.1.20';
    network.wifiAddress = '192.168.1.21';
    network.wifiAddress = null;
    network.wifiAddress = null;
    expect(events, [false, true, false, true, false]);
    expect(served.onNetwork, isFalse);
  });

  test('without a known receiver address nothing is served', () async {
    // Receiver-only: the server answers the receiver's address and no other
    // (covered per request in local_file_server_test.dart); here the
    // session hands the server the address the transport reported.
    final dir = await Directory.systemTemp.createTemp('golpo_cast_addr_');
    addTearDown(() => dir.delete(recursive: true));
    await File('${dir.path}/1.mp3').writeAsString('x');
    final network = FakeLocalNetworkMonitor();
    addTearDown(network.dispose);
    final server = LocalFileServer(network: network, clock: FakeClock());
    addTearDown(server.stop);
    final served = ServedMediaAddresses(
      server: server,
      network: network,
      receiverAddress: (_) async => null,
    );
    addTearDown(served.dispose);
    await expectLater(
      served.addressOf(kitchen, [BackendSource('${dir.path}/1.mp3')], 0),
      throwsA(isA<CastServingUnavailable>()),
    );
    expect(server.current, isNull);
    expect(PlaybackWorld.bookId, isNotEmpty);
  });
}

@Tags(['audio-output'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/cast/linked_cast_media.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_core/playback_output_io.dart';

/// Linked books on a speaker (add-playback task 7.26): the real file server
/// on loopback, documents behind `content:` addresses, and a simulated
/// receiver.
const _kitchen = RemoteDevice(id: 'kitchen', name: 'Kitchen');

/// An address as the media documents provider makes it: a number, no name.
String _address(int n) =>
    'content://com.android.providers.media.documents/document/audio%3A$n';

/// Documents with a name and a type that may be missing.
final class _Documents extends FakeDocumentAccess {
  final Map<String, ({String? name, String? type})> known = {};
  final asked = <List<String>>[];
  bool fails = false;

  /// The tests ask for headers only, so nothing reads the descriptor.
  @override
  Future<OpenedDocument> open(String uri) async =>
      const OpenedDocument(handle: 1, fd: 9999, sizeBytes: 10);

  @override
  Future<List<DocumentStat>> stat(List<String> uris) async {
    asked.add(uris);
    if (fails) throw const DocumentException(DocumentErrorKind.other);
    return [
      for (final uri in uris)
        if (known[uri] case final doc?)
          DocumentStat.ok(
            uri: uri,
            // The platform sends no name as an empty one.
            displayName: doc.name ?? '',
            sizeBytes: 0,
            mimeType: doc.type,
          )
        else
          DocumentStat.failed(uri, DocumentErrorKind.revoked),
    ];
  }
}

final class _Rig {
  _Rig() {
    receiver = SimulatedCastReceiver(clock);
    client = FakeCastClient(receiver: receiver)..addDevice(_kitchen);
    output = OutputAudioBackend(FakeAudioBackend(clock));
    addresses = ServedMediaAddresses(
      server: server,
      network: network,
      receiverAddress: (_) async => '127.0.0.1',
      mediaOf: (source) => castMediaOf(source, documents),
      formatsOf: (sources) => castFormatsOf(sources, documents),
    );
    session = RemotePlaybackSession(
      transport: client,
      output: output,
      addresses: addresses,
      clock: clock,
    );
    addTearDown(() async {
      await session.dispose();
      await addresses.dispose();
      await server.stop();
      await network.dispose();
    });
  }

  final clock = FakeClock();
  final documents = _Documents();
  final network = FakeLocalNetworkMonitor();
  late final server = LocalFileServer(network: network, clock: clock);
  late final SimulatedCastReceiver receiver;
  late final FakeCastClient client;
  late final OutputAudioBackend output;
  late final ServedMediaAddresses addresses;
  late final RemotePlaybackSession session;

  /// Loads a book of these documents on the phone and moves it to the speaker.
  Future<RemoteStartOutcome> cast(
    List<({String? name, String? type})> files,
  ) async {
    for (final (i, file) in files.indexed) {
      documents.known[_address(i)] = file;
    }
    await output.load([
      for (var i = 0; i < files.length; i++) BackendSource(_address(i)),
    ]);
    return session.start(_kitchen.id);
  }

  Future<String?> servedType() async {
    final client = HttpClient();
    try {
      final request = await client.headUrl(receiver.url!);
      return (await request.close()).headers.contentType?.mimeType;
    } finally {
      client.close(force: true);
    }
  }
}

void main() {
  final logs = <String>[];

  setUp(() {
    final print = debugPrint;
    logs.clear();
    debugPrint = (message, {wrapWidth}) => logs.add('$message');
    addTearDown(() => debugPrint = print);
  });

  for (final (what, name, type, served) in [
    ('m4b by its name', 'Secret title.m4b', null, 'audio/mp4'),
    ('m4b by its type', 'Secret title', 'audio/x-m4b', 'audio/mp4'),
    ('mp3 by its name', 'Secret title.mp3', null, 'audio/mpeg'),
    ('mp3 by its type', 'Secret title', 'audio/mpeg', 'audio/mpeg'),
  ]) {
    test('a linked $what is cast from an address without an '
        'extension', () async {
      final rig = _Rig();
      expect(
        await rig.cast([(name: name, type: type)]),
        RemoteStartOutcome.started,
      );
      expect(rig.client.loadedContentType, served);
      expect(await rig.servedType(), served);
      expect(rig.receiver.url.toString(), isNot(contains('Secret')));
      expect(logs, isEmpty);
    });
  }

  for (final (what, name, type) in [
    ('says nothing', null, null),
    ('contradicts itself', 'Secret title.mp3', 'audio/mp4'),
  ]) {
    test('a document that $what is refused in the known words', () async {
      final rig = _Rig();
      expect(
        await rig.cast([
          (name: 'one.mp3', type: 'audio/mpeg'),
          (name: name, type: type),
        ]),
        RemoteStartOutcome.unsupportedFormat,
      );
      expect(
        rig.session.state.failure?.message,
        'Kitchen cannot play this kind of file. '
        'The book stays on this phone.',
      );
      expect(rig.server.current, isNull);
      expect(rig.receiver.url, isNull);
      // The whole book is asked about at once.
      expect(rig.documents.asked, [
        [_address(0), _address(1)],
      ]);
      expect(logs, isEmpty);
    });
  }

  test('a known format the speaker cannot play is named', () async {
    final rig = _Rig();
    await rig.cast([(name: 'Secret title.wma', type: null)]);
    expect(
      rig.session.state.failure?.message,
      'Kitchen cannot play WMA files. The book stays on this phone.',
    );
  });

  test('a document that cannot be looked up has no format', () async {
    final documents = _Documents();
    final source = BackendSource(_address(1));
    expect(await castFormatsOf([source], documents), ['']);
    documents.fails = true;
    expect(await castFormatsOf([source], documents), ['']);
  });

  test('an extension in the address is taken without asking', () async {
    final documents = _Documents();
    expect(
      await castFormatsOf(const [
        BackendSource('content://docs/document/primary%3ABooks%2Fa.m4b'),
        BackendSource('/books/b.mp3'),
      ], documents),
      ['m4b', 'mp3'],
    );
    expect(documents.asked, isEmpty);
  });
}

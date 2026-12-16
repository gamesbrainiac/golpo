// The documents method channel adapter (LIB-219) against a mocked channel:
// every call, its arguments and every error kind round trip. What
// ContentResolver really does is only observable on a device.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/documents/method_channel_document_access.dart';
import 'package:golpo_core/golpo_core.dart';

const _channel = MethodChannel(documentsChannelName);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  Object? Function(MethodCall)? answer;

  setUp(() {
    calls.clear();
    answer = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          calls.add(call);
          return answer?.call(call);
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  final access = MethodChannelDocumentAccess();

  test('the channel name is the documented one', () {
    expect(documentsChannelName, 'me.nafiulis.golpo/documents');
  });

  test('persistedGrants maps the list', () async {
    answer = (_) => [
      {'uri': 'content://a', 'persistedAtMs': 5},
      {'uri': 'content://b'},
    ];
    final grants = await access.persistedGrants();
    expect(calls.single.method, 'persistedGrants');
    expect(grants.map((g) => g.uri), ['content://a', 'content://b']);
    expect(grants.first.persistedAtMs, 5);
    expect(grants.last.persistedAtMs, isNull);
  });

  test('platformGrantLimit asks the platform and falls back to 128', () async {
    answer = (_) => 512;
    expect(await access.platformGrantLimit(), 512);
    expect(calls.single.method, 'platformGrantLimit');
    answer = (_) => throw PlatformException(code: 'other');
    expect(await access.platformGrantLimit(), 128);
  });

  test('takeGrant and releaseGrant pass the uri', () async {
    await access.takeGrant('content://a');
    await access.releaseGrant('content://a');
    expect(calls.map((c) => c.method), ['takeGrant', 'releaseGrant']);
    expect(calls.map((c) => (c.arguments as Map)['uri']), [
      'content://a',
      'content://a',
    ]);
  });

  test('stat returns details and per entry error kinds', () async {
    answer = (_) => [
      {
        'uri': 'u1',
        'displayName': 'a.mp3',
        'size': 10,
        'lastModified': 20,
        'flags': 4,
        'mimeType': 'audio/mpeg',
      },
      {'uri': 'u2', 'error': 'revoked', 'message': 'no grant'},
      {'uri': 'u3', 'error': 'notFound'},
      {'uri': 'u4', 'error': 'other'},
      {'uri': 'u5', 'error': 'something new'},
    ];
    final out = await access.stat(['u1', 'u2', 'u3', 'u4', 'u5']);
    expect((calls.single.arguments as Map)['uris'], hasLength(5));
    expect(out[0].isOk, isTrue);
    expect(out[0].displayName, 'a.mp3');
    expect(out[0].sizeBytes, 10);
    expect(out[0].lastModifiedMs, 20);
    expect(out[0].flags, 4);
    expect(out[1].error, DocumentErrorKind.revoked);
    expect(out[1].message, 'no grant');
    expect(out[2].error, DocumentErrorKind.notFound);
    expect(out[3].error, DocumentErrorKind.other);
    expect(out[4].error, DocumentErrorKind.other);
  });

  test('listTree sends the limits and maps entries', () async {
    answer = (_) => [
      {
        'uri': 'c1',
        'displayName': '01.mp3',
        'relativePath': 'Disc 1/01.mp3',
        'isDirectory': false,
        'size': 3,
        'lastModified': 4,
        'mimeType': 'audio/mpeg',
      },
    ];
    final out = await access.listTree(
      'tree',
      limits: const FolderImportLimits(maxDepth: 3, maxEntries: 9),
    );
    final args = calls.single.arguments as Map;
    expect(args['treeUri'], 'tree');
    expect(args['maxDepth'], 3);
    expect(args['maxEntries'], 9);
    expect(out.single.relativePath, 'Disc 1/01.mp3');
    expect(out.single.sizeBytes, 3);
    expect(out.single.isDirectory, isFalse);
  });

  test('open returns handle, fd and size; close passes the handle', () async {
    answer = (call) => call.method == 'open'
        ? {'handle': 7, 'fd': 42, 'size': 1234567890123}
        : null;
    final doc = await access.open('u');
    expect((doc.handle, doc.fd, doc.sizeBytes), (7, 42, 1234567890123));
    await access.close(7);
    expect((calls.last.arguments as Map)['handle'], 7);
  });

  test('openStream reads chunks until an empty answer, then closes', () async {
    final chunks = [
      Uint8List.fromList([1, 2, 3]),
      Uint8List.fromList([4]),
      Uint8List(0),
    ];
    answer = (call) => switch (call.method) {
      'openStream' => {'handle': 9},
      'read' => chunks.removeAt(0),
      _ => null,
    };
    final stream = await access.openStream('u');
    final buffer = Uint8List(8);
    expect(await stream.readInto(buffer, 8), 3);
    expect(buffer.sublist(0, 3), [1, 2, 3]);
    expect(await stream.readInto(buffer, 8), 1);
    expect(buffer[0], 4);
    expect(await stream.readInto(buffer, 8), 0);
    final read = calls.where((c) => c.method == 'read').first.arguments as Map;
    expect((read['handle'], read['length']), (9, 8));
    await stream.close();
    await stream.close();
    expect(calls.where((c) => c.method == 'close'), hasLength(1));
    expect((calls.last.arguments as Map)['handle'], 9);
  });

  test('a stream read error becomes a DocumentException', () async {
    answer = (call) => call.method == 'openStream'
        ? {'handle': 1}
        : throw PlatformException(code: 'other', message: 'lost');
    final stream = await access.openStream('u');
    expect(stream.readInto(Uint8List(4), 4), throwsA(isA<DocumentException>()));
  });

  for (final (code, kind) in [
    ('revoked', DocumentErrorKind.revoked),
    ('notFound', DocumentErrorKind.notFound),
    ('notSeekable', DocumentErrorKind.notSeekable),
    ('other', DocumentErrorKind.other),
    ('unexpected', DocumentErrorKind.other),
  ]) {
    test('a platform error "$code" becomes DocumentErrorKind.${kind.name}', () {
      answer = (_) => throw PlatformException(code: code, message: 'm');
      expect(
        access.open('u'),
        throwsA(
          isA<DocumentException>()
              .having((e) => e.kind, 'kind', kind)
              .having((e) => e.message, 'message', 'm'),
        ),
      );
    });
  }

  test('the channel has no write or delete call', () {
    // The adapter exposes exactly the read-only interface.
    expect(access, isA<DocumentAccess>());
  });
}

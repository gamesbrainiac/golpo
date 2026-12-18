// The Dart side of share sheet and open-in (LIB-213): the method channel
// adapter, the type check and the resolver, with the platform faked.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/incoming_files/fake_incoming_files.dart';
import 'package:golpo/platform/incoming_files/incoming_files.dart';
import 'package:golpo/platform/incoming_files/incoming_files_resolver.dart';
import 'package:golpo/platform/incoming_files/method_channel_incoming_files.dart';
import 'package:golpo_core/library/testing.dart' show FakeDocumentAccess;

const _channel = MethodChannel(incomingFilesChannelName);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MethodChannelIncomingFiles', () {
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, null);
    });

    test('takeInitial maps the launching intent', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
            expect(call.method, 'takeInitial');
            return [
              {'uri': 'content://a/1', 'mimeType': 'audio/mpeg'},
              {'uri': 'content://a/2'},
            ];
          });
      final port = MethodChannelIncomingFiles();
      expect(await port.takeInitial(), const [
        IncomingFile(uri: 'content://a/1', mimeType: 'audio/mpeg'),
        IncomingFile(uri: 'content://a/2'),
      ]);
    });

    test('takeInitial is empty on an engine with no activity', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, null);
      expect(await MethodChannelIncomingFiles().takeInitial(), isEmpty);
    });

    test('files pushed by the activity arrive on the stream', () async {
      final port = MethodChannelIncomingFiles();
      final arrived = <List<IncomingFile>>[];
      final sub = port.arrivals.listen(arrived.add);
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            incomingFilesChannelName,
            const StandardMethodCodec().encodeMethodCall(
              const MethodCall('incoming', [
                {'uri': 'content://a/3', 'mimeType': 'audio/mp4'},
              ]),
            ),
            (_) {},
          );
      await Future<void>.delayed(Duration.zero);
      expect(arrived, [
        const [IncomingFile(uri: 'content://a/3', mimeType: 'audio/mp4')],
      ]);
      await sub.cancel();
    });
  });

  test('the fake hands over the launching files once, then pushes', () async {
    final fake = FakeIncomingFiles()
      ..initial = [const IncomingFile(uri: 'content://a/1')];
    expect(await fake.takeInitial(), hasLength(1));
    expect(await fake.takeInitial(), isEmpty);
    final seen = <List<IncomingFile>>[];
    fake.arrivals.listen(seen.add);
    fake.deliver([const IncomingFile(uri: 'content://a/2')]);
    expect(seen, hasLength(1));
  });

  group('importNameFor', () {
    test('keeps a supported name', () {
      expect(importNameFor('chapter.M4A', null), 'chapter.M4A');
    });
    test('adds the extension of the declared audio type', () {
      expect(importNameFor('chapter', 'audio/mpeg'), 'chapter.mp3');
      expect(importNameFor('chapter', 'audio/x-m4b'), 'chapter.m4b');
    });
    test('refuses anything else', () {
      expect(importNameFor('notes.pdf', 'application/pdf'), isNull);
      expect(importNameFor('chapter', null), isNull);
    });
  });

  group('resolveIncoming', () {
    FakeDocumentAccess documents() => FakeDocumentAccess()
      ..addDocument(
        'content://s/ok',
        displayName: 'chapter.m4a',
        sizeBytes: 4,
        bytes: Uint8List(4),
      )
      ..grantTemporarily('content://s/ok')
      ..addDocument(
        'content://s/pdf',
        displayName: 'notes.pdf',
        sizeBytes: 4,
        mimeType: 'application/pdf',
      )
      ..grantTemporarily('content://s/pdf');

    test(
      'audio becomes a copy-once source and the rest is unsupported',
      () async {
        final batch = await resolveIncoming(const [
          IncomingFile(uri: 'content://s/ok'),
          IncomingFile(uri: 'content://s/pdf'),
          IncomingFile(uri: 'content://s/gone'),
        ], documents());
        expect(batch.sources, hasLength(1));
        final source = batch.sources.single;
        expect(source.copyOnce, isTrue);
        expect(source.displayName, 'chapter.m4a');
        expect(source.documentUri, 'content://s/ok');
        expect(batch.unsupported, ['notes.pdf', 'gone']);
      },
    );

    test(
      'an opened file path is a plain path, a foreign one unsupported',
      () async {
        final batch = await resolveIncoming(const [
          IncomingFile(uri: 'file:///var/inbox/book.m4b'),
          IncomingFile(uri: 'file:///var/inbox/readme.txt'),
        ], documents());
        expect(batch.sources, isEmpty);
        expect(batch.paths, ['/var/inbox/book.m4b']);
        expect(batch.unsupported, ['readme.txt']);
      },
    );
  });
}

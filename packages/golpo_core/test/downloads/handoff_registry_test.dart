import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/fake_transfer_engine.dart';

final class _Recorder implements HandoffHandler {
  final List<HandoffRequest> requests = [];

  @override
  Future<void> handOff(HandoffRequest request) async => requests.add(request);
}

DownloadEntry _entry(DownloadKind kind) => DownloadEntry(
  id: 'e1',
  kind: kind,
  bookId: 'b1',
  pluginId: 'p',
  itemId: 'i',
  title: 'Dracula',
  state: DownloadEntryState.active,
  queueOrder: 1,
  cellularOnce: false,
  enqueuedAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void main() {
  test('lookup returns the handler registered for the kind', () {
    final audio = _Recorder();
    final text = _Recorder();
    final registry = HandoffRegistry()
      ..register(DownloadKind.audiobook, audio)
      ..register(DownloadKind.text, text);
    expect(registry.lookup(DownloadKind.audiobook), same(audio));
    expect(registry.lookup(DownloadKind.text), same(text));
    expect(registry.handles(DownloadKind.text), isTrue);
  });

  test('an unregistered kind is a typed error', () {
    final registry = HandoffRegistry()
      ..register(DownloadKind.audiobook, _Recorder());
    expect(registry.handles(DownloadKind.text), isFalse);
    expect(
      () => registry.lookup(DownloadKind.text),
      throwsA(
        isA<UnknownHandoffKind>().having(
          (e) => e.kind,
          'kind',
          DownloadKind.text,
        ),
      ),
    );
  });

  test('registering a kind twice is a typed error', () {
    final registry = HandoffRegistry()
      ..register(DownloadKind.audiobook, _Recorder());
    expect(
      () => registry.register(DownloadKind.audiobook, _Recorder()),
      throwsA(isA<HandoffKindAlreadyRegistered>()),
    );
  });

  test(
    'handOff goes to the handler of the entry kind with a stable key',
    () async {
      final audio = _Recorder();
      final text = _Recorder();
      final registry = HandoffRegistry()
        ..register(DownloadKind.audiobook, audio)
        ..register(DownloadKind.text, text);
      final request = HandoffRequest(
        entry: _entry(DownloadKind.text),
        files: const [
          HandoffFile(
            ordinal: 0,
            path: '/s/0',
            mimeType: 'application/epub+zip',
          ),
        ],
      );
      await registry.handOff(request);
      expect(text.requests, [request]);
      expect(audio.requests, isEmpty);
      expect(request.idempotencyKey, 'e1');
    },
  );

  test('handOff on an unregistered kind throws UnknownHandoffKind', () {
    expect(
      HandoffRegistry().handOff(
        HandoffRequest(entry: _entry(DownloadKind.audiobook), files: const []),
      ),
      throwsA(isA<UnknownHandoffKind>()),
    );
  });

  group('FakeTransferEngine', () {
    TransferRequest request(int ordinal, {int offset = 0}) => TransferRequest(
      entryId: 'e1',
      ordinal: ordinal,
      url: Uri.parse('https://cdn.example/a.mp3'),
      partFile: '/p/$ordinal.part',
      expectedBytes: 100,
      allowlist: DomainAllowlist.parse(const ['cdn.example']),
      offset: offset,
    );

    test('records starts and reports what the test emits', () async {
      final engine = FakeTransferEngine();
      final seen = <TransferEvent>[];
      engine.events.listen(seen.add);
      await engine.start(request(0));
      engine
        ..progress('e1/0', 40)
        ..complete('e1/0');
      expect(engine.started.single.partFile, '/p/0.part');
      expect(engine.running, isEmpty);
      expect(seen, [
        isA<TransferProgress>().having((e) => e.bytesDone, 'bytes', 40),
        isA<TransferCompleted>().having((e) => e.bytes, 'bytes', 100),
      ]);
    });

    test('pause and cancel stop a running transfer once', () async {
      final engine = FakeTransferEngine();
      await engine.start(request(0));
      await engine.start(request(1));
      await engine.pause('e1/0');
      await engine.cancel('e1/1');
      await engine.cancel('e1/1');
      expect(engine.paused, ['e1/0']);
      expect(engine.cancelled, ['e1/1']);
      expect(engine.running, isEmpty);
    });

    test('starting a running id twice is a StateError', () async {
      final engine = FakeTransferEngine();
      await engine.start(request(0));
      expect(() => engine.start(request(0)), throwsStateError);
    });

    test('autoComplete finishes each transfer', () async {
      final engine = FakeTransferEngine(autoComplete: true);
      final done = engine.events.firstWhere((e) => e is TransferCompleted);
      await engine.start(request(0));
      expect((await done).id, 'e1/0');
    });
  });
}

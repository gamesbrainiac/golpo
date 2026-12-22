@Timeout(Duration(seconds: 30))
library;

// add-companion-texts task 1.17: the text descriptor mapped for the download
// manager (with and without a size), the entry metadata, and the starter
// (one entry for a double tap, merge into another book's entry refused).

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

TextDownloadDescriptor _text({int? size, String? sha}) =>
    TextDownloadDescriptor(
      file: TextDownloadFile(
        url: Uri.https('www.gutenberg.org', '/ebooks/345.epub'),
        sizeBytes: size,
        sha256: sha,
        headers: const {'user-agent': 'Golpo/1'},
      ),
      format: TextFormat.epub,
    );

final class _Port implements TextDescriptorPort {
  _Port(this.result);
  StartDescriptorResult result;
  int calls = 0;
  Completer<void>? gate;

  @override
  Future<StartDescriptorResult> fetch(
    TextDownloadChoice choice,
    CancelToken cancel,
  ) async {
    calls++;
    await gate?.future;
    return result;
  }
}

final class _Sink implements DownloadEnqueueSink {
  _Sink(this.next);
  EnqueueOutcome next;
  final requests = <DownloadRequest>[];

  @override
  Future<EnqueueOutcome> enqueue(DownloadRequest request) async {
    requests.add(request);
    return next;
  }
}

DownloadEntry _entry({String? target}) => DownloadEntry(
  id: 'e1',
  kind: DownloadKind.text,
  bookId: 'b',
  pluginId: 'org.golpo.gutenberg',
  itemId: '345',
  title: 'Text for Dracula',
  state: DownloadEntryState.queued,
  queueOrder: 0,
  cellularOnce: false,
  enqueuedAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  targetBookId: target,
);

const _choice = TextDownloadChoice(
  pluginId: 'org.golpo.gutenberg',
  itemId: '345',
  format: TextFormat.epub,
  bookId: 'book-1',
  bookTitle: 'Dracula',
  offeredSizeBytes: 1200,
);

void main() {
  group('textDescriptorToDownload', () {
    test('keeps the descriptor size, hash, headers and expiry', () {
      final d = textDescriptorToDownload(_text(size: 500, sha: 'a' * 64));
      final f = d.files.single;
      expect(f.sizeBytes, 500);
      expect(f.sha256, 'a' * 64);
      expect(f.mimeType, 'application/epub+zip');
      expect(f.headers, {'user-agent': 'Golpo/1'});
      expect(d.contentKey, isNull);
    });

    test('uses the offered size when the descriptor has none', () {
      expect(
        textDescriptorToDownload(
          _text(),
          offeredSizeBytes: 1200,
        ).files.single.sizeBytes,
        1200,
      );
    });

    test('has an unknown size when nobody gave one', () {
      expect(
        textDescriptorToDownload(_text()).files.single.sizeBytes,
        DownloadLimits.unknownFileSize,
      );
      expect(
        checkDownloadDescriptor(
          textDescriptorToDownload(_text()),
          kind: DownloadKind.text,
        ),
        isNull,
      );
    });
  });

  test('metadata round-trips and ignores other JSON', () {
    final m = const TextDownloadMetadata(
      format: TextFormat.mobi,
      offeredSizeBytes: 7,
    ).encode();
    final back = TextDownloadMetadata.decode(m)!;
    expect(back.format, TextFormat.mobi);
    expect(back.offeredSizeBytes, 7);
    expect(TextDownloadMetadata.decode(null), isNull);
    expect(TextDownloadMetadata.decode('{"sourceUrl":"x"}'), isNull);
    expect(TextDownloadMetadata.decode('not json'), isNull);
  });

  group('TextDownloadStarter', () {
    StartDescriptorResult ok() => StartDescriptorFetched(
      textDescriptorToDownload(_text(), offeredSizeBytes: 1200),
    );

    test('enqueues a text entry for the book, once for a double tap', () async {
      final port = _Port(ok())..gate = Completer<void>();
      final sink = _Sink(EnqueueAccepted(DownloadRecord(_entry(), const [])));
      final starter = TextDownloadStarter(descriptors: port, manager: sink);
      final first = starter.start(_choice);
      final second = starter.start(_choice);
      port.gate!.complete();
      expect(await first, isA<TextDownloadQueued>());
      expect(await second, isA<TextDownloadQueued>());
      expect(port.calls, 1);
      expect(sink.requests, hasLength(1));
      final r = sink.requests.single;
      expect(r.kind, DownloadKind.text);
      expect(r.targetBookId, 'book-1');
      expect(r.title, 'Text for Dracula');
      expect(
        TextDownloadMetadata.decode(r.metadataJson)!.offeredSizeBytes,
        1200,
      );
    });

    test(
      'a plugin failure is a retry; a refused descriptor is a refusal',
      () async {
        final sink = _Sink(EnqueueAccepted(DownloadRecord(_entry(), const [])));
        final port = _Port(const StartDescriptorFailed('network'));
        final starter = TextDownloadStarter(descriptors: port, manager: sink);
        expect(await starter.start(_choice), isA<TextDownloadWillRetry>());
        port.result = const StartDescriptorFailed(
          'plugin-fault',
          reason: 'invalid-descriptor',
        );
        expect(await starter.start(_choice), isA<TextDownloadRefused>());
        expect(sink.requests, isEmpty);
      },
    );

    test('an entry of another book is not joined', () async {
      final sink = _Sink(EnqueueMerged(_entry(target: 'other')));
      final starter = TextDownloadStarter(
        descriptors: _Port(ok()),
        manager: sink,
      );
      expect(await starter.start(_choice), isA<TextDownloadForOtherBook>());
      sink.next = EnqueueMerged(_entry(target: 'book-1'));
      final again = await starter.start(_choice);
      expect((again as TextDownloadQueued).alreadyQueued, isTrue);
    });
  });
}

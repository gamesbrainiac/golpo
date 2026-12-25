// The plugin's cover address travels with a download and is asked for after
// the hand-off, only through the injected (checked) cover filler (task
// SRD-344 of add-search-and-downloads).
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';

import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/fake_import_service.dart';
import '../support/import_test_file_systems.dart';

const _title = PluginTitle(
  pluginId: 'mock-store',
  pluginName: 'Mock Store',
  sourceId: 'dracula',
);

DownloadEntry _entry(String? metadataJson) => DownloadEntry(
  id: 'e1',
  kind: DownloadKind.audiobook,
  bookId: 'b1',
  pluginId: 'mock-store',
  itemId: 'dracula',
  title: 'Dracula',
  state: DownloadEntryState.active,
  queueOrder: 1,
  cellularOnce: false,
  enqueuedAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  metadataJson: metadataJson,
);

void main() {
  group('the enqueue carries the cover address', () {
    late FakeDownloadSink sink;
    late AcquisitionEnqueuer enqueuer;
    setUp(() {
      sink = FakeDownloadSink();
      enqueuer = AcquisitionEnqueuer(
        descriptors: FakeDownloadDescriptorPort.returning(
          DownloadManagerRig.descriptor(sizes: [1000]),
        ),
        manager: sink,
      );
    });
    tearDown(() => enqueuer.dispose());

    test('as a string in the entry metadata, never fetched here', () async {
      await enqueuer.start(
        _title,
        bookTitle: 'Dracula',
        coverUrl: Uri.parse('https://files.example/c.jpg'),
      );
      final meta = jsonDecode(sink.requests.single.metadataJson!) as Map;
      expect(meta[downloadCoverUrlKey], 'https://files.example/c.jpg');
    });

    test('and is absent without one', () async {
      await enqueuer.start(_title, bookTitle: 'Dracula');
      final meta = jsonDecode(sink.requests.single.metadataJson!) as Map;
      expect(meta.containsKey(downloadCoverUrlKey), isFalse);
    });

    test('forget drops the recorded outcome', () async {
      await enqueuer.start(_title, bookTitle: 'Dracula');
      expect(enqueuer.statusOf(_title), isA<DownloadStarted>());
      enqueuer.forget(_title);
      expect(enqueuer.statusOf(_title), isNull);
    });
  });

  group('the hand-off asks for the cover after the commit', () {
    late FakeImportService service;
    final fills = <(String, String, Uri)>[];

    setUp(() {
      service = FakeImportService(MemoryImportFileSystem());
      fills.clear();
    });

    Future<void> handOff(
      String? metadata, {
      bool throwing = false,
      bool fill = true,
    }) async {
      final handler = AudiobookHandoffHandler(
        addCompletedDownload: service.add,
        fillCover: fill
            ? (book, plugin, url) async {
                fills.add((book, plugin, url));
                if (throwing) throw StateError('no cover');
              }
            : null,
      );
      await handler.handOff(HandoffRequest(entry: _entry(metadata), files: []));
    }

    test('with the entry book id, plugin id and address', () async {
      await handOff(
        jsonEncode({downloadCoverUrlKey: 'https://files.example/c.jpg'}),
      );
      expect(fills, [
        ('b1', 'mock-store', Uri.parse('https://files.example/c.jpg')),
      ]);
    });

    test('not without an address, a filler or with a bad value', () async {
      await handOff(jsonEncode({'sourceUrl': 'x'}));
      await handOff(jsonEncode({downloadCoverUrlKey: 7}));
      await handOff(null);
      await handOff(
        jsonEncode({downloadCoverUrlKey: 'https://a/c.jpg'}),
        fill: false,
      );
      expect(fills, isEmpty);
    });

    test('a filler that throws never fails the hand-off', () async {
      await handOff(
        jsonEncode({downloadCoverUrlKey: 'https://files.example/c.jpg'}),
        throwing: true,
      );
      expect(fills, hasLength(1));
    });
  });
}

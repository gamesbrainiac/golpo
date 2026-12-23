// What the hand-over passes on from the plugin's descriptor: the per-file
// titles (tablet run of 2026-12-23: chapters were named "0", "1", "2", the
// staged file names).
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

DownloadEntry _entry(String? metadataJson) => DownloadEntry(
  id: 'e1',
  kind: DownloadKind.audiobook,
  bookId: 'b1',
  pluginId: 'org.golpo.librivox',
  itemId: '14981',
  title: 'Beacon Second Reader',
  state: DownloadEntryState.active,
  queueOrder: 1,
  cellularOnce: false,
  enqueuedAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  metadataJson: metadataJson,
);

HandoffRequest _request(DownloadEntry entry, int files) => HandoffRequest(
  entry: entry,
  files: [
    for (var i = 0; i < files; i++)
      HandoffFile(ordinal: i, path: '/s/$i.mp3', mimeType: 'audio/mpeg'),
  ],
);

void main() {
  test('the descriptor titles become the book\'s per-file titles', () {
    final json = jsonEncode({
      'fileTitles': ['Preface', 'The Shoemaker', ''],
    });
    final built = AudiobookHandoffHandler.build(_request(_entry(json), 3));
    expect(built.fileTitles, ['Preface', 'The Shoemaker', null]);
    expect(built.title, 'Beacon Second Reader');
    expect(built.requestedTitleWins, isTrue);
  });

  test(
    'no titles in the entry gives a titled-by-number list, never indexes',
    () {
      final built = AudiobookHandoffHandler.build(_request(_entry(null), 2));
      expect(built.fileTitles, [null, null]);
    },
  );

  test('a count that does not match the files is ignored', () {
    final json = jsonEncode({
      'fileTitles': ['Only one'],
    });
    final built = AudiobookHandoffHandler.build(_request(_entry(json), 2));
    expect(built.fileTitles, [null, null]);
  });
}

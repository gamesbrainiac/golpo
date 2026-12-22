@Timeout(Duration(seconds: 30))
library;

// The downloader's key vault over host-owned content keys
// (add-search-and-downloads task 3.9): the book key from
// `golpo.book.<bookId>.key`, per-file IVs from the descriptor, deleted with
// the entry.

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

const _book = 'b7d3a1c2-5e4f-4a6b-9c8d-0e1f2a3b4c5d';
final _key = List<int>.generate(32, (i) => (i * 37 + 11) & 0xFF);
final _iv = List<int>.generate(16, (i) => (i * 53 + 5) & 0xFF);
final _fileIv = List<int>.generate(16, (i) => (i * 7 + 1) & 0xFF);

DownloadEntry _entry() => DownloadEntry(
  id: 'e1',
  kind: DownloadKind.audiobook,
  bookId: _book,
  pluginId: 'p',
  itemId: 'i',
  title: 't',
  state: DownloadEntryState.active,
  queueOrder: 1,
  cellularOnce: false,
  enqueuedAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  encryptionScheme: 'aes-256-ctr',
);

DownloadDescriptor _descriptor(ContentKey key, {List<int>? fileIv}) =>
    DownloadDescriptor(
      files: [
        DownloadFile(
          url: Uri.https('files.test', '/0'),
          sizeBytes: 10,
          mimeType: 'audio/mpeg',
          iv: fileIv,
        ),
      ],
      contentKey: key,
    );

void main() {
  late InMemorySecureKeyValueStore store;
  late ContentKeyStore keys;
  DownloadDescriptor? descriptor;
  late ContentKeyVault vault;

  setUp(() {
    store = InMemorySecureKeyValueStore();
    keys = ContentKeyStore(store: store);
    descriptor = null;
    vault = ContentKeyVault(keys: keys, descriptorFor: (_) async => descriptor);
  });

  test('a book IV: the stored key and IV', () async {
    await keys.save(
      _book,
      ContentKey(scheme: ContentKeyScheme.aes256Ctr, key: _key, iv: _iv),
      pluginId: 'p',
    );
    final m = (await vault.read(_entry(), 0))!;
    expect(m.scheme, ContentKeyScheme.aes256Ctr);
    expect(m.key, _key);
    expect(m.iv, _iv);
    expect(m.toString(), isNot(contains(hexOf(_key))));
  });

  test('a per-file key: the IV comes from the descriptor', () async {
    final key = ContentKey(
      scheme: ContentKeyScheme.aes256Ctr,
      key: _key,
      perFile: true,
    );
    await keys.save(_book, key, pluginId: 'p');
    expect(await vault.read(_entry(), 0), isNull, reason: 'no descriptor');
    descriptor = _descriptor(key, fileIv: _fileIv);
    expect((await vault.read(_entry(), 0))!.iv, _fileIv);
    expect(await vault.read(_entry(), 1), isNull, reason: 'no such file');
  });

  test('no stored key reads as null', () async {
    expect(await vault.read(_entry(), 0), isNull);
  });

  test('a staged file keeps the book key; the entry deletes it', () async {
    await keys.save(
      _book,
      ContentKey(scheme: ContentKeyScheme.aes256Ctr, key: _key, iv: _iv),
      pluginId: 'p',
    );
    await vault.deleteFile(_entry(), 0);
    expect(store.items, contains(contentKeyItemName(_book)));
    await vault.deleteEntry(_entry());
    expect(store.items, isEmpty);
    expect(await vault.read(_entry(), 0), isNull);
  });
}

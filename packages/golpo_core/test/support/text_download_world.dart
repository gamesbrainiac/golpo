/// A world for the `text` download kind (add-companion-texts task 1.18): the
/// real download manager over the fake transfer engine (a transfer finishes
/// when the test writes the part file), the real verifying finisher, the real
/// [TextHandoffHandler] and the real companion text service of a
/// [CompanionLinkWorld]. Shared by `test/downloads/text_kind_test.dart` and
/// the companion text steps.
library;

import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import 'companion_link_world.dart';
import 'download_manager_rig.dart';
import 'epub_hostile_corpus.dart' show minimalEpub;
import 'zip_fixtures.dart' show ZipFixtureEntry;

const textPlugin = 'org.golpo.gutenberg';
const textTitle = 'Dracula (text)';

/// Where a scenario keeps its [TextDownloadWorld] (the shared
/// "connectivity returns" step reaches it from here).
const textDownloadWorldKey = 'companion.text-download-world';

/// Delegates to a handler a test can swap, as a new process gets a new one.
final class SwappableHandoff implements HandoffHandler {
  SwappableHandoff(this.inner);

  HandoffHandler inner;
  int calls = 0;

  @override
  Future<void> handOff(HandoffRequest request) {
    calls++;
    return inner.handOff(request);
  }
}

final class TextDownloadWorld {
  TextDownloadWorld._(
    this.dir,
    this.texts,
    this.paths,
    this.swap,
    this.rig,
    this.waits,
  );

  /// A world over [linkWorld] (whose owner disposes it) or a new one.
  static Future<TextDownloadWorld> create({
    ImportFileSystem? fileSystem,
    CompanionLinkWorld? linkWorld,
  }) async {
    final dir = await Directory.systemTemp.createTemp('golpo-text-kind');
    final texts = linkWorld ?? CompanionLinkWorld.create();
    final paths = DownloadPaths(dir.path);
    final waits = <Duration>[];
    final handler = TextHandoffHandler(
      service: texts.service,
      fileSystem: fileSystem ?? const IoImportFileSystem(),
      delay: (d) async => waits.add(d),
    );
    final swap = SwappableHandoff(handler);
    final rig = DownloadManagerRig(
      finisher: VerifyingFileFinisher(paths: paths),
      downloadsRoot: dir.path,
      fileRemover: const IoDownloadFileRemover(),
      textHandler: swap,
    );
    final w = TextDownloadWorld._(dir, texts, paths, swap, rig, waits);
    addTearDown(() async {
      await rig.close();
      if (linkWorld == null) await texts.dispose();
      await dir.delete(recursive: true);
    });
    return w;
  }

  final Directory dir;
  final CompanionLinkWorld texts;
  final DownloadPaths paths;
  final SwappableHandoff swap;
  final DownloadManagerRig rig;
  final List<Duration> waits;

  /// A book of the library: in the text world's database and, as the
  /// downloads table references it, in the manager's (one database in the
  /// app).
  Future<String> book([String title = 'Dracula']) async {
    return mirrorBook(await texts.addBook(title), title);
  }

  /// Puts the book [id] of the text world in the manager's database too.
  Future<String> mirrorBook(String id, String title) async {
    await rig.db
        .into(rig.db.items)
        .insert(
          ItemsCompanion.insert(
            id: id,
            kind: ItemKind.book,
            title: title,
            addedAt: DateTime.utc(2026, 1, 1),
          ),
        );
    return id;
  }

  /// The audiobook is deleted from the library.
  Future<void> deleteBooks() async {
    await texts.db.delete(texts.db.items).go();
    await rig.db.delete(rig.db.items).go();
  }

  DownloadDescriptor descriptor(
    List<int> bytes, {
    String slug = 'g345',
    String mime = 'application/epub+zip',
    String? sha,
    DateTime? expiresAt,
  }) => DownloadDescriptor(
    files: [
      DownloadFile(
        url: Uri.https(rigFileHost, '/$slug'),
        sizeBytes: bytes.length,
        sha256: sha ?? sha256.convert(bytes).toString(),
        mimeType: mime,
      ),
    ],
    expiresAt: expiresAt,
  );

  /// Enqueues a text entry for [bookId].
  Future<EnqueueOutcome> enqueue(
    String? bookId,
    DownloadDescriptor descriptor, {
    String title = textTitle,
    String itemId = 'g345',
    String pluginId = textPlugin,
  }) async {
    final outcome = await rig.manager.enqueue(
      DownloadRequest(
        pluginId: pluginId,
        itemId: itemId,
        title: title,
        kind: DownloadKind.text,
        targetBookId: bookId,
        descriptor: descriptor,
      ),
    );
    if (outcome is EnqueueAccepted) {
      rig.entryIds[title] = outcome.record.entry.id;
    }
    await rig.settle();
    return outcome;
  }

  /// The transfer of the text finishes with [bytes] on disk.
  Future<void> serve(List<int> bytes, {String title = textTitle}) async {
    final part = File(paths.partFile(rig.idOf(title), 0));
    await part.parent.create(recursive: true);
    await part.writeAsBytes(bytes);
    rig.engine.complete(rig.transferOf(title, 0));
    await rig.settle();
  }

  /// As [serve], without waiting for the manager (a hand-off may be held).
  Future<void> finishFile(List<int> bytes, {String title = textTitle}) async {
    final part = File(paths.partFile(rig.idOf(title), 0));
    await part.parent.create(recursive: true);
    await part.writeAsBytes(bytes);
    rig.engine.complete(rig.transferOf(title, 0));
  }

  Future<DownloadEntry> entry([String title = textTitle]) => rig.entryOf(title);

  Future<int> textRows() async =>
      (await texts.db.select(texts.db.companionTexts).get()).length;

  /// Files left under the downloads directory.
  List<String> get filesLeft => dir
      .listSync(recursive: true)
      .whereType<File>()
      .map((f) => f.path)
      .toList();

  /// A valid EPUB of exactly [size] bytes: the minimal book plus a stored
  /// padding entry.
  static List<int> epubOfSize(int size) {
    int base(int pad) => minimalEpub([
      ZipFixtureEntry('OEBPS/pad.bin', List.filled(pad, 7), method: 0),
    ]).length;
    final pad = size - base(0);
    final bytes = minimalEpub([
      ZipFixtureEntry('OEBPS/pad.bin', List.filled(pad, 7), method: 0),
    ]);
    assert(bytes.length == size, 'padding is stored: ${bytes.length}');
    return bytes;
  }

  /// What the companion card of [bookId] shows for the text download of
  /// [title] (the app's card words these states; this is their meaning).
  Future<String> cardState(String bookId, [String title = textTitle]) async {
    if (await texts.service.linkOf(bookId) != null) return 'linked';
    final id = rig.entryIds[title];
    final record = id == null ? null : await rig.store.find(id);
    if (record == null) return 'unlinked';
    final e = record.entry;
    final waiting = WaitingReason.fromCode(e.stateReason);
    if (e.state == DownloadEntryState.waiting && waiting != null) {
      return waiting.userMessage;
    }
    if (e.state == DownloadEntryState.needsAttention &&
        (e.stateReason ?? '').startsWith('verify-')) {
      return 'The download was damaged. Try again.';
    }
    return e.state.name;
  }

  /// The plugin is removed: its entries are cancelled and cleaned up.
  Future<void> removePlugin(String pluginId) async {
    for (final e in await rig.store.queue()) {
      if (e.pluginId == pluginId) await rig.manager.cancel(e.id);
    }
    await rig.settle();
  }
}

/// Play while downloading on real parts (task 3.15): a real download manager
/// and store (through `ObservedDownloadStore`), the real audiobook hand-off
/// handler over the fake import service, a `DownloadBookSource` over the
/// staging directory in memory, a fake library source, and a real
/// `PlaybackEngine` on the fake backend. One fake clock drives all of them.
///
/// Files complete on demand ([completeFile]): the stub finisher writes the
/// staged file when it verifies, as the real one renames it into staging.
library;

import 'dart:async';
import 'dart:convert';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

import 'download_manager_rig.dart';
import 'fake_import_service.dart';
import 'import_test_file_systems.dart';

/// Ten minutes: the length of every rig file unless a test says otherwise.
const rigFileLength = Duration(minutes: 10);

final class DownloadPlaybackRig {
  /// [stuckHandoff] replaces the real audiobook handler by one that never
  /// answers (the contract fixture keeps complete entries downloads). [withHandover] wires a
  /// [DownloadPlaybackHandover] into the handler; [switchTo] is the source
  /// it switches to (default: [source], which answers from the library for
  /// a committed book). Without [commitHook] the handler is not told of the
  /// commit (the library then never holds the book for [source]).
  DownloadPlaybackRig({
    bool stuckHandoff = false,
    bool withHandover = true,
    bool commitHook = true,
    BookSource Function()? switchTo,
  }) {
    _waitForManager = !stuckHandoff;
    service = FakeImportService(mem);
    final finisher = StubFileFinisher()
      ..onVerify = (entry, file) {
        mem.addFile(paths.stagedFile(entry.id, file.ordinal, 'mp3'), [1, 2, 3]);
        return const FileStepPassed();
      };
    downloads = DownloadManagerRig(
      clock: clock,
      finisher: finisher,
      fileSystem: mem,
      wrapStore: (s) => observed = ObservedDownloadStore(s),
      audiobookHandler: stuckHandoff
          ? _StuckHandoffHandler()
          : AudiobookHandoffHandler(
              addCompletedDownload: service.add,
              delay: (_) async {},
              onLibraryCommitted: commitHook ? _committed : null,
            ),
    );
    source = DownloadBookSource(
      store: observed,
      changes: observed.changes,
      paths: paths,
      fileSystem: mem,
      clock: clock,
      library: library,
    );
    backend = FakeAudioBackend(clock, defaultDuration: rigFileLength);
    engine = PlaybackEngine(
      backend: backend,
      // The store does not know a book that is still downloading (the
      // engine's documented gap): positions are kept as the engine keeps
      // them, nothing here decides where they live.
      store: FakePlaybackStore(clock, const {}, deferPositions: true),
      source: source,
      clock: clock,
    );
    if (withHandover) {
      handover = DownloadPlaybackHandover(
        engine: engine,
        librarySource: switchTo ?? () => source,
        clock: clock,
      );
      handover!.results.listen(results.add);
    }
  }

  /// False while a hand-off never answers: the manager is then never idle.
  late final bool _waitForManager;

  final clock = FakeClock(DateTime.utc(2026, 12, 1));
  final mem = MemoryImportFileSystem();
  final paths = DownloadPaths('/downloads');

  /// The library's book source; a book appears in it at the commit.
  final library = FakeBookSource();
  late final FakeImportService service;
  late final ObservedDownloadStore observed;
  late final DownloadManagerRig downloads;
  late final DownloadBookSource source;
  late final FakeAudioBackend backend;
  late final PlaybackEngine engine;
  DownloadPlaybackHandover? handover;
  final List<PlaybackHandoverResult> results = [];

  /// Called at the commit, after the library holds the book and before the
  /// handover (a test checks what the player points at here).
  FutureOr<void> Function(String bookId)? onCommit;

  /// Called after the handover ran, before the staged files are deleted.
  FutureOr<void> Function(String bookId)? beforeDelete;

  /// Where the library keeps file [index] of [bookId].
  static String libraryFile(String bookId, int index) =>
      '/library/$bookId/${index + 1}.mp3';

  Future<void> _committed(String bookId) async {
    final staged = await source.open(bookId);
    library.add(
      PlayableBook(
        id: bookId,
        title: staged.title,
        author: staged.author,
        chapters: staged.chapters,
        files: [
          for (final f in staged.files)
            PlayableFile(
              index: f.index,
              location: libraryFile(bookId, f.index),
              duration: f.duration,
            ),
        ],
      ),
    );
    await onCommit?.call(bookId);
    await handover?.libraryCommitted(bookId);
    await beforeDelete?.call(bookId);
  }

  /// Enqueues [title] with [files] files of [length] (or [lengths]; stored
  /// in the entry's playback metadata unless [knownLengths] is false) and
  /// returns its book id. [names] and [chapters] go into the metadata too.
  Future<String> enqueue(
    String title, {
    int files = 3,
    String author = 'Author',
    Duration length = rigFileLength,
    List<Duration>? lengths,
    bool knownLengths = true,
    List<String?>? names,
    List<PlayableChapter> chapters = const [],
    String? metadataJson,
  }) async {
    final outcome = await downloads.manager.enqueue(
      DownloadRequest(
        pluginId: rigPluginId,
        itemId: 'item-$title',
        title: title,
        author: author,
        descriptor: DownloadManagerRig.descriptor(slug: title, files: files),
        metadataJson:
            metadataJson ??
            jsonEncode({
              downloadPlaybackKey: downloadPlaybackMetadata(
                fileNames: names ?? const [],
                fileDurations: !knownLengths
                    ? const []
                    : lengths ?? List.filled(files, length),
                chapters: chapters,
              ),
            }),
      ),
    );
    final record = (outcome as EnqueueAccepted).record;
    downloads.entryIds[title] = record.entry.id;
    await settle();
    return record.entry.bookId;
  }

  /// Completes file [ordinal] of [title] (it must be transferring).
  Future<void> completeFile(String title, int ordinal) async {
    downloads.engine.complete(downloads.transferOf(title, ordinal));
    await settle();
  }

  /// Reports [bytes] of file [ordinal] of [title] after [after] passed.
  Future<void> progress(
    String title,
    int ordinal,
    int bytes, {
    Duration after = const Duration(seconds: 1),
  }) async {
    clock.advance(after);
    downloads.engine.progress(downloads.transferOf(title, ordinal), bytes);
    await settle();
  }

  /// The staged path of file [ordinal] of [title].
  String staged(String title, int ordinal) =>
      paths.stagedFile(downloads.idOf(title), ordinal, 'mp3');

  /// Waits for the manager, the change feed and the engine.
  Future<void> settle() async {
    if (_waitForManager) await downloads.settle();
    await pumpEventQueue(times: _waitForManager ? 60 : 300);
  }

  /// Lets [by] of time pass.
  Future<void> advance(Duration by) async {
    clock.advance(by);
    await pumpEventQueue(times: 60);
  }

  PlaybackState get state => engine.state;

  Future<void> close() async {
    await engine.dispose();
    await source.dispose();
    await handover?.dispose();
    await downloads.close();
    await observed.close();
    await library.dispose();
  }
}

/// A hand-off handler that never answers: entries stay in hand-off.
final class _StuckHandoffHandler implements HandoffHandler {
  @override
  Future<void> handOff(HandoffRequest request) => Completer<void>().future;
}

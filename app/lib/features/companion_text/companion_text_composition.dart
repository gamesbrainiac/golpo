/// Companion texts in the app (add-companion-texts task 1.28; design D1, D2,
/// D12): ONE `CompanionTextService` per provider scope over the app's
/// library database and storage root, with the production isolate ingest
/// worker (EPUB, MOBI and TXT converters) and the device's free space, built
/// once the database is open (after the first frame), launched once (the
/// start-up sweep of `Texts/`, in the background; a failure is logged, never
/// thrown) and disposed with its provider.
///
/// Everything that changes a link goes through this one service, and every
/// screen reads the rows it writes: the Companion text card, the Unlinked
/// texts list, the text hand-off of the download manager, the library delete
/// flow ("Also delete its text", through the same database and storage
/// root) and the backup section (`companionLibraryFeature`, same database).
/// Every action that may link waits for the sweep first: the service wants
/// it to run before any link.
///
/// Seams tests replace: [companionTextOptionsProvider] (worker, free space),
/// `textFilePickerProvider` and [companionTextConfirmationsProvider].
library;

import 'dart:async';
import 'dart:isolate';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/companion_text/add_file/add_text_file.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/features/companion_text/link/link_text_route.dart';
import 'package:golpo/features/companion_text/service_card_port.dart';
import 'package:golpo/features/companion_text/unlinked/service_unlinked_texts_port.dart';
import 'package:golpo/features/companion_text/unlinked/unlinked_texts_types.dart';
import 'package:golpo/features/library/delete_book.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/platform/storage/free_space_provider.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';
import 'package:golpo/shell/root_navigator.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart' show PluginHostReady;
import 'package:material_ui/material_ui.dart';

/// Writes a companion text problem to the app log (fixed text; no title,
/// path or file content ever reaches it).
void logCompanionTextProblem(String message, [Object? error]) {
  debugPrint(
    error == null
        ? 'Golpo: companion texts: $message'
        : 'Golpo: companion texts: $message: ${error.runtimeType}',
  );
}

/// Opens the Link a text screen of a book on the router whose root
/// navigator is [navigator]; nothing on screen does nothing.
Future<void> Function(String bookId) openLinkTextOn(
  GlobalKey<NavigatorState> navigator,
) => (bookId) async {
  final context = navigator.currentContext;
  if (context == null) return;
  unawaited(
    GoRouter.of(context)
        .pushNamed<void>(linkTextRouteName, pathParameters: {'id': bookId}),
  );
};

// ----------------------------------------------------------------- options

/// What tests replace; production uses the defaults.
final class CompanionTextOptions {
  const CompanionTextOptions({this.worker, this.freeSpaceBytes});

  /// Runs sniffing, validation and conversion; null: the production
  /// [IsolateTextIngestWorker].
  final TextIngestWorker? worker;

  /// Free bytes on the storage volume; null: the device's
  /// `freeSpaceProbeProvider` measured at the storage root.
  final FreeSpaceProbe? freeSpaceBytes;
}

/// The options of this scope. Tests override it.
final companionTextOptionsProvider = Provider<CompanionTextOptions>(
  (ref) => const CompanionTextOptions(),
);

// ------------------------------------------------------------- composition

/// Everything of companion texts, built once.
final class CompanionTextComposition {
  CompanionTextComposition._({
    required this.service,
    required this.pipeline,
    required this.opener,
    required this.chapterMatcher,
    required this.addFile,
    required this.cardPort,
    required this.unlinkedTexts,
    required this.textHandoff,
    required this.changes,
  });

  /// Builds the service over [database] with its files under [storageRoot];
  /// nothing runs until [launch].
  factory CompanionTextComposition.build({
    required LibraryDatabase database,
    required StorageRoot storageRoot,
    required ImportFileSystem fileSystem,
    required TextFilePicker picker,
    required CompanionTextConfirmations confirmations,
    required FreeSpaceProbe? freeSpaceBytes,
    required AudioChapterSource audioChapters,
    TextIngestWorker? worker,
    PluginNameLookup? pluginName,
    Future<void> Function(String bookId)? openLinkText,
  }) {
    final pipeline = TextIngestPipeline(
      fileSystem: fileSystem,
      storageRoot: storageRoot,
      worker: worker ?? const IsolateTextIngestWorker.production(),
      freeSpaceBytes: freeSpaceBytes,
    );
    final opener = CompanionTextOpener(
      database: database,
      pipeline: pipeline,
      fileSystem: fileSystem,
    );
    final chapterMatcher = ChapterMatcher(
      database: database,
      audio: audioChapters,
      texts: OpenerTextChapterTitles(opener),
      words: OpenerTextChapterWords(opener),
      findShift: _findShiftInIsolate,
    );
    final service = CompanionTextService(
      database: database,
      pipeline: pipeline,
      fileSystem: fileSystem,
      storageRoot: storageRoot,
      onLinked: chapterMatcher.recomputeAfterLink,
    );
    // Every write of a link row, and every book delete (the foreign key
    // unlinks a text without touching `companion_texts` in drift's eyes).
    final changes = database
        .tableUpdates(
          TableUpdateQuery.onAllTables([
            database.companionTexts,
            database.items,
          ]),
        )
        .map<void>((_) {})
        .asBroadcastStream();
    late final CompanionTextComposition composition;
    Future<void> ready() => composition.launch().then<void>((_) {});
    final addFile = AddTextFileUseCase(
      picker: picker,
      gateway: ServiceTextLinkGateway(service),
    );
    composition = CompanionTextComposition._(
      service: service,
      pipeline: pipeline,
      opener: opener,
      chapterMatcher: chapterMatcher,
      addFile: addFile,
      cardPort: ServiceCompanionTextCardPort(
        service: service,
        flow: addFile,
        picker: picker,
        confirmations: confirmations,
        changes: changes,
        ready: ready,
        pluginName: pluginName,
        openLinkText: openLinkText,
      ),
      unlinkedTexts: ServiceUnlinkedTextsPort(
        service: service,
        database: database,
        changes: changes,
        ready: ready,
      ),
      textHandoff: _AfterLaunchHandoff(
        _RestoreMissingFileHandoff(
          TextHandoffHandler(service: service, fileSystem: fileSystem),
          service,
          fileSystem,
        ),
        ready,
      ),
      changes: changes,
    );
    return composition;
  }

  final CompanionTextService service;
  final TextIngestPipeline pipeline;

  /// The reader side: opens a linked text (rebuilding its cache when needed).
  final CompanionTextOpener opener;

  /// Computes and stores the chapter matches of linked texts (the card's
  /// match summary, the correction screen).
  final ChapterMatcher chapterMatcher;

  /// "Add a file" and "Change" of the card.
  final AddTextFileUseCase addFile;
  final ServiceCompanionTextCardPort cardPort;
  final ServiceUnlinkedTextsPort unlinkedTexts;

  /// The download manager's handler for [DownloadKind.text] entries.
  final HandoffHandler textHandoff;

  /// Fires after every change of a link row or a book row.
  final Stream<void> changes;

  Future<TextStaleReport?>? _launch;

  /// Runs the start-up sweep once (later calls share it). Never throws: a
  /// failure is logged and the next start sweeps again.
  Future<TextStaleReport?> launch() => _launch ??= () async {
    try {
      return await service.start();
    } on Object catch (e) {
      logCompanionTextProblem('The start-up sweep failed', e);
      return null;
    }
  }();

  /// Waits for the sweep, then releases the flows' streams. A conversion
  /// still running ends on its own; its staging is swept at the next start.
  Future<void> dispose() async {
    await _launch;
    await addFile.dispose();
    await cardPort.dispose();
  }
}

/// "Download again": a finished download of the SAME plugin text whose link
/// has lost its file gives the file back to that link (the corrections stay).
/// Every other hand-off is the core handler's. (The core handler treats a
/// link that already holds the entry's item as done, which is right after a
/// crash and wrong for a missing file.)
final class _RestoreMissingFileHandoff implements HandoffHandler {
  const _RestoreMissingFileHandoff(this._inner, this._service, this._fs);

  final HandoffHandler _inner;
  final CompanionTextService _service;
  final ImportFileSystem _fs;

  @override
  Future<void> handOff(HandoffRequest request) async {
    final entry = request.entry;
    final bookId = entry.targetBookId;
    if (bookId == null || request.files.length != 1) {
      return _inner.handOff(request);
    }
    final link = await _service.linkOf(bookId);
    if (link == null ||
        link.sourceKind != TextSourceKind.plugin ||
        link.pluginId != entry.pluginId ||
        link.pluginItemId != entry.itemId ||
        !await _service.isFileMissing(link)) {
      return _inner.handOff(request);
    }
    final path = request.files.single.path;
    final source = await TextFileSource.stat(_fs, path);
    if (source == null) {
      throw const HandoffRefused(DownloadManager.handoffFailed);
    }
    final outcome = await _service.reattachFile(
      bookId,
      source,
      acceptDifferent: true,
    );
    switch (outcome) {
      case CompanionReattached() || CompanionNothingToReattach():
        try {
          await _fs.delete(path);
        } on Object {
          // Left for the launch sweep.
        }
      case CompanionReattachNotStored(:final ingest):
        throw switch (ingest) {
          TextIngestRefused() => const HandoffRefused(
            textUnreadableCode,
            fix: textRemoveFix,
          ),
          TextIngestNoSpace() => const HandoffRefused(
            handoffStorageFullCode,
            fix: handoffStorageFullFix,
          ),
          _ => const HandoffRefused(DownloadManager.handoffFailed),
        };
      case CompanionReattachNeedsConfirmation():
        throw const HandoffRefused(DownloadManager.handoffFailed);
    }
  }
}

/// Holds a text hand-off until the start-up sweep is over.
final class _AfterLaunchHandoff implements HandoffHandler {
  const _AfterLaunchHandoff(this._inner, this._ready);

  final HandoffHandler _inner;
  final Future<void> Function() _ready;

  @override
  Future<void> handOff(HandoffRequest request) async {
    await _ready();
    return _inner.handOff(request);
  }
}

// --------------------------------------------------------------- providers

/// The companion text service of this scope, built and launched once its
/// inputs are settled (after the first frame: the library database waits
/// for it). The sweep runs in the background; its failure is logged.
final companionTextCompositionProvider =
    FutureProvider<CompanionTextComposition>((ref) async {
      final database = await ref.watch(libraryDatabaseProvider.future);
      final storageRoot = await ref.watch(storageRootProvider.future);
      final options = ref.watch(companionTextOptionsProvider);
      final composition = CompanionTextComposition.build(
        database: database,
        storageRoot: storageRoot,
        fileSystem: ref.watch(libraryFileSystemProvider),
        picker: ref.watch(textFilePickerProvider),
        confirmations: ref.watch(companionTextConfirmationsProvider),
        worker: options.worker,
        audioChapters: AudioChapterSource(
          LibraryAudioChapterLibrary(
            await ref.watch(libraryRepositoryProvider.future),
          ),
        ),
        freeSpaceBytes:
            options.freeSpaceBytes ??
            // Read at the first ingest, not here: the probe is a platform
            // channel.
            () => ref.read(freeSpaceProbeProvider).freeBytes(storageRoot.path),
        openLinkText: openLinkTextOn(ref.watch(rootNavigatorKeyProvider)),
        pluginName: (pluginId) async {
          final handle = await ref.read(pluginHostProvider.future);
          if (handle is! PluginHostReady) return null;
          return (await handle.host.installed.byId(pluginId))?.manifest.name;
        },
      );
      ref.onDispose(() => unawaited(composition.dispose()));
      unawaited(composition.launch());
      return composition;
    });

/// The reader side of this scope (the Text tab, task 2.13 and later).
final companionTextOpenerProvider = FutureProvider<CompanionTextOpener>(
  (ref) async =>
      (await ref.watch(companionTextCompositionProvider.future)).opener,
);

// ---------------------------------------------------- ports over the future

/// The gap check off the UI thread. Top level, so that nothing but the three
/// values goes to the other isolate.
Future<LengthShift?> _findShiftInIsolate(
  StoredMatches stored,
  List<Duration?> audioLengths,
  List<int> textWords,
) => Isolate.run(
  () => findLengthShift(
    stored: stored,
    audioLengths: audioLengths,
    textWords: textWords,
  ),
);

/// The card port over the (future) composition: each call waits for it. A
/// failed build shows the unlinked card, and every action answers "not
/// available yet".
final class DeferredCompanionTextCardPort implements CompanionTextCardPort {
  DeferredCompanionTextCardPort(this._composition, [this._downloadAgain]) {
    // A failed build is reported by each call, not here.
    unawaited(_composition.then<void>((_) {}, onError: (Object _) {}));
  }

  final Future<CompanionTextComposition> _composition;

  /// Starts a plugin text's download again; null: not available.
  final Future<CardActionResult> Function(CompanionTextLink link)?
  _downloadAgain;

  Future<CardActionResult> _call(
    Future<CardActionResult> Function(CompanionTextCardPort port) action,
  ) async {
    final CompanionTextComposition composition;
    try {
      composition = await _composition;
    } on Object catch (e) {
      logCompanionTextProblem('Companion texts are not available', e);
      return CardActionResult.notAvailable;
    }
    return action(composition.cardPort);
  }

  @override
  Stream<CompanionCardState> watch(String bookId) async* {
    final CompanionTextComposition composition;
    try {
      composition = await _composition;
    } on Object catch (e) {
      logCompanionTextProblem('Companion texts are not available', e);
      yield const CardUnlinked();
      return;
    }
    yield* composition.cardPort.watch(bookId);
  }

  @override
  Future<CardActionResult> findText(String bookId) =>
      _call((p) => p.findText(bookId));

  @override
  Future<CardActionResult> addFile(String bookId) =>
      _call((p) => p.addFile(bookId));

  @override
  Future<CardActionResult> change(String bookId) =>
      _call((p) => p.change(bookId));

  @override
  Future<CardActionResult> fixMissingFile(String bookId) => _call((p) async {
    // "Download again" for a plugin text runs through the download pipeline,
    // which is built from this composition: it is reached from here, not
    // from inside it.
    final again = _downloadAgain;
    final composition = await _composition;
    final link = await composition.service.linkOf(bookId);
    if (again != null &&
        link != null &&
        link.sourceKind == TextSourceKind.plugin &&
        await composition.service.isFileMissing(link)) {
      try {
        return await again(link);
      } on Object {
        return CardActionResult.failed;
      }
    }
    return p.fixMissingFile(bookId);
  });

  @override
  Future<CardActionResult> unlink(String bookId, UnlinkChoice choice) =>
      _call((p) => p.unlink(bookId, choice));

  @override
  Future<void> cancel(String bookId) async => _call((p) async {
    await p.cancel(bookId);
    return CardActionResult.done;
  });

  @override
  Future<void> dismissError(String bookId) async => _call((p) async {
    await p.dismissError(bookId);
    return CardActionResult.done;
  });
}

/// The add-file flow over the (future) composition.
final class DeferredAddTextFile implements AddTextFile {
  DeferredAddTextFile(this._composition) {
    unawaited(_composition.then<void>((_) {}, onError: (Object _) {}));
  }

  final Future<CompanionTextComposition> _composition;

  Future<AddTextFile?> get _flow async {
    try {
      return (await _composition).addFile;
    } on Object catch (e) {
      logCompanionTextProblem('Companion texts are not available', e);
      return null;
    }
  }

  @override
  Stream<CompanionCardState> watch(String bookId) async* {
    final flow = await _flow;
    if (flow == null) {
      yield const CardUnlinked();
    } else {
      yield* flow.watch(bookId);
    }
  }

  @override
  Future<CardActionResult> run(String bookId) async {
    final composition = await _composition;
    await composition.launch();
    return composition.addFile.run(bookId);
  }

  @override
  Future<CardActionResult> replace(
    String bookId, {
    required Future<bool> Function(PickedTextFile file) confirm,
  }) async {
    final composition = await _composition;
    await composition.launch();
    return composition.addFile.replace(bookId, confirm: confirm);
  }

  @override
  Future<void> cancel(String bookId) async => (await _flow)?.cancel(bookId);

  @override
  void dismissError(String bookId) =>
      unawaited(_flow.then((flow) => flow?.dismissError(bookId)));
}

/// The Unlinked texts port over the (future) composition. A failed build
/// shows the empty list and refuses every action.
final class DeferredUnlinkedTextsPort implements UnlinkedTextsPort {
  DeferredUnlinkedTextsPort(this._composition) {
    unawaited(_composition.then<void>((_) {}, onError: (Object _) {}));
  }

  final Future<CompanionTextComposition> _composition;

  Future<UnlinkedTextsPort?> get _port async {
    try {
      return (await _composition).unlinkedTexts;
    } on Object catch (e) {
      logCompanionTextProblem('Companion texts are not available', e);
      return null;
    }
  }

  @override
  Stream<List<UnlinkedText>> watch() async* {
    final port = await _port;
    if (port == null) {
      yield const [];
    } else {
      yield* port.watch();
    }
  }

  @override
  Future<List<LinkableBook>> booksWithoutText() async =>
      await (await _port)?.booksWithoutText() ?? const [];

  @override
  Future<UnlinkedOutcome> link(String textId, String bookId) async =>
      await (await _port)?.link(textId, bookId) ?? UnlinkedOutcome.failed;

  @override
  Future<UnlinkedOutcome> delete(String textId) async =>
      await (await _port)?.delete(textId) ?? UnlinkedOutcome.failed;
}

/// Builds companion texts at launch in the background (the start-up sweep):
/// reads [companionTextCompositionProvider] once and keeps it listened while
/// mounted.
class CompanionTextStarter extends ConsumerStatefulWidget {
  const CompanionTextStarter({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<CompanionTextStarter> createState() =>
      _CompanionTextStarterState();
}

class _CompanionTextStarterState extends ConsumerState<CompanionTextStarter> {
  ProviderSubscription<AsyncValue<CompanionTextComposition>>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = ref.listenManual(companionTextCompositionProvider, (_, next) {
      if (next case AsyncError(:final error)) {
        logCompanionTextProblem('Companion texts could not be set up', error);
      }
    });
  }

  @override
  void dispose() {
    _sub?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

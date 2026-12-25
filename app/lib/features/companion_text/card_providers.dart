import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/add_file/add_text_file.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/companion_text/text_download_card.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/text/read_text_action.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart' show BuildContext;

/// The card's port: the app's `ServiceCompanionTextCardPort` over the
/// companion text composition of this scope (each call waits for it; task
/// 1.28). Tests override it.
final companionTextCardPortProvider = Provider<CompanionTextCardPort>(
  (ref) => DeferredCompanionTextCardPort(
    ref.watch(companionTextCompositionProvider.future),
    (link) => downloadTextAgain(ref, link),
  ),
);

/// The "Add a file" flow: the composition's `AddTextFileUseCase` over the
/// system picker and a `ServiceTextLinkGateway`, the same object the card
/// port calls. Tests override it.
final addTextFileProvider = Provider<AddTextFile>(
  (ref) =>
      DeferredAddTextFile(ref.watch(companionTextCompositionProvider.future)),
);

/// The card's live state for a book: the service's state merged with the
/// book's unfinished text download (one source of truth, task 1.19).
final companionCardStateProvider = StreamProvider.autoDispose
    .family<CompanionCardState, String>(
      (ref, bookId) => mergeCardStreams(
        ref.watch(companionTextCardPortProvider).watch(bookId),
        ref.watch(cardTextDownloadsProvider).watch(bookId),
      ),
    );

/// The title of the audiobook [bookId], for the sentences the card speaks
/// ("Text linked to Dracula"). Null when it cannot be read; never throws.
/// Tests override it.
final companionCardBookTitleProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, bookId) async {
      try {
        final repository = await ref.watch(libraryRepositoryProvider.future);
        return (await repository.getBook(bookId))?.book.title;
      } on Object {
        return null;
      }
    });

/// The match summary of [bookId]'s linked text (task 3.8): computed (or
/// brought up to date) by the composition's chapter matcher, and computed
/// again on every change of the companion texts. Null while computing, when
/// nothing is linked, and on any failure (logged; the card then shows no
/// summary line). Never throws.
final chapterMatchSummaryProvider = StreamProvider.autoDispose
    .family<ChapterMatchSummary?, String>((ref, bookId) async* {
      final CompanionTextComposition composition;
      try {
        composition = await ref.watch(companionTextCompositionProvider.future);
      } on Object catch (e) {
        logCompanionTextProblem('The match summary is not available', e);
        yield null;
        return;
      }

      Future<ChapterMatchSummary?> compute() async {
        try {
          final result = await composition.chapterMatcher.ensure(bookId);
          final snapshot = result.snapshot;
          if (snapshot == null) return null;
          return ChapterMatchSummary.fromSnapshot(
            snapshot,
            droppedCount: result.droppedCount,
          );
        } on Object catch (e) {
          logCompanionTextProblem('The match summary failed', e);
          return null;
        }
      }

      yield await compute();
      await for (final _ in composition.changes) {
        yield await compute();
      }
    });

/// Whether the whole-book estimate switch of [bookId] is on (stored with the
/// link, off by default). Never throws: false when it cannot be read.
final wholeBookEstimateProvider = StreamProvider.autoDispose
    .family<bool, String>((ref, bookId) async* {
      final db = await ref.watch(libraryDatabaseProvider.future);
      yield* WholeBookEstimateStore(db).watch(bookId);
    });

/// Turns the whole-book estimate of [bookId] on or off. Corrections are
/// untouched; the reader follows the stored flag by itself.
final setWholeBookEstimateProvider =
    Provider<Future<void> Function(String bookId, {required bool on})>(
      (ref) => (bookId, {required on}) async {
        final db = await ref.read(libraryDatabaseProvider.future);
        await WholeBookEstimateStore(db).set(bookId, on: on);
      },
    );

/// Where Read goes: opens the player on the Text tab (tasks 2.15 and later).
/// Null until the reader exists; the card then says so.
final companionTextReadProvider =
    Provider<Future<void> Function(BuildContext context, String bookId)?>(
      (ref) =>
          (context, bookId) => readCompanionText(context, ref, bookId),
    );

/// UNWIRED: shows the unlinked state and answers every action with "not
/// available yet" (tests that need a card with no service).
final class UnwiredCompanionTextCardPort implements CompanionTextCardPort {
  /// The stub.
  const UnwiredCompanionTextCardPort();

  @override
  Stream<CompanionCardState> watch(String bookId) =>
      Stream.value(const CardUnlinked());

  @override
  Future<CardActionResult> findText(String bookId) async =>
      CardActionResult.notAvailable;

  @override
  Future<CardActionResult> addFile(String bookId) async =>
      CardActionResult.notAvailable;

  @override
  Future<CardActionResult> change(String bookId) async =>
      CardActionResult.notAvailable;

  @override
  Future<CardActionResult> fixMissingFile(String bookId) async =>
      CardActionResult.notAvailable;

  @override
  Future<CardActionResult> unlink(String bookId, UnlinkChoice choice) async =>
      CardActionResult.notAvailable;

  @override
  Future<void> cancel(String bookId) async {}

  @override
  Future<void> dismissError(String bookId) async {}
}

/// "Download again" for [link]: the same plugin item and format, through the
/// one text starter. A plugin that is gone or no longer offers the item
/// answers [CardActionResult.sourceGone].
Future<CardActionResult> downloadTextAgain(
  Ref ref,
  CompanionTextLink link,
) async {
  final bookId = link.bookId;
  final pluginId = link.pluginId;
  final itemId = link.pluginItemId;
  if (bookId == null || pluginId == null || itemId == null) {
    return CardActionResult.failed;
  }
  final repository = await ref.read(libraryRepositoryProvider.future);
  final details = await repository.getBook(bookId);
  if (details == null) return CardActionResult.failed;
  final downloads = await ref.read(downloadsCompositionProvider.future);
  final started = await downloads.textStarter.start(
    TextDownloadChoice(
      pluginId: pluginId,
      itemId: itemId,
      format: link.format,
      bookId: bookId,
      bookTitle: details.book.title,
    ),
  );
  return switch (started) {
    TextDownloadQueued() => CardActionResult.done,
    TextDownloadWillRetry(:final code) =>
      _sourceGoneCodes.contains(code)
          ? CardActionResult.sourceGone
          : CardActionResult.failed,
    TextDownloadRefused() ||
    TextDownloadForOtherBook() => CardActionResult.failed,
  };
}

/// Answers of `getTextDownload` that mean the text cannot be fetched from
/// its source any more (the plugin was removed, disabled or suspended, does
/// not offer texts now, or no longer lists the item).
const _sourceGoneCodes = {
  'not-installed',
  'disabled',
  'suspended',
  'unsupported',
  'not-entitled',
  'damaged',
};

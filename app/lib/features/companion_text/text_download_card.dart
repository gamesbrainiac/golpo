/// The text download of one book as the Companion text card shows it
/// (add-companion-texts task 1.19).
///
/// ONE source of truth: the card's state is the service's state (none,
/// linked, file missing, converting) merged with the download manager's
/// entry for the book ([mergeCardState]), so the card goes straight from
/// "Downloading" to "linked" with nothing between. The entry is read through
/// the Downloads tab's own [DownloadsController]; the card never touches the
/// manager.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/downloads/downloads_fix_actions.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo_core/golpo_core.dart';

/// The text download of a book, and the actions on it.
abstract interface class CardTextDownloads {
  /// The card state of the book's unfinished text download, or null when it
  /// has none; emits the current one first.
  Stream<CompanionCardState?> watch(String bookId);

  /// Tries the failed entry again.
  Future<void> retry(String entryId);

  /// Removes the entry and its partial data.
  Future<void> cancel(String entryId);

  /// One-time permission to use mobile data.
  Future<void> downloadNowOnCellular(String entryId);
}

/// [CardTextDownloads] over the Downloads tab's controller.
final class ControllerCardTextDownloads implements CardTextDownloads {
  const ControllerCardTextDownloads(this._controller);

  final DownloadsController _controller;

  /// The card state of the unfinished text entry of [bookId] in [items], or
  /// null. The newest entry wins when there are several.
  static CompanionCardState? stateOf(List<DownloadItem> items, String bookId) {
    DownloadItem? found;
    for (final item in items) {
      final e = item.entry;
      if (item.pending == null &&
          e.kind == DownloadKind.text &&
          e.targetBookId == bookId &&
          e.state != DownloadEntryState.finished) {
        found = item;
      }
    }
    return found == null ? null : _stateOf(found);
  }

  static CompanionCardState _stateOf(DownloadItem item) {
    final e = item.entry;
    final fraction = item.sizeUnknown ? null : item.percent / 100;
    switch (e.state) {
      case DownloadEntryState.needsAttention:
        final fixes = attentionFixesFor(item);
        return CardDownloadFailed(
          entryId: e.id,
          sentence: [
            DownloadsText.attention(item),
            ?item.shortfall?.message,
          ].join(' '),
          canRetry: fixes.contains(AttentionFix.retry),
        );
      // Only an audiobook is ever prepared; a text entry cannot be here.
      case DownloadEntryState.preparing:
        return CardDownloading(
          waiting: true,
          entryId: e.id,
          statusText: PreparingStrings.status,
        );
      case DownloadEntryState.queued || DownloadEntryState.waiting:
        return CardDownloading(
          waiting: true,
          entryId: e.id,
          statusText: DownloadsText.waiting(e),
          canUseCellular:
              e.state == DownloadEntryState.waiting &&
              e.stateReason == WaitingReason.wifi.code,
        );
      case DownloadEntryState.paused:
        return CardDownloading(
          fraction: fraction,
          entryId: e.id,
          statusText: DownloadsText.paused,
        );
      case DownloadEntryState.active || DownloadEntryState.finished:
        return CardDownloading(
          fraction: switch (item.phase) {
            DownloadPhase.transferring => fraction,
            _ => null,
          },
          entryId: e.id,
          statusText: switch (item.phase) {
            DownloadPhase.transferring => null,
            DownloadPhase.verifying => DownloadsText.checkingText,
            DownloadPhase.adding => DownloadsText.addingText,
          },
        );
    }
  }

  @override
  Stream<CompanionCardState?> watch(String bookId) =>
      _controller.items.map((items) => stateOf(items, bookId)).distinct(_same);

  /// Equal states do not republish: progress still does (the fraction
  /// differs), a repeat of the same snapshot does not.
  static bool _same(CompanionCardState? a, CompanionCardState? b) =>
      switch ((a, b)) {
        (null, null) => true,
        (
          CardDownloading(:final fraction, :final statusText, :final entryId),
          CardDownloading(
            fraction: final f2,
            statusText: final s2,
            entryId: final e2,
          ),
        ) =>
          fraction == f2 && statusText == s2 && entryId == e2,
        (
          CardDownloadFailed(:final entryId, :final sentence),
          CardDownloadFailed(entryId: final e2, sentence: final s2),
        ) =>
          entryId == e2 && sentence == s2,
        _ => false,
      };

  @override
  Future<void> retry(String entryId) => _controller.retry(entryId);

  @override
  Future<void> cancel(String entryId) => _controller.cancel(entryId);

  @override
  Future<void> downloadNowOnCellular(String entryId) =>
      _controller.downloadNowOnCellular(entryId);
}

/// What the card shows: a running file conversion wins; else the book's text
/// download; else the stored state.
CompanionCardState? mergeCardState(
  CompanionCardState? service,
  CompanionCardState? download,
) {
  if (service is CardConverting) return service;
  return download ?? service;
}

/// The text downloads of this scope. Tests override it.
final cardTextDownloadsProvider = Provider<CardTextDownloads>(
  (ref) => ControllerCardTextDownloads(ref.watch(downloadsControllerProvider)),
);

/// [service] and [download] as one stream. Nothing is emitted until both
/// have spoken once, so the card never shows "no text" for a moment before
/// the download's state arrives.
Stream<CompanionCardState> mergeCardStreams(
  Stream<CompanionCardState> service,
  Stream<CompanionCardState?> download,
) {
  late final StreamController<CompanionCardState> out;
  CompanionCardState? s;
  CompanionCardState? d;
  var hasS = false;
  var hasD = false;
  final subs = <StreamSubscription<Object?>>[];
  void emit() {
    if (!hasS || !hasD || out.isClosed) return;
    final merged = mergeCardState(s, d);
    if (merged != null) out.add(merged);
  }

  out = StreamController<CompanionCardState>(
    onListen: () {
      subs
        ..add(
          service.listen((v) {
            s = v;
            hasS = true;
            emit();
          }, onError: out.addError),
        )
        ..add(
          download.listen(
            (v) {
              d = v;
              hasD = true;
              emit();
            },
            onError: (Object _) {
              // A queue that cannot be read shows the stored state.
              d = null;
              hasD = true;
              emit();
            },
          ),
        );
    },
    onCancel: () async {
      for (final sub in subs) {
        unawaited(sub.cancel());
      }
      await out.close();
    },
  );
  return out.stream;
}

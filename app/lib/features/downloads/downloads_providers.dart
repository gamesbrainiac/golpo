/// The Downloads tab's view of the queue: the controller's snapshots, the
/// rate tracker's time left, and the throttle that keeps a fast stream from
/// rebuilding the tab on every event (design D15: 2 updates per second).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/downloads/download_rate_tracker.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_policy.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';

/// One row as drawn: the snapshot and its time left (null: "Calculating").
final class DownloadListRow {
  const DownloadListRow(this.item, this.remaining);

  final DownloadItem item;
  final Duration? remaining;
}

/// The clock of the throttle. Tests override it with a fake clock.
final downloadsClockProvider = Provider<Clock>(
  (ref) => ref.watch(playbackClockProvider),
);

/// The rows the tab draws. A change of any entry's state, reason, error or
/// title is shown at once; byte progress is shown at most once per
/// [DownloadsPolicy.progressInterval] (the latest value, never a stale one).
final downloadRowsProvider = StreamProvider.autoDispose<List<DownloadListRow>>((
  ref,
) {
  final controller = ref.watch(downloadsControllerProvider);
  final clock = ref.watch(downloadsClockProvider);
  final out = StreamController<List<DownloadListRow>>(sync: true);
  final tracker = DownloadRateTracker();
  List<DownloadItem> latest = const [];
  String? shownSignature;
  DateTime? lastEmit;
  Timer? timer;

  void emit() {
    timer?.cancel();
    timer = null;
    lastEmit = clock.now();
    shownSignature = _signature(latest);
    out.add([for (final i in latest) DownloadListRow(i, tracker.remaining(i))]);
  }

  final sub = controller.items.listen((items) {
    items.forEach(tracker.observe);
    tracker.retainOnly({for (final i in items) i.id});
    latest = items;
    final last = lastEmit;
    if (last == null || _signature(items) != shownSignature) {
      emit();
      return;
    }
    final wait =
        DownloadsPolicy.progressInterval - clock.now().difference(last);
    if (wait <= Duration.zero) {
      emit();
    } else {
      timer ??= clock.schedule(wait, emit);
    }
  }, onError: out.addError);

  ref.onDispose(() {
    timer?.cancel();
    unawaited(sub.cancel());
    unawaited(out.close());
  });
  return out.stream;
});

/// Everything about [items] except byte counts: when it changes the tab
/// redraws at once.
String _signature(List<DownloadItem> items) => [
  for (final i in items)
    '${i.id}|${i.entry.state.name}|${i.entry.stateReason}|${i.errorCode}|'
        '${i.entry.title}|${i.sourceName}|${i.entry.kind.name}|'
        '${i.firstFileComplete}|${i.phase.name}',
].join('\n');

/// What the row's Play does: opens the downloading book in the player and
/// starts it (the mini player shows it; the Downloads tab stays). True when
/// the player has the book. Tests override it.
final downloadsPlayProvider = Provider<Future<bool> Function(String bookId)>((
  ref,
) {
  return (bookId) async {
    final result = await ref.read(bookLauncherProvider).open(bookId);
    return result == BookLaunchResult.opened;
  };
});

/// The footer's figures, straight from the controller's stream.
final downloadStorageProvider =
    StreamProvider.autoDispose<DownloadStorageSummary>(
      (ref) => ref.watch(downloadsControllerProvider).storage,
    );

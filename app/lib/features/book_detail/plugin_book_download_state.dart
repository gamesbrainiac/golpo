/// What the plugin book screen follows of its title's download (task SRD-344
/// of add-search-and-downloads): the live queue entry of this title, from the
/// Downloads controller, so a cancel, pause, finish or removal made anywhere
/// (the Downloads tab, a notification action, another screen) reaches the
/// screen while it stays mounted in its tab's stack.
///
/// The words are the Downloads tab's own ([DownloadsText]); this adds no
/// state of its own.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/book_detail/plugin_book_providers.dart';
import 'package:golpo/features/book_detail/plugin_book_text.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo_core/golpo_core.dart';

/// The download of one title as the queue says it.
sealed class TitleDownload {
  const TitleDownload();
}

/// No audiobook entry for the title (never queued, cancelled or removed).
final class TitleDownloadNone extends TitleDownload {
  const TitleDownloadNone();
}

/// An entry that has not finished: [state] and, while bytes move, [percent].
final class TitleDownloadOpen extends TitleDownload {
  const TitleDownloadOpen(this.item);

  final DownloadItem item;

  DownloadEntryState get state => item.entry.state;

  /// The line under the title: "Added to downloads" while queued, else the
  /// Downloads tab's word for the state ("Downloading 42%", "Paused",
  /// "Waiting for Wi-Fi", "Needs attention").
  String get line => switch (state) {
    DownloadEntryState.queued => PluginBookText.addedToDownloads,
    // Shown by the screen's own preparing lines while the step waits; this
    // is the queue's word if the entry is read on its own.
    DownloadEntryState.preparing => PreparingStrings.status,
    DownloadEntryState.active =>
      item.sizeUnknown
          ? DownloadsText.downloading
          : '${DownloadsText.downloading} ${item.percent}%',
    DownloadEntryState.paused => DownloadsText.paused,
    DownloadEntryState.waiting => DownloadsText.waiting(item.entry),
    DownloadEntryState.needsAttention => DownloadsText.needsAttention,
    DownloadEntryState.finished => DownloadsText.addedToLibrary,
  };

  /// 0..1 while bytes move or wait, else null (no bar).
  double? get fraction =>
      (state == DownloadEntryState.active ||
              state == DownloadEntryState.paused) &&
          !item.sizeUnknown
      ? item.percent / 100
      : null;
}

/// The entry of the title was handed to the library.
final class TitleDownloadFinished extends TitleDownload {
  const TitleDownloadFinished();
}

/// The live download state of one title, from the Downloads controller.
final pluginTitleDownloadProvider = StreamProvider.autoDispose
    .family<TitleDownload, PluginBookRequest>((ref, request) {
      final controller = ref.watch(downloadsControllerProvider);
      return controller.items.map((items) {
        TitleDownload found = const TitleDownloadNone();
        for (final i in items) {
          final e = i.entry;
          if (i.pending != null ||
              e.kind != DownloadKind.audiobook ||
              e.pluginId != request.pluginId ||
              e.itemId != request.itemId) {
            continue;
          }
          if (e.state != DownloadEntryState.finished) {
            return TitleDownloadOpen(i);
          }
          found = const TitleDownloadFinished();
        }
        return found;
      });
    });

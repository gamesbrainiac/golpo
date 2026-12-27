/// The download step's view of the preparing entries of the download queue
/// (add-librivox-debrid task 7.4; design D15), and the fixed host sentences
/// that show them.
///
/// [AcquisitionEnqueuer] keeps a download that its source is still
/// preparing as a queue entry (state `preparing`, no files), so the
/// Downloads tab shows it, it survives leaving the book screen and a
/// restart, and the same entry becomes the downloading entry when the
/// descriptor is accepted. This port is how the step reaches those entries;
/// [ManagerPreparingEntries] is the real one (over the [DownloadManager],
/// whose lane keeps each call apart from every other queue change).
library;

import '../src/downloads/downloads.dart';
import 'acquisition_ports.dart';
import 'preparing_detail.dart';

/// What the download step does with preparing entries.
abstract interface class PreparingEntries {
  /// Fires after any change of the download queue (a listener reads again).
  Stream<void> get changes;

  /// The open entry of [title]: a preparing wait, one that stopped while
  /// preparing, or a real download of the title; null when none is open.
  Future<PreparingEntry?> openEntryOf(PluginTitle title);

  /// Every entry in state `preparing`.
  Future<List<PreparingEntry>> preparing();

  /// Creates the entry of [title] (state `preparing`, `enqueued_at` [at])
  /// or returns the title's open entry when there is one.
  Future<PreparingEntry> begin(
    PluginTitle title, {
    required String bookTitle,
    String? author,
    PreparingDetail? detail,
    Uri? coverUrl,
    required DateTime at,
  });

  /// Keeps [detail] and [figureSince], since when its percent is the same;
  /// false when the entry is gone or no longer preparing.
  Future<bool> update(
    String entryId,
    PreparingDetail? detail, {
    DateTime? figureSince,
  });

  /// Attaches the files of [request] to the entry in one transaction; null
  /// when the entry is gone or no longer preparing.
  Future<EnqueueOutcome?> attach(String entryId, DownloadRequest request);

  /// Moves the preparing entry to needs attention.
  Future<bool> fail(
    String entryId, {
    required String reason,
    required String fix,
  });

  /// "Try again": back to preparing with `enqueued_at` [at].
  Future<bool> restart(String entryId, {required DateTime at});

  /// Removes the entry (Cancel); no confirmation.
  Future<bool> remove(String entryId);
}

/// [PreparingEntries] over the real [DownloadManager].
final class ManagerPreparingEntries implements PreparingEntries {
  const ManagerPreparingEntries(this._manager);

  final DownloadManager _manager;

  @override
  Stream<void> get changes => _manager.changes;

  @override
  Future<PreparingEntry?> openEntryOf(PluginTitle title) =>
      _manager.openEntryOf(title.pluginId, title.sourceId);

  @override
  Future<List<PreparingEntry>> preparing() => _manager.preparingEntries();

  @override
  Future<PreparingEntry> begin(
    PluginTitle title, {
    required String bookTitle,
    String? author,
    PreparingDetail? detail,
    Uri? coverUrl,
    required DateTime at,
  }) => _manager.beginPreparing(
    pluginId: title.pluginId,
    itemId: title.sourceId,
    title: bookTitle,
    author: author,
    detail: detail,
    coverUrl: coverUrl,
    at: at,
  );

  @override
  Future<bool> update(
    String entryId,
    PreparingDetail? detail, {
    DateTime? figureSince,
  }) => _manager.updatePreparing(entryId, detail, figureSince: figureSince);

  @override
  Future<EnqueueOutcome?> attach(String entryId, DownloadRequest request) =>
      _manager.attachPreparing(entryId, request);

  @override
  Future<bool> fail(
    String entryId, {
    required String reason,
    required String fix,
  }) => _manager.failPreparing(entryId, reason: reason, fix: fix);

  @override
  Future<bool> restart(String entryId, {required DateTime at}) =>
      _manager.restartPreparing(entryId, at: at);

  @override
  Future<bool> remove(String entryId) => _manager.removePreparing(entryId);
}

/// The fixed host sentences of a preparing download (design D15, "Screen
/// wording"). The provider label and the plugin name only fill a slot; no
/// other plugin text is ever shown.
abstract final class PreparingStrings {
  /// The status line.
  static const status = 'Preparing download';

  /// While the device is offline.
  static const offline =
      'Offline. Golpo will check again when you are back online.';

  /// The button.
  static const cancel = 'Cancel';

  /// Added after the percent has stood still for a while
  /// ([preparingStandsStill]), beside a "Plugin settings" button. The app
  /// never changes the route by itself.
  static String standstill(String pluginName) =>
      'Nothing has changed for a while. You can keep waiting, cancel, or '
      'change where $pluginName downloads from in its settings.';

  /// The detail line for [detail] (null: nothing kept) of a download that
  /// [pluginName] prepares, or [offline] when the device has no network.
  static String detailLine({
    required String pluginName,
    PreparingDetail? detail,
    bool isOffline = false,
  }) {
    if (isOffline) return offline;
    final provider = detail?.provider;
    final percent = detail?.percent;
    if (detail != null && detail.isStopped) {
      final lead = provider == null
          ? '$pluginName is preparing this download.'
          : 'Sent to $provider.';
      return '$lead Stopped at $percent%: nobody is sharing the rest of the '
          'files right now.';
    }
    if (provider == null) {
      return percent == null
          ? '$pluginName is preparing this download.'
          : '$pluginName is preparing this download: $percent%';
    }
    if (percent != null) return 'Sent to $provider. Preparing: $percent%';
    return switch (detail?.stage) {
      PreparingStage.queued => 'Sent to $provider. Waiting in its queue.',
      PreparingStage.finalising => 'Sent to $provider. Almost ready.',
      _ => 'Sent to $provider. Waiting for it to prepare the files.',
    };
  }

  /// "Waiting less than a minute" or "Waiting {m} min".
  static String waited(Duration waited) {
    final minutes = waited.inMinutes;
    return minutes < 1 ? 'Waiting less than a minute' : 'Waiting $minutes min';
  }
}

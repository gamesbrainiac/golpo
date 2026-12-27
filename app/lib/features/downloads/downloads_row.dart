import 'dart:async';

import 'package:flutter/semantics.dart' show OrdinalSortKey;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/downloads/download_control.dart';
import 'package:golpo/features/downloads/downloads_fix_actions.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_providers.dart';
import 'package:golpo/features/downloads/downloads_row_keys.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo/features/downloads/preparing_view.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

export 'package:golpo/features/downloads/downloads_row_keys.dart';

/// Cover side of a row, in logical pixels.
const double downloadRowCoverSize = 48;

/// One download: cover placeholder, title and source, the state in words,
/// progress with bytes and time left for active rows, and the controls the
/// state allows.
///
/// Titles and source names are plain [Text], clipped and limited to a few
/// lines. The whole info block is one semantics node reading as a sentence
/// ("Dracula, downloading", value "42 percent, 12 minutes left"); the
/// controls are separate nodes labelled with the title.
class DownloadRowTile extends ConsumerWidget {
  const DownloadRowTile({
    required this.row,
    required this.controller,
    this.focusNode,
    this.onRowGone,
    super.key,
  });

  final DownloadListRow row;
  final DownloadsController controller;

  /// Where focus can be put on this row (after the row above it went away).
  final FocusNode? focusNode;

  /// Called with this row's id after an action that takes it out of its
  /// section (cancel, remove, clear, a fix), so the screen can move focus
  /// somewhere sensible.
  final ValueChanged<String>? onRowGone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = row.item;
    final entry = item.entry;
    final theme = Theme.of(context);
    final title = DownloadsText.clip(entry.title);
    // Only a preparing download reads the network (its offline sentence).
    final offline =
        entry.state == DownloadEntryState.preparing &&
        (ref.watch(preparingOfflineProvider).value ?? false);
    // The time waited keeps counting between two changes of the queue.
    final waited = entry.state == DownloadEntryState.preparing
        ? ref
                  .watch(
                    preparingWaitedProvider((
                      clock: ref.watch(downloadsClockProvider),
                      since: entry.enqueuedAt,
                    )),
                  )
                  .value ??
              item.waited
        : item.waited;
    final standsStill =
        entry.state == DownloadEntryState.preparing &&
        watchPreparingStandstill(
          ref,
          clock: ref.watch(downloadsClockProvider),
          detail: item.preparingDetail,
          figureSince: item.preparingFigureSince,
        );
    final sourceName = DownloadsText.clip(item.sourceName ?? entry.pluginId);
    // A text names its format and size (or that the size is unknown).
    final source = item.isText
        ? '$sourceName, ${DownloadsText.textDetail(item.textFormatLabel, item.totalBytes)}'
        : sourceName;
    final info = _Info(
      row: row,
      title: title,
      offline: offline,
      waited: waited,
      standsStill: standsStill,
    );
    return Padding(
      key: downloadRowKey(entry.id),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: BookCover(title: title, size: downloadRowCoverSize),
          ),
          const SizedBox(width: 12),
          Expanded(
            // One group per row, so the reading order inside it (title,
            // state, then the actions) does not depend on where the
            // controls happen to sit next to the text.
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Focus(
                    focusNode: focusNode,
                    includeSemantics: false,
                    child: Semantics(
                      container: true,
                      focusable: focusNode != null,
                      label: info.label,
                      value: info.value,
                      excludeSemantics: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge,
                          ),
                          Text(
                            source,
                            maxLines: item.isText ? 3 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                          ...info.lines(context),
                        ],
                      ),
                    ),
                  ),
                  Semantics(
                    container: true,
                    explicitChildNodes: true,
                    sortKey: const OrdinalSortKey(1),
                    child: _Controls(
                      row: row,
                      title: title,
                      controller: controller,
                      onRowGone: onRowGone,
                      standsStill: standsStill,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The words and the spoken sentence of a row.
class _Info {
  _Info({
    required this.row,
    required this.title,
    required this.waited,
    this.offline = false,
    this.standsStill = false,
  });

  final DownloadListRow row;
  final String title;

  /// The device has no network (a preparing download says so).
  final bool offline;

  /// A preparing download has stood still for a while (task 7.9).
  final bool standsStill;

  /// How long a preparing download has waited, now.
  final Duration waited;

  String get _pluginName =>
      DownloadsText.clip(item.sourceName ?? item.entry.pluginId);

  DownloadItem get item => row.item;
  DownloadEntryState get state => item.entry.state;

  bool get _showsProgress =>
      state == DownloadEntryState.active || state == DownloadEntryState.paused;

  /// A time left only while bytes are still moving: not once a text is
  /// being checked or added, and not when the size is unknown.
  bool get _showsTimeLeft =>
      state == DownloadEntryState.active &&
      !item.sizeUnknown &&
      (!item.isText || item.phase == DownloadPhase.transferring);

  String get stateWord => switch (state) {
    DownloadEntryState.active when item.isText => switch (item.phase) {
      DownloadPhase.transferring => DownloadsText.downloading,
      DownloadPhase.verifying => DownloadsText.checkingText,
      DownloadPhase.adding => DownloadsText.addingText,
    },
    DownloadEntryState.active => DownloadsText.downloading,
    DownloadEntryState.paused => DownloadsText.paused,
    DownloadEntryState.queued ||
    DownloadEntryState.waiting => DownloadsText.waiting(item.entry),
    DownloadEntryState.preparing => PreparingStrings.status,
    DownloadEntryState.needsAttention => DownloadsText.needsAttention,
    DownloadEntryState.finished when item.isText => DownloadsText.textLinked,
    DownloadEntryState.finished => DownloadsText.addedToLibrary,
  };

  String get label => '$title, ${stateWord.toLowerCase()}';

  String? get _shortfall => item.shortfall?.message;

  String? get _message => DownloadsText.pluginMessage(
    item.sourceName ?? item.entry.pluginId,
    item.pluginMessage,
  );

  String? get value {
    if (state == DownloadEntryState.preparing) {
      return preparingSpoken(
        pluginName: _pluginName,
        detail: item.preparingDetail,
        waited: waited,
        offline: offline,
        standsStill: standsStill,
      );
    }
    if (state == DownloadEntryState.needsAttention) {
      return DownloadsText.sentences([
        DownloadsText.attention(item),
        if (_shortfall != null) DownloadsText.spoken(_shortfall!),
        ?_message,
      ]);
    }
    if (!_showsProgress) return null;
    final parts = [
      item.sizeUnknown
          ? DownloadsText.spoken(DownloadsText.soFar(item.bytesDone))
          : '${item.percent} percent',
    ];
    if (_showsTimeLeft) {
      final left = row.remaining;
      parts.add(
        left == null
            ? 'calculating time left'
            : DownloadsText.timeLeftSpoken(left),
      );
    }
    return parts.join(', ');
  }

  List<Widget> lines(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    return [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(
          children: [
            if (state == DownloadEntryState.needsAttention)
              const Padding(
                padding: EdgeInsets.only(right: 4),
                child: Icon(Icons.error_outline, size: 16),
              ),
            Flexible(child: Text(stateWord, style: theme.textTheme.bodyMedium)),
          ],
        ),
      ),
      if (state == DownloadEntryState.preparing)
        PreparingLines(
          id: item.id,
          pluginName: _pluginName,
          detail: item.preparingDetail,
          waited: waited,
          offline: offline,
          standsStill: standsStill,
        ),
      if (state == DownloadEntryState.needsAttention)
        Text(DownloadsText.attention(item), style: small),
      if (state == DownloadEntryState.needsAttention && _shortfall != null)
        Text(_shortfall!, style: small),
      if (state == DownloadEntryState.needsAttention && _message != null)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          // Plain text only, after the app's own sentence; never markup.
          child: Text(
            _message!,
            maxLines: 8,
            overflow: TextOverflow.ellipsis,
            style: small,
          ),
        ),
      if (_showsProgress) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: LinearProgressIndicator(
            key: downloadProgressKey(item.id),
            // No fraction while the size is unknown: an indeterminate bar,
            // which stands still (an empty track, the bytes in words below)
            // when the system asks for reduced motion.
            value: item.sizeUnknown
                ? (MediaQuery.disableAnimationsOf(context) ? 0 : null)
                : item.percent / 100,
            minHeight: 6,
          ),
        ),
        Wrap(
          spacing: 12,
          children: [
            if (item.sizeUnknown)
              Text(DownloadsText.soFar(item.bytesDone), style: small)
            else ...[
              Text('${item.percent}%', style: small),
              Text(
                DownloadsText.bytesOf(item.bytesDone, item.totalBytes),
                style: small,
              ),
            ],
            if (_showsTimeLeft)
              Text(
                row.remaining == null
                    ? DownloadsText.calculating
                    : DownloadsText.timeLeft(row.remaining!),
                style: small,
              ),
          ],
        ),
      ],
    ];
  }
}

/// The buttons the state allows. Each runs once per tap until its action has
/// finished, so a double tap never fires twice.
class _Controls extends ConsumerWidget {
  const _Controls({
    required this.row,
    required this.title,
    required this.controller,
    this.onRowGone,
    this.standsStill = false,
  });

  final DownloadListRow row;
  final String title;

  /// A preparing download has stood still for a while: "Plugin settings"
  /// joins Cancel.
  final bool standsStill;
  final DownloadsController controller;
  final ValueChanged<String>? onRowGone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = row.item;
    final entry = item.entry;
    final id = entry.id;
    if (entry.state == DownloadEntryState.needsAttention) {
      return AttentionControls(
        item: item,
        title: title,
        controller: controller,
        onRowGone: onRowGone == null ? null : () => onRowGone!(id),
      );
    }
    Widget control(String action, String text, Future<void> Function() run) =>
        DownloadControl(
          key: downloadControlKey(id, action),
          text: text,
          label: DownloadsText.label(text, title),
          onPressed: run,
        );
    // Taking a row away says so, and focus moves on (see the screen).
    Future<void> gone(Future<void> Function() act) async {
      final say = announcerFor(context);
      await act();
      say(DownloadsText.removed(title));
      onRowGone?.call(id);
    }

    Widget cancel() => control('cancel', DownloadsText.cancel, () async {
      if (await confirmCancelDownload(context, title)) {
        await gone(() => controller.cancel(id));
      }
    });
    // Play comes first: the book can be heard while it transfers. Quiet
    // entries (text) and states that cannot play have none.
    final play = item.canPlayWhileDownloading
        ? control('play', DownloadsText.play, () async {
            final started = await ref.read(downloadsPlayProvider)(entry.bookId);
            if (!started && context.mounted) {
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                const SnackBar(content: Text(DownloadsText.playFailed)),
              );
            }
          })
        : null;
    final controls = switch (entry.state) {
      DownloadEntryState.active => [
        control('pause', DownloadsText.pause, () => controller.pause(id)),
        cancel(),
      ],
      DownloadEntryState.paused => [
        control('resume', DownloadsText.resume, () => controller.resume(id)),
        cancel(),
      ],
      DownloadEntryState.queued || DownloadEntryState.waiting => [
        if (entry.state == DownloadEntryState.waiting &&
            entry.stateReason == WaitingReason.wifi.code)
          control(
            'cellular',
            DownloadsText.downloadNowOnCellular,
            () => controller.downloadNowOnCellular(id),
          ),
        // A title waiting for space offers the same place as the footer.
        if (entry.state == DownloadEntryState.waiting &&
            entry.stateReason == WaitingReason.storage.code)
          DownloadControl(
            key: downloadControlKey(id, AttentionFix.manageStorage.keyName),
            text: StorageShortfall.action,
            label: DownloadsText.manageStorageLabel(title),
            onPressed: () async =>
                ref.read(downloadsManageStorageProvider)(context),
          ),
        if (entry.state == DownloadEntryState.waiting &&
            entry.stateReason == WaitingReason.storage.code)
          DownloadControl(
            key: downloadControlKey(id, 'try-again'),
            text: DownloadsText.tryAgain,
            label: DownloadsText.tryAgainLabel(title),
            target: 48,
            onPressed: controller.recheckStorage,
          ),
        cancel(),
      ],
      // Nothing is on disk yet, so no confirmation: Cancel removes the entry
      // and no further call is made.
      DownloadEntryState.preparing => [
        control(
          'cancel',
          DownloadsText.cancel,
          () => gone(() => controller.cancel(id)),
        ),
        if (standsStill)
          control(
            AttentionFix.pluginSettings.keyName,
            PluginSettingsFixStrings.pluginSettings,
            () async =>
                unawaited(context.push(pluginDetailLocation(entry.pluginId))),
          ),
      ],
      DownloadEntryState.needsAttention => const <Widget>[],
      DownloadEntryState.finished => [
        // A text opens its BOOK (the Companion text card is there); it never
        // plays.
        if (entry.kind == DownloadKind.text && entry.targetBookId != null)
          control(
            'open',
            DownloadsText.openBook,
            () => controller.openInLibrary(entry.targetBookId!),
          ),
        if (entry.kind == DownloadKind.audiobook)
          control(
            'open',
            DownloadsText.openInLibrary,
            () => controller.openInLibrary(entry.bookId),
          ),
        control(
          'clear',
          DownloadsText.removeFromList,
          () => gone(() => controller.clearFinished(id)),
        ),
      ],
    };
    return Wrap(spacing: 4, runSpacing: 0, children: [?play, ...controls]);
  }
}

/// Asks before a cancel deletes anything. Keeping the download is the
/// default: it has the focus, and dismissing the dialog keeps it too.
Future<bool> confirmCancelDownload(BuildContext context, String title) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(DownloadsText.cancelTitle(title)),
      content: const Text(DownloadsText.cancelBody),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(false),
          style: TextButton.styleFrom(
            minimumSize: const Size(downloadTarget, downloadTarget),
          ),
          child: const Text(DownloadsText.keepDownloading),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: TextButton.styleFrom(
            minimumSize: const Size(downloadTarget, downloadTarget),
          ),
          child: const Text(DownloadsText.cancelDownload),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

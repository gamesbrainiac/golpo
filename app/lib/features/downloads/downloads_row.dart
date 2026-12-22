import 'dart:async';

import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_providers.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of a row; the value is the entry id.
ValueKey<String> downloadRowKey(String entryId) =>
    ValueKey('download-row:$entryId');

/// Key of a row's progress bar.
ValueKey<String> downloadProgressKey(String entryId) =>
    ValueKey('download-progress:$entryId');

/// Key of a row's control; [action] is `pause`, `resume`, `cancel`, `retry`,
/// `cellular`, `open` or `clear`.
ValueKey<String> downloadControlKey(String entryId, String action) =>
    ValueKey('download-$action:$entryId');

/// Cover side of a row, in logical pixels.
const double downloadRowCoverSize = 48;

/// Smallest tap target, in logical pixels (project rule).
const double _target = 44;

/// One download: cover placeholder, title and source, the state in words,
/// progress with bytes and time left for active rows, and the controls the
/// state allows.
///
/// Titles and source names are plain [Text], clipped and limited to a few
/// lines. The whole info block is one semantics node reading as a sentence
/// ("Dracula, downloading", value "42 percent, 12 minutes left"); the
/// controls are separate nodes labelled with the title.
class DownloadRowTile extends StatelessWidget {
  const DownloadRowTile({
    required this.row,
    required this.controller,
    super.key,
  });

  final DownloadListRow row;
  final DownloadsController controller;

  @override
  Widget build(BuildContext context) {
    final item = row.item;
    final entry = item.entry;
    final theme = Theme.of(context);
    final title = DownloadsText.clip(entry.title);
    final source = DownloadsText.clip(item.sourceName ?? entry.pluginId);
    final info = _Info(row: row, title: title);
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  container: true,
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
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                      ...info.lines(context),
                    ],
                  ),
                ),
                _Controls(row: row, title: title, controller: controller),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The words and the spoken sentence of a row.
class _Info {
  _Info({required this.row, required this.title});

  final DownloadListRow row;
  final String title;

  DownloadItem get item => row.item;
  DownloadEntryState get state => item.entry.state;

  bool get _showsProgress =>
      state == DownloadEntryState.active || state == DownloadEntryState.paused;

  String get stateWord => switch (state) {
    DownloadEntryState.active => DownloadsText.downloading,
    DownloadEntryState.paused => DownloadsText.paused,
    DownloadEntryState.queued ||
    DownloadEntryState.waiting => DownloadsText.waiting(item.entry),
    DownloadEntryState.needsAttention => DownloadsText.needsAttention,
    DownloadEntryState.finished => DownloadsText.addedToLibrary,
  };

  String get label => '$title, ${stateWord.toLowerCase()}';

  String? get value {
    if (state == DownloadEntryState.needsAttention) {
      return DownloadsText.attention(item);
    }
    if (!_showsProgress) return null;
    final parts = ['${item.percent} percent'];
    if (state == DownloadEntryState.active) {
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
      if (state == DownloadEntryState.needsAttention)
        Text(DownloadsText.attention(item), style: small),
      if (_showsProgress) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: LinearProgressIndicator(
            key: downloadProgressKey(item.id),
            value: item.percent / 100,
            minHeight: 6,
          ),
        ),
        Wrap(
          spacing: 12,
          children: [
            Text('${item.percent}%', style: small),
            Text(
              DownloadsText.bytesOf(item.bytesDone, item.totalBytes),
              style: small,
            ),
            if (state == DownloadEntryState.active)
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
class _Controls extends StatelessWidget {
  const _Controls({
    required this.row,
    required this.title,
    required this.controller,
  });

  final DownloadListRow row;
  final String title;
  final DownloadsController controller;

  @override
  Widget build(BuildContext context) {
    final item = row.item;
    final entry = item.entry;
    final id = entry.id;
    Widget control(String action, String text, Future<void> Function() run) =>
        _Control(
          key: downloadControlKey(id, action),
          text: text,
          label: DownloadsText.label(text, title),
          onPressed: run,
        );
    Widget cancel() => control('cancel', DownloadsText.cancel, () async {
      if (await _confirmCancel(context, title)) {
        await controller.cancel(id);
      }
    });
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
        cancel(),
      ],
      DownloadEntryState.needsAttention => [
        control('retry', DownloadsText.retry, () => controller.retry(id)),
        cancel(),
      ],
      DownloadEntryState.finished => [
        if (entry.kind == DownloadKind.audiobook)
          control(
            'open',
            DownloadsText.openInLibrary,
            () => controller.openInLibrary(entry.bookId),
          ),
        control(
          'clear',
          DownloadsText.removeFromList,
          () => controller.clearFinished(id),
        ),
      ],
    };
    return Wrap(spacing: 4, runSpacing: 0, children: controls);
  }
}

/// One text button of at least 44 by 44 points, spoken as "Pause Dracula".
class _Control extends StatefulWidget {
  const _Control({
    required this.text,
    required this.label,
    required this.onPressed,
    super.key,
  });

  final String text;
  final String label;
  final Future<void> Function() onPressed;

  @override
  State<_Control> createState() => _ControlState();
}

class _ControlState extends State<_Control> {
  bool _busy = false;

  Future<void> _tap() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onPressed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: !_busy,
    label: widget.label,
    excludeSemantics: true,
    onTap: _busy ? null : () => unawaited(_tap()),
    child: TextButton(
      onPressed: _busy ? null : () => unawaited(_tap()),
      style: TextButton.styleFrom(minimumSize: const Size(_target, _target)),
      child: Text(widget.text),
    ),
  );
}

/// Asks before a cancel deletes anything. Keeping the download is the
/// default: it has the focus, and dismissing the dialog keeps it too.
Future<bool> _confirmCancel(BuildContext context, String title) async {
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
            minimumSize: const Size(_target, _target),
          ),
          child: const Text(DownloadsText.keepDownloading),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: TextButton.styleFrom(
            minimumSize: const Size(_target, _target),
          ),
          child: const Text(DownloadsText.cancelDownload),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

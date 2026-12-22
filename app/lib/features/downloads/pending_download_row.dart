import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/downloads/download_control.dart';
import 'package:golpo/features/downloads/downloads_fix_actions.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_row.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo/features/downloads/pending_downloads_providers.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// A pending acquisition in the Downloads tab (task SRD-334): title, plugin,
/// what it waits for in a plain sentence, and the actions that status allows
/// (every one named with the title). The info block is one semantics node
/// ("Dracula, waiting for confirmation", value the sentence).
class PendingDownloadTile extends ConsumerWidget {
  const PendingDownloadTile({required this.item, super.key});

  final DownloadItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = item.pending!;
    final theme = Theme.of(context);
    final title = DownloadsText.clip(item.entry.title);
    final plugin = DownloadsText.clip(item.sourceName ?? item.entry.pluginId);
    final sentence = DownloadsText.pendingStatus(pending.status, plugin);
    final actions = ref.read(pendingDownloadsActionsProvider);
    final id = item.id;

    Widget control(String key, String text, Future<void> Function() run) =>
        DownloadControl(
          key: downloadControlKey(id, key),
          text: text,
          label: DownloadsText.label(text, title),
          onPressed: run,
        );

    Future<void> checkAgain() async {
      final say = announcerFor(context);
      final done = await actions.checkAgain(pending.attemptId);
      if (!done) say(DownloadsText.checkedJustNow);
    }

    Future<void> signIn() async {
      final run = ref.read(downloadsSignInProvider);
      if (await run(pending.title.pluginId)) await checkAgain();
    }

    Future<void> dismiss() async {
      final say = announcerFor(context);
      await actions.dismiss(pending.attemptId);
      say(DownloadsText.dismissed(title));
    }

    final controls = [
      if (pending.status == PendingStatus.signInRequired)
        control('sign-in', DownloadsText.signIn, signIn),
      if (pending.canCheckAgain &&
          pending.status != PendingStatus.signInRequired)
        control('check-again', DownloadsText.checkAgain, checkAgain),
      if (pending.status == PendingStatus.downloadWillRetry)
        control(
          'download-now',
          DownloadsText.downloadNow,
          () => actions.downloadNow(pending),
        ),
      if (pending.canDismiss)
        control('dismiss', DownloadsText.dismiss, dismiss),
    ];
    return Padding(
      key: downloadRowKey(id),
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
                  label:
                      '$title, ${DownloadsText.pendingHeading.toLowerCase()}',
                  value: sentence,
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
                        plugin,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 2),
                      Text(sentence, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                if (controls.isNotEmpty) Wrap(spacing: 4, children: controls),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

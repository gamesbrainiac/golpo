import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/downloads/download_control.dart';
import 'package:golpo/features/downloads/downloads_fix_actions.dart';
import 'package:golpo/features/downloads/downloads_providers.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the footer (the storage summary and its link).
const downloadsStorageFooterKey = ValueKey('downloads-storage-footer');

/// Key of the footer's "Manage downloaded books" link.
const downloadsManageLinkKey = ValueKey('downloads-manage-link');

/// The storage footer at the end of the Downloads tab (design: storage
/// summary). One text, read as one sentence, and a link to the library
/// storage view; the link is a 44 pt target.
class DownloadsStorageFooter extends ConsumerWidget {
  const DownloadsStorageFooter({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(downloadStorageProvider).value;
    if (summary == null) return const SizedBox.shrink();
    final manageStorage = ref.read(downloadsManageStorageProvider);
    return Padding(
      key: downloadsStorageFooterKey,
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // One sentence with the units spelled out for speech.
          Semantics(
            container: true,
            label: DownloadsText.spoken(DownloadsText.storageSummary(summary)),
            excludeSemantics: true,
            child: Text(
              DownloadsText.storageSummary(summary),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          TextButton(
            key: downloadsManageLinkKey,
            style: TextButton.styleFrom(
              minimumSize: const Size(downloadTarget, downloadTarget),
            ),
            onPressed: () => manageStorage(context),
            child: const Text(DownloadsText.manageDownloadedBooks),
          ),
        ],
      ),
    );
  }
}

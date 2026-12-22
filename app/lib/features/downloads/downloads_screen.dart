import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/downloads/downloads_announcements.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_providers.dart';
import 'package:golpo/features/downloads/downloads_row.dart';
import 'package:golpo/features/downloads/downloads_storage_footer.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo/features/downloads/pending_download_row.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/widgets/empty_state.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of a section heading; the value is the heading text.
ValueKey<String> downloadSectionKey(String heading) =>
    ValueKey('download-section:$heading');

/// The Downloads tab (task 3.19 of add-search-and-downloads): Active,
/// Waiting, Needs attention and Finished sections (empty ones hidden), or an
/// empty state that points to Search.
class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  final _announcements = DownloadAnnouncementPolicy();

  /// One focus target per section heading, so focus has somewhere to go when
  /// a fix takes a row out of its section.
  final _headingFocus = {
    for (final h in DownloadsText.sectionHeadings)
      h: FocusNode(skipTraversal: true),
  };

  /// The controller's one-off sentences (a cancel that came too late), each
  /// shown once and spoken.
  Stream<String>? _noticeSource;
  StreamSubscription<String>? _notices;

  void _listenToNotices(Stream<String> source) {
    if (identical(source, _noticeSource)) return;
    _noticeSource = source;
    unawaited(_notices?.cancel());
    _notices = source.listen((text) {
      if (!mounted) return;
      announceToScreenReader(context, text);
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(text)));
    });
  }

  @override
  void dispose() {
    unawaited(_notices?.cancel());
    for (final n in _headingFocus.values) {
      n.dispose();
    }
    super.dispose();
  }

  /// After a row left Needs attention: focus its heading, or the first
  /// heading still on screen.
  void _focusAfterRowGone() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final h in DownloadsText.sectionHeadings) {
        final node = _headingFocus[h]!;
        if (node.context != null) {
          node.requestFocus();
          return;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Polite announcements, once per change (see DownloadAnnouncementPolicy).
    ref.listen(downloadRowsProvider, (previous, next) {
      final rows = next.value;
      if (rows == null) return;
      for (final line in _announcements.update([
        for (final r in rows) r.item,
      ])) {
        announceToScreenReader(context, line);
      }
    });
    _listenToNotices(ref.watch(downloadsNoticesProvider));
    final rows = ref.watch(downloadRowsProvider).value;
    final controller = ref.watch(downloadsControllerProvider);
    return PlaceholderScreen(
      title: DownloadsText.screenTitle,
      children: [
        Expanded(
          child: rows == null
              ? const SizedBox.shrink()
              : rows.isEmpty
              ? EmptyState(
                  icon: Icons.download,
                  title: DownloadsText.emptyTitle,
                  message: DownloadsText.emptyMessage,
                  actionLabel: DownloadsText.emptyAction,
                  onAction: () => context.go(AppRoutes.search),
                )
              : _Sections(
                  rows: rows,
                  controller: controller,
                  headingFocus: _headingFocus,
                  onRowGone: _focusAfterRowGone,
                ),
        ),
        if (rows != null) const DownloadsStorageFooter(),
      ],
    );
  }
}

class _Sections extends StatelessWidget {
  const _Sections({
    required this.rows,
    required this.controller,
    required this.headingFocus,
    required this.onRowGone,
  });

  final List<DownloadListRow> rows;
  final DownloadsController controller;
  final Map<String, FocusNode> headingFocus;
  final VoidCallback onRowGone;

  static List<DownloadListRow> _in(
    List<DownloadListRow> rows,
    Set<DownloadEntryState> states,
  ) => [
    for (final r in rows)
      if (r.item.pending == null && states.contains(r.item.entry.state)) r,
  ];

  @override
  Widget build(BuildContext context) {
    final finished = _in(rows, {DownloadEntryState.finished})
      ..sort(
        (a, b) => (b.item.entry.finishedAt ?? b.item.entry.updatedAt).compareTo(
          a.item.entry.finishedAt ?? a.item.entry.updatedAt,
        ),
      );
    final sections = [
      (
        DownloadsText.pendingHeading,
        [
          for (final r in rows)
            if (r.item.pending != null) r,
        ],
      ),
      (
        DownloadsText.activeHeading,
        _in(rows, {DownloadEntryState.active, DownloadEntryState.paused}),
      ),
      (
        DownloadsText.waitingHeading,
        _in(rows, {DownloadEntryState.queued, DownloadEntryState.waiting}),
      ),
      (
        DownloadsText.attentionHeading,
        _in(rows, {DownloadEntryState.needsAttention}),
      ),
      (DownloadsText.finishedHeading, finished),
    ];
    return ListView(
      children: [
        for (final (heading, members) in sections)
          if (members.isNotEmpty) ...[
            Padding(
              key: downloadSectionKey(heading),
              padding: const EdgeInsets.only(top: 16, bottom: 4),
              child: Focus(
                focusNode: headingFocus[heading],
                includeSemantics: false,
                child: Semantics(
                  header: true,
                  child: Text(
                    heading,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
            ),
            for (final r in members)
              if (r.item.pending != null)
                PendingDownloadTile(
                  key: ValueKey('tile:${r.item.id}'),
                  item: r.item,
                )
              else
                DownloadRowTile(
                  key: ValueKey('tile:${r.item.id}'),
                  row: r,
                  controller: controller,
                  onRowGone: onRowGone,
                ),
          ],
      ],
    );
  }
}

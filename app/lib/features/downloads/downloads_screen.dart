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
import 'package:golpo/features/downloads/notifications_off_hint.dart';
import 'package:golpo/features/downloads/pending_download_row.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/widgets/covered_scroll.dart';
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

class _DownloadsScreenState extends ConsumerState<DownloadsScreen>
    with WidgetsBindingObserver {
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

  /// Whether the tab is the one on screen (the shell keeps visited tabs
  /// alive but switches their tickers off).
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    if (shown && !_shown) _recheckStorage();
    _shown = shown;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _shown) _recheckStorage();
  }

  /// Free space is read again (task 3.41): the footer's figure and any entry
  /// waiting for storage follow it.
  void _recheckStorage() =>
      unawaited(ref.read(downloadsControllerProvider).recheckStorage());

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_notices?.cancel());
    for (final n in [..._headingFocus.values, ..._rowFocus.values]) {
      n.dispose();
    }
    super.dispose();
  }

  /// One focus target per row, so focus can move to the row after the one an
  /// action took away.
  final _rowFocus = <String, FocusNode>{};

  FocusNode _focusFor(String id) =>
      _rowFocus.putIfAbsent(id, () => FocusNode(skipTraversal: true));

  /// The rows as last drawn: id, and the heading of its section, in order.
  var _order = <(String id, String heading)>[];

  /// The row an action is taking away; focus moves once it is gone.
  String? _leaving;

  /// A row left the list (cancelled, removed, finished and cleared, fixed):
  /// focus goes to the next row of its section, else its heading, else the
  /// first heading on screen. Waits for the queue to drop the row.
  void _focusAfterRowGone(String id) {
    _leaving = id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final rows = ref.read(downloadRowsProvider).value;
      if (mounted && rows != null) _moveFocusIfRowLeft(rows);
    });
  }

  void _moveFocusIfRowLeft(List<DownloadListRow> rows) {
    final gone = [
      for (final id in _rowFocus.keys)
        if (!rows.any((r) => r.item.id == id)) id,
    ];
    if (gone.isNotEmpty) {
      // Dropped once their tiles are unmounted.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final id in gone) {
          if (rows.any((r) => r.item.id == id)) continue;
          _rowFocus.remove(id)?.dispose();
        }
      });
    }
    final id = _leaving;
    if (id == null || rows.any((r) => r.item.id == id)) return;
    _leaving = null;
    final index = _order.indexWhere((e) => e.$1 == id);
    final heading = index < 0 ? null : _order[index].$2;
    final stillThere = {for (final r in rows) r.item.id};
    String? next;
    if (index >= 0) {
      for (final e in _order.skip(index + 1)) {
        if (e.$2 != heading) break;
        if (stillThere.contains(e.$1)) {
          next = e.$1;
          break;
        }
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final row = next == null ? null : _rowFocus[next];
      if (row != null && row.context != null) {
        row.requestFocus();
        return;
      }
      final own = heading == null ? null : _headingFocus[heading];
      if (own != null && own.context != null) {
        own.requestFocus();
        return;
      }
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
      final said = DownloadAnnouncementPolicy.coalesce(
        _announcements.update([for (final r in rows) r.item]),
      );
      if (said != null) announceToScreenReader(context, said);
      _moveFocusIfRowLeft(rows);
    });
    _listenToNotices(ref.watch(downloadsNoticesProvider));
    final rows = ref.watch(downloadRowsProvider).value;
    final controller = ref.watch(downloadsControllerProvider);
    return PlaceholderScreen(
      title: DownloadsText.screenTitle,
      children: [
        const NotificationsOffHint(),
        Expanded(
          child: rows == null
              ? const SizedBox.shrink()
              : rows.isEmpty
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: MediaQuery.removePadding(
                        context: context,
                        removeBottom: true,
                        child: EmptyState(
                          icon: Icons.download,
                          title: DownloadsText.emptyTitle,
                          message: DownloadsText.emptyMessage,
                          actionLabel: DownloadsText.emptyAction,
                          onAction: () => context.go(AppRoutes.search),
                        ),
                      ),
                    ),
                    const DownloadsStorageFooter(),
                    // The mini player covers this part.
                    const _Covered(),
                  ],
                )
              : _Sections(
                  rows: rows,
                  controller: controller,
                  headingFocus: _headingFocus,
                  rowFocus: _focusFor,
                  onOrder: (order) => _order = order,
                  onRowGone: _focusAfterRowGone,
                ),
        ),
      ],
    );
  }
}

/// The height at the lower edge that lies under the mini player.
class _Covered extends StatelessWidget {
  const _Covered();

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: MediaQuery.paddingOf(context).bottom);
}

class _Sections extends StatelessWidget {
  const _Sections({
    required this.rows,
    required this.controller,
    required this.headingFocus,
    required this.rowFocus,
    required this.onOrder,
    required this.onRowGone,
  });

  final List<DownloadListRow> rows;
  final DownloadsController controller;
  final Map<String, FocusNode> headingFocus;
  final FocusNode Function(String id) rowFocus;
  final void Function(List<(String, String)> order) onOrder;
  final ValueChanged<String> onRowGone;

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
        _in(rows, {
          DownloadEntryState.active,
          DownloadEntryState.paused,
          DownloadEntryState.preparing,
        }),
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
    onOrder([
      for (final (heading, members) in sections)
        for (final r in members) (r.item.id, heading),
    ]);
    return CoveredListView(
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
                  focusNode: rowFocus(r.item.id),
                  onRowGone: onRowGone,
                )
              else
                DownloadRowTile(
                  key: ValueKey('tile:${r.item.id}'),
                  row: r,
                  controller: controller,
                  focusNode: rowFocus(r.item.id),
                  onRowGone: onRowGone,
                ),
          ],
        const DownloadsStorageFooter(),
      ],
    );
  }
}

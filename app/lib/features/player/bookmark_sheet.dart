import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/bookmark_note_dialog.dart';
import 'package:golpo/features/player/bookmark_share.dart';
import 'package:golpo/features/player/bookmark_text.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the options menu in the sheet header, for tests.
const bookmarkMenuKey = ValueKey('bookmark-menu');

/// Key of the export entry of the options menu, for tests.
const bookmarkExportKey = ValueKey('bookmark-export');

/// What the options menu of the sheet does when chosen.
enum BookmarkMenuChoice {
  /// Shares the bookmarks of the book as a plain text file.
  export,
}

/// Key of the bookmark list, for tests.
const bookmarkListKey = ValueKey('bookmark-list');

/// Key of the empty state, for tests.
const bookmarksEmptyKey = ValueKey('bookmarks-empty');

/// Key of the heading of the user's bookmarks.
const bookmarkManualHeaderKey = ValueKey('bookmarks-manual-header');

/// Key of the heading of the automatic bookmarks.
const bookmarkAutomaticHeaderKey = ValueKey('bookmarks-automatic-header');

/// Key of the row of the bookmark with [id].
ValueKey<String> bookmarkRowKey(int id) => ValueKey('bookmark-row-$id');

/// The bookmarks of a book now and after each change, by position.
final bookmarksOfBookProvider = StreamProvider.autoDispose
    .family<List<Bookmark>, String>((ref, bookId) async* {
      final service = await ref.watch(bookmarkServiceProvider.future);
      yield* service.watch(bookId);
    });

/// Key of the edit action of the row of the bookmark with [id].
ValueKey<String> bookmarkEditKey(int id) => ValueKey('bookmark-edit-$id');

/// Key of the delete action of the row of the bookmark with [id].
ValueKey<String> bookmarkDeleteKey(int id) => ValueKey('bookmark-delete-$id');

/// Key of the undo bar shown for [bookmarkUndoWindow] after a delete.
const bookmarkUndoBarKey = ValueKey('bookmark-undo-bar');

/// Key of the undo button.
const bookmarkUndoKey = ValueKey('bookmark-undo');

/// The smallest tap target, in logical points.
const double bookmarkMinTarget = 44;

/// Opens the bookmark sheet of the book in the player as a modal bottom
/// sheet.
///
/// The book's bookmarks are listed by position in two groups, the user's own
/// first and the automatic ones after them. Tapping a row closes the sheet and
/// moves playback there (see [BookmarkSheet]); an empty book shows an
/// explanation of how to add one.
Future<void> showBookmarkSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => const BookmarkSheet(),
  );
}

/// The content of the bookmark sheet.
///
/// **Jumping** uses the engine's `seek`: the play state is kept (a paused
/// book stays paused, a playing one keeps playing from the bookmark), a
/// position beyond the book is clamped to its end, and, because it is a long
/// seek, it may add an automatic bookmark at the place the listener left
/// (PLY-503). A clamped jump is shown in a snack bar and announced.
class BookmarkSheet extends ConsumerStatefulWidget {
  const BookmarkSheet({super.key});

  @override
  ConsumerState<BookmarkSheet> createState() => _BookmarkSheetState();
}

class _BookmarkSheetState extends ConsumerState<BookmarkSheet> {
  /// The bookmark deleted last, while it can still be brought back.
  Bookmark? _undoable;
  Timer? _undoTimer;

  @override
  void dispose() {
    // Leaving the sheet commits the delete: it was written when the row
    // went, so there is nothing to undo or to write back.
    _undoTimer?.cancel();
    super.dispose();
  }

  Future<void> _edit(Bookmark bookmark) async {
    final announce = announcerFor(context);
    final service = await ref.read(bookmarkServiceProvider.future);
    if (!mounted) return;
    final text = await showBookmarkNoteDialog(context, bookmark);
    if (text == null) return;
    try {
      await service.setNote(bookmark.id, text);
      announce(bookmarkNoteSavedNotice);
    } on BookmarkException {
      announce(bookmarkNoteFailedNotice);
    }
  }

  Future<void> _delete(Bookmark bookmark) async {
    final announce = announcerFor(context);
    final service = await ref.read(bookmarkServiceProvider.future);
    final removed = await service.delete(bookmark.id);
    if (removed == null) return;
    announce(
      '$bookmarkDeletedNotice. $bookmarkUndoLabel is available for 5 '
      'seconds',
    );
    if (!mounted) return;
    // A newer delete replaces the offer: the earlier one stays deleted.
    _undoTimer?.cancel();
    setState(() => _undoable = removed);
    _undoTimer = Timer(bookmarkUndoWindow, () {
      if (mounted) setState(() => _undoable = null);
    });
  }

  Future<void> _undo() async {
    final removed = _undoable;
    if (removed == null) return;
    _undoTimer?.cancel();
    setState(() => _undoable = null);
    final announce = announcerFor(context);
    final service = await ref.read(bookmarkServiceProvider.future);
    await service.restore(removed);
    announce(bookmarkRestoredNotice);
  }

  /// Shares the bookmarks of the book as text (see [bookmarkExportText]).
  Future<void> _export(
    String title,
    List<Bookmark> bookmarks,
    BookTimeline? timeline,
  ) {
    final text = bookmarkExportText(
      bookTitle: title,
      bookmarks: bookmarks,
      timeline: timeline,
    );
    return ref.read(bookmarkShareProvider).shareText(text, subject: title);
  }

  Future<void> _jump(
    BuildContext context,
    PlaybackEngine engine,
    Bookmark bookmark,
  ) async {
    final announce = announcerFor(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final total = engine.state.total;
    final target = Duration(milliseconds: bookmark.positionMs);
    Navigator.of(context).pop();
    await engine.seek(target);
    final clamped = total > Duration.zero && target > total;
    final chapter = engine.state.chapterTitle;
    announce(
      clamped
          ? bookmarkBeyondEndNotice
          : 'Playing from ${spokenDuration(target)}'
                '${chapter == null ? '' : ', $chapter'}',
    );
    if (clamped) {
      messenger?.showSnackBar(
        const SnackBar(content: Text(bookmarkBeyondEndNotice)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final state = ref.watch(playbackStateProvider).value;
    final engine = ref.watch(playbackEngineProvider).value;
    final bookId = state?.bookId;
    final bookmarks = bookId == null
        ? const AsyncValue<List<Bookmark>>.data([])
        : ref.watch(bookmarksOfBookProvider(bookId));
    final list = bookmarks.value;
    final timeline = state?.timeline;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.7;
    final title = state?.book?.title;
    // Export needs a book with a title, at least one bookmark, and a share
    // mechanism on this build (none is wired yet: see [BookmarkShare]).
    final exportable =
        title != null &&
        (list?.isNotEmpty ?? false) &&
        ref.watch(bookmarkShareProvider).available;

    final manual = [
      for (final b in list ?? const <Bookmark>[])
        if (b.isManual) b,
    ];
    final automatic = [
      for (final b in list ?? const <Bookmark>[])
        if (!b.isManual) b,
    ];

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              GolpoSpacing.screenPadding,
              0,
              GolpoSpacing.screenPadding,
              GolpoSpacing.md,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      bookmarkSheetTitle,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                ),
                PopupMenuButton<BookmarkMenuChoice>(
                  key: bookmarkMenuKey,
                  tooltip: bookmarkMenuLabel,
                  icon: Icon(Icons.more_vert, color: palette.textSecondary),
                  // 24 points of icon plus 10 each side: a 44 point target.
                  padding: const EdgeInsets.all(10),
                  onSelected: (choice) {
                    if (choice == BookmarkMenuChoice.export && title != null) {
                      unawaited(_export(title, list ?? const [], timeline));
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem<BookmarkMenuChoice>(
                      key: bookmarkExportKey,
                      value: BookmarkMenuChoice.export,
                      enabled: exportable,
                      child: const Text(bookmarkExportLabel),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (list != null && list.isEmpty)
            _EmptyState(palette: palette)
          else
            Flexible(
              child: ListView(
                key: bookmarkListKey,
                shrinkWrap: true,
                children: [
                  if (manual.isNotEmpty) ...[
                    _Header(
                      key: bookmarkManualHeaderKey,
                      text: manualGroupTitle,
                      palette: palette,
                    ),
                    for (final b in manual)
                      _BookmarkRow(
                        bookmark: b,
                        chapter: timeline
                            ?.chapterAt(Duration(milliseconds: b.positionMs))
                            ?.title,
                        palette: palette,
                        onTap: engine == null
                            ? null
                            : () => unawaited(_jump(context, engine, b)),
                        onEdit: () => unawaited(_edit(b)),
                        onDelete: () => unawaited(_delete(b)),
                      ),
                  ],
                  if (automatic.isNotEmpty) ...[
                    _Header(
                      key: bookmarkAutomaticHeaderKey,
                      text: automaticGroupTitle,
                      palette: palette,
                    ),
                    for (final b in automatic)
                      _BookmarkRow(
                        bookmark: b,
                        chapter: timeline
                            ?.chapterAt(Duration(milliseconds: b.positionMs))
                            ?.title,
                        palette: palette,
                        onTap: engine == null
                            ? null
                            : () => unawaited(_jump(context, engine, b)),
                        onEdit: () => unawaited(_edit(b)),
                        onDelete: () => unawaited(_delete(b)),
                      ),
                  ],
                ],
              ),
            ),
          if (_undoable != null) _UndoBar(palette: palette, onUndo: _undo),
        ],
      ),
    );
  }
}

class _UndoBar extends StatelessWidget {
  const _UndoBar({required this.palette, required this.onUndo});

  final GolpoPalette palette;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Padding(
        key: bookmarkUndoBarKey,
        padding: const EdgeInsets.symmetric(
          horizontal: GolpoSpacing.screenPadding,
          vertical: GolpoSpacing.md,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                bookmarkDeletedNotice,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: palette.text,
                ),
              ),
            ),
            TextButton(
              key: bookmarkUndoKey,
              style: TextButton.styleFrom(
                minimumSize: const Size(bookmarkMinTarget, bookmarkMinTarget),
              ),
              onPressed: onUndo,
              child: const Text(bookmarkUndoLabel),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.palette});

  final GolpoPalette palette;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      key: bookmarksEmptyKey,
      padding: const EdgeInsets.fromLTRB(
        GolpoSpacing.screenPadding,
        GolpoSpacing.md,
        GolpoSpacing.screenPadding,
        GolpoSpacing.xxxl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.bookmark_border, color: palette.muted, size: 32),
          const SizedBox(height: GolpoSpacing.lg),
          Text(bookmarksEmptyTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: GolpoSpacing.md),
          Text(
            bookmarksEmptyBody,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: palette.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required super.key,
    required this.text,
    required this.palette,
  });

  final String text;
  final GolpoPalette palette;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          GolpoSpacing.screenPadding,
          GolpoSpacing.lg,
          GolpoSpacing.screenPadding,
          GolpoSpacing.xs,
        ),
        child: Text(
          text,
          style: Theme.of(context).textTheme.labelLarge
              ?.copyWith(color: palette.muted),
        ),
      ),
    );
  }
}

class _BookmarkRow extends StatelessWidget {
  const _BookmarkRow({
    required this.bookmark,
    required this.chapter,
    required this.palette,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  final Bookmark bookmark;
  final String? chapter;
  final GolpoPalette palette;
  final VoidCallback? onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final time = formatClock(Duration(milliseconds: bookmark.positionMs));
    final tappable = Semantics(
      button: true,
      label: bookmarkRowLabel(bookmark, chapter: chapter),
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        key: bookmarkRowKey(bookmark.id),
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: bookmarkMinTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: GolpoSpacing.screenPadding,
                vertical: GolpoSpacing.md,
              ),
              child: Row(
                children: [
                  Icon(
                    bookmark.isManual ? Icons.bookmark : Icons.bookmark_border,
                    color: palette.accent,
                  ),
                  const SizedBox(width: GolpoSpacing.xxl),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bookmarkTitle(bookmark),
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: palette.text,
                          ),
                        ),
                        if (chapter != null)
                          Text(
                            chapter!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: palette.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: GolpoSpacing.xxl),
                  Text(
                    time,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return Row(
      children: [
        Expanded(child: tappable),
        _RowAction(
          key: bookmarkEditKey(bookmark.id),
          icon: Icons.edit_outlined,
          label: bookmarkEditLabel(bookmark),
          color: palette.textSecondary,
          onPressed: onEdit,
        ),
        _RowAction(
          key: bookmarkDeleteKey(bookmark.id),
          icon: Icons.delete_outline,
          label: bookmarkDeleteLabel(bookmark),
          color: palette.textSecondary,
          onPressed: onDelete,
        ),
        const SizedBox(width: GolpoSpacing.md),
      ],
    );
  }
}

/// An icon button of a row (edit or delete), at least 44 points, with its
/// own spoken label so neither needs a swipe.
class _RowAction extends StatelessWidget {
  const _RowAction({
    required super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: IconButton(
        icon: Icon(icon, color: color),
        tooltip: label,
        onPressed: onPressed,
        constraints: const BoxConstraints(
          minWidth: bookmarkMinTarget,
          minHeight: bookmarkMinTarget,
        ),
      ),
    );
  }
}

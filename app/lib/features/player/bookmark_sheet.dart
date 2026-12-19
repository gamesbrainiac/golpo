import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/bookmark_text.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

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
class BookmarkSheet extends ConsumerWidget {
  const BookmarkSheet({super.key});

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
  Widget build(BuildContext context, WidgetRef ref) {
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
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Semantics(
                header: true,
                child: Text(
                  bookmarkSheetTitle,
                  style: theme.textTheme.titleLarge,
                ),
              ),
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
                      ),
                  ],
                ],
              ),
            ),
        ],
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
  });

  final Bookmark bookmark;
  final String? chapter;
  final GolpoPalette palette;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final time = formatClock(Duration(milliseconds: bookmark.positionMs));
    return Semantics(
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
  }
}

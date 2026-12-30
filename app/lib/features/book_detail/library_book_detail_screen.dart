/// The detail screen of a LIBRARY audiobook (task TXT-113 of
/// add-companion-texts), separate from the plugin-result screen. Reading
/// order: back, header (cover, title, author, duration, progress), file
/// state, the primary action, the Companion text slot, the other actions,
/// then the chapters. The primary action is pinned in a bar under the scroll
/// view while its place in the scroll is out of sight.
///
/// Chapters are read-only rows: the current one is marked, and a tap does
/// nothing (the player owns chapter navigation).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/book_detail/book_details_section.dart';
import 'package:golpo/features/book_detail/library_book_providers.dart';
import 'package:golpo/features/book_detail/library_book_text.dart';
import 'package:golpo/features/library/copies/copies_providers.dart';
import 'package:golpo/features/library/copies/copies_text.dart';
import 'package:golpo/features/library/copies/copy_choice.dart';
import 'package:golpo/features/library/delete_flow.dart';
import 'package:golpo/features/library/edit/edit_item_screen.dart';
import 'package:golpo/features/library/library_availability_providers.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/open_book.dart';
import 'package:golpo/features/library/progress_actions.dart';
import 'package:golpo/features/library/relocate_flow.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/plugins/enrichment/details_search_sheet.dart';
import 'package:golpo/features/plugins/enrichment/details_search_text.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const libraryBookBackKey = ValueKey('library-book-back');
const libraryBookCoverKey = ValueKey('library-book-cover');
const libraryBookLoadingKey = ValueKey('library-book-loading');
const libraryBookNotFoundKey = ValueKey('library-book-not-found');
const libraryBookRetryKey = ValueKey('library-book-retry');
const libraryBookPlayKey = ValueKey('library-book-play');
const libraryBookFileStateKey = ValueKey('library-book-file-state');
const libraryBookSlotKey = ValueKey('library-book-companion-slot');
const libraryBookEditKey = ValueKey('library-book-edit');
const libraryBookFindDetailsKey = ValueKey('library-book-find-details');
const libraryBookFinishKey = ValueKey('library-book-finish');
const libraryBookResetKey = ValueKey('library-book-reset');
const libraryBookCopiesNoticeKey = ValueKey('library-book-copies-notice');
const libraryBookChooseCopyKey = ValueKey('library-book-choose-copy');
const libraryBookLocateKey = ValueKey('library-book-locate');
const libraryBookDeleteKey = ValueKey('library-book-delete');
const libraryBookCurrentChapterKey = ValueKey('library-book-current-chapter');

const double _minTarget = 48;
const double _coverSize = 112;
const double _coverSizeStacked = 72;
const double _maxWidth = 640;
const double _sidePad = 16;

/// The screen of the library book [bookId].
///
/// [companionTextSlot] is where the Companion text card goes (task 1.14);
/// when null, `libraryBookCompanionSlotProvider` supplies it, and nothing is
/// shown when that is null too.
class LibraryBookDetailScreen extends ConsumerWidget {
  const LibraryBookDetailScreen({
    required this.bookId,
    this.companionTextSlot,
    super.key,
  });

  final String bookId;
  final Widget? companionTextSlot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final details = ref.watch(libraryBookDetailProvider(bookId));
    ref.listen(libraryBookDetailProvider(bookId), (previous, next) {
      if (previous?.value != null && next is AsyncData && next.value == null) {
        announceToScreenReader(context, LibraryBookText.notFound);
      }
    });
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxWidth),
            child: switch (details) {
              AsyncData(:final value) when value != null => _Loaded(
                key: ValueKey(bookId),
                details: value,
                slot:
                    companionTextSlot ??
                    ref.watch(libraryBookCompanionSlotProvider(bookId)),
              ),
              AsyncData() => const _Plain(
                body: _Message(
                  LibraryBookText.notFound,
                  key: libraryBookNotFoundKey,
                ),
              ),
              AsyncError() => _Plain(
                body: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _Message(LibraryBookText.loadFailed),
                    _Button(
                      key: libraryBookRetryKey,
                      label: LibraryBookText.tryAgain,
                      filled: false,
                      onPressed: () =>
                          ref.invalidate(libraryBookDetailProvider(bookId)),
                    ),
                  ],
                ),
              ),
              _ => const _Plain(body: _Loading()),
            },
          ),
        ),
      ),
    );
  }
}

class _Plain extends StatelessWidget {
  const _Plain({required this.body});

  final Widget body;

  @override
  Widget build(BuildContext context) => CoveredListView(
    padding: EdgeInsets.fromLTRB(
      _sidePad,
      _sidePad,
      _sidePad,
      _sidePad + MediaQuery.paddingOf(context).bottom,
    ),
    children: [const _Back(), const SizedBox(height: 16), body],
  );
}

class _Back extends StatelessWidget {
  const _Back();

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: _minTarget,
        minHeight: _minTarget,
      ),
      child: IconButton(
        key: libraryBookBackKey,
        tooltip: LibraryBookText.back,
        icon: const Icon(Icons.arrow_back),
        onPressed: () {
          final router = GoRouter.maybeOf(context);
          if (router != null && router.canPop()) {
            router.pop();
          } else {
            unawaited(Navigator.of(context).maybePop());
          }
        },
      ),
    ),
  );
}

class _Loaded extends ConsumerStatefulWidget {
  const _Loaded({required this.details, required this.slot, super.key});

  final BookDetails details;
  final Widget? slot;

  @override
  ConsumerState<_Loaded> createState() => _LoadedState();
}

class _LoadedState extends ConsumerState<_Loaded> {
  final _scroll = ScrollController();
  final _viewKey = GlobalKey();
  final _slotKey = GlobalKey();
  final _stuck = ValueNotifier<bool>(false);
  double? _slotHeight;

  /// The copies in the book; worked out once per change of the book.
  late BookCopies? _copies = findBookCopies(widget.details);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_check);
  }

  @override
  void didUpdateWidget(_Loaded old) {
    super.didUpdateWidget(old);
    if (!identical(old.details, widget.details)) {
      _copies = findBookCopies(widget.details);
    }
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_check)
      ..dispose();
    _stuck.dispose();
    super.dispose();
  }

  /// How much of the lower end the mini player covers.
  double _covered = 0;

  /// Whether the primary action's place is fully inside the scroll view, clear
  /// of what covers it.
  void _check() {
    if (!mounted) return;
    final view = _viewKey.currentContext?.findRenderObject();
    final slot = _slotKey.currentContext?.findRenderObject();
    if (view is! RenderBox || !view.attached || !view.hasSize) return;
    if (slot is! RenderBox || !slot.attached || !slot.hasSize) {
      _stuck.value = true;
      return;
    }
    if (!_stuck.value) _slotHeight = slot.size.height;
    final top = slot.localToGlobal(Offset.zero).dy;
    final viewTop = view.localToGlobal(Offset.zero).dy;
    _stuck.value =
        !(top >= viewTop - 0.5 &&
            top + slot.size.height <=
                viewTop +
                    view.size.height -
                    (_stuck.value ? 0 : _covered) +
                    0.5);
  }

  @override
  Widget build(BuildContext context) {
    _covered = MediaQuery.paddingOf(context).bottom;
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    final theme = Theme.of(context);
    final book = widget.details.book;
    final files = widget.details.files;
    final chapters = widget.details.chapters;
    final totalMs = files.fold<int>(0, (sum, f) => sum + f.durationMs);
    final progress = ref.watch(libraryBookProgressProvider(book.id)).value;
    final availability = ref.watch(bookAvailabilityProvider(book.id)).value;
    final copies = _copies;
    final askAboutCopies =
        copies != null &&
        ref.watch(
          undecidedCopiesProvider.select(
            (v) => v.value?.containsKey(book.id) ?? false,
          ),
        );
    final coverPath = book.coverPath;
    final bytes = coverPath == null
        ? null
        : ref.watch(coverBytesProvider(coverPath)).value;
    final finished = progress?.finished ?? false;
    final positionMs = progress?.positionMs ?? 0;
    final inProgress = !finished && positionMs > 0;
    final fraction = progress?.fraction(totalMs) ?? 0;
    final stacked = MediaQuery.textScalerOf(context).scale(10) >= 15;
    final author = book.author?.trim();
    final seconds = (totalMs / 1000).round();
    final progressText = finished
        ? LibraryBookText.finished
        : inProgress
        ? LibraryBookText.listened((fraction * 100).round())
        : LibraryBookText.notStarted;
    final missing = availability != null && !availability.isAvailable;
    final fileState = !missing
        ? null
        : availability.accessRemoved
        ? LibraryBookText.accessRemoved
        : availability.needsDownload
        ? LibraryBookText.notDownloaded
        : availability.status == AvailabilityStatus.missing
        ? LibraryBookText.fileMissing
        : LibraryBookText.partlyMissing;
    String? currentId;
    if (!finished) {
      for (final c in chapters) {
        if (positionMs >= c.startMs && positionMs < c.endMs) {
          currentId = c.id;
          break;
        }
      }
    }

    final cover = BookCover(
      key: libraryBookCoverKey,
      title: book.title,
      imageBytes: bytes,
      size: stacked ? _coverSizeStacked : _coverSize,
    );
    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          container: true,
          child: Text(book.title, style: theme.textTheme.headlineSmall),
        ),
        Semantics(
          container: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (author != null && author.isNotEmpty)
                Text(author, style: theme.textTheme.bodyLarge),
              if (totalMs > 0)
                Semantics(
                  label: SearchScreenText.durationSpoken(seconds),
                  excludeSemantics: true,
                  child: Text(
                    SearchScreenText.duration(seconds),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              Text(progressText, style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
      ],
    );

    final playLabel = inProgress
        ? LibraryBookText.resume
        : LibraryBookText.play;
    final play = _Button(
      key: libraryBookPlayKey,
      label: playLabel,
      spoken: LibraryBookText.spoken(playLabel, book.title),
      onPressed: () =>
          unawaited(openBook(context, ref, book, resume: inProgress)),
    );
    final finishLabel = finished
        ? LibraryBookText.markUnfinished
        : LibraryBookText.markFinished;

    return Column(
      children: [
        Expanded(
          child: ValueListenableBuilder<bool>(
            valueListenable: _stuck,
            // While the bar below shows, it is what the mini player covers.
            builder: (context, stuck, child) => MediaQuery.removePadding(
              context: context,
              removeBottom: stuck,
              child: child!,
            ),
            child: CoveredScrollView(
              key: _viewKey,
              controller: _scroll,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    _sidePad,
                    _sidePad,
                    _sidePad,
                    0,
                  ),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      const _Back(),
                      if (stacked)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [cover, const SizedBox(height: 12), texts],
                        )
                      else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            cover,
                            const SizedBox(width: 16),
                            Expanded(child: texts),
                          ],
                        ),
                      const SizedBox(height: 16),
                      if (fileState != null)
                        _Message(fileState, key: libraryBookFileStateKey),
                      if (askAboutCopies)
                        _Message(
                          CopiesText.bookNotice(copies.copies.length),
                          key: libraryBookCopiesNoticeKey,
                        ),
                      // Kept after "Keep both", for a change of mind.
                      if (copies != null)
                        _Button(
                          key: libraryBookChooseCopyKey,
                          label: CopiesText.action,
                          spoken: CopiesText.actionSpoken(book.title),
                          filled: false,
                          onPressed: () =>
                              unawaited(chooseCopy(context, ref, book, copies)),
                        ),
                      const SizedBox(height: 8),
                    ]),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: _sidePad),
                  sliver: SliverToBoxAdapter(
                    child: ValueListenableBuilder<bool>(
                      valueListenable: _stuck,
                      builder: (context, stuck, _) => KeyedSubtree(
                        key: _slotKey,
                        child: stuck
                            ? SizedBox(height: _slotHeight ?? _minTarget)
                            : play,
                      ),
                    ),
                  ),
                ),
                if (widget.slot case final slot?)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      _sidePad,
                      8,
                      _sidePad,
                      0,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: KeyedSubtree(key: libraryBookSlotKey, child: slot),
                    ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: _sidePad),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      BookDetailsSection(bookId: book.id),
                      const SizedBox(height: 8),
                      _Button(
                        key: libraryBookEditKey,
                        label: LibraryBookText.editDetails,
                        spoken: LibraryBookText.spoken(
                          LibraryBookText.editDetails,
                          book.title,
                        ),
                        filled: false,
                        onPressed: () =>
                            unawaited(showEditItemScreen(context, book)),
                      ),
                      _Button(
                        key: libraryBookFindDetailsKey,
                        label: DetailsSearchText.action,
                        spoken: '${DetailsSearchText.action} of ${book.title}',
                        filled: false,
                        onPressed: () => unawaited(
                          findMissingDetails(context, Future.value([book.id])),
                        ),
                      ),
                      _Button(
                        key: libraryBookFinishKey,
                        label: finishLabel,
                        spoken: LibraryBookText.spoken(finishLabel, book.title),
                        filled: false,
                        onPressed: () => unawaited(
                          changeProgress(
                            context,
                            ref,
                            book,
                            finished
                                ? ProgressChange.markUnfinished
                                : ProgressChange.markFinished,
                          ),
                        ),
                      ),
                      _Button(
                        key: libraryBookResetKey,
                        label: LibraryBookText.resetProgress,
                        spoken: LibraryBookText.spoken(
                          LibraryBookText.resetProgress,
                          book.title,
                        ),
                        filled: false,
                        onPressed: () => unawaited(
                          confirmAndResetProgress(context, ref, book),
                        ),
                      ),
                      if (missing)
                        _Button(
                          key: libraryBookLocateKey,
                          label: LibraryBookText.findFile,
                          spoken: LibraryBookText.spoken(
                            LibraryBookText.findFile,
                            book.title,
                          ),
                          filled: false,
                          onPressed: () =>
                              unawaited(locateMissingFiles(context, ref, book)),
                        ),
                      _Button(
                        key: libraryBookDeleteKey,
                        label: missing
                            ? LibraryBookText.remove
                            : LibraryBookText.delete,
                        spoken: missing
                            ? 'Remove ${book.title} from library'
                            : LibraryBookText.spoken(
                                LibraryBookText.delete,
                                book.title,
                              ),
                        filled: false,
                        onPressed: () =>
                            unawaited(confirmAndDelete(context, ref, book)),
                      ),
                    ]),
                  ),
                ),
                if (chapters.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      _sidePad,
                      16,
                      _sidePad,
                      24,
                    ),
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        SliverToBoxAdapter(
                          child: Semantics(
                            header: true,
                            container: true,
                            child: Text(
                              LibraryBookText.chaptersTitle(chapters.length),
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                        ),
                        SliverList.builder(
                          itemCount: chapters.length,
                          itemBuilder: (context, i) => _ChapterRow(
                            chapter: chapters[i],
                            number: i + 1,
                            current: chapters[i].id == currentId,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: _stuck,
          builder: (context, stuck, _) => stuck
              ? Material(
                  color: theme.scaffoldBackgroundColor,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Divider(height: 1, thickness: 1),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: _sidePad,
                        ),
                        child: play,
                      ),
                      SizedBox(height: _covered),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _ChapterRow extends StatelessWidget {
  const _ChapterRow({
    required this.chapter,
    required this.number,
    required this.current,
  });

  final BookChapter chapter;
  final int number;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final seconds = ((chapter.endMs - chapter.startMs) / 1000).round();
    final style = current
        ? theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold)
        : theme.textTheme.bodyMedium;
    return Semantics(
      container: true,
      label: LibraryBookText.chapterSpoken(
        number,
        chapter.title,
        seconds > 0 ? SearchScreenText.durationSpoken(seconds) : null,
        current: current,
      ),
      excludeSemantics: true,
      child: Padding(
        key: current ? libraryBookCurrentChapterKey : null,
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          [
            if (current) '${LibraryBookText.current}: ',
            chapter.title,
            if (seconds > 0) ', ${SearchScreenText.duration(seconds)}',
          ].join(),
          style: style,
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Row(
    key: libraryBookLoadingKey,
    children: [
      ExcludeSemantics(
        child: SizedBox.square(
          dimension: 24,
          // A fixed value: an animated indicator would hang pumpAndSettle.
          child: CircularProgressIndicator(value: 0.3, strokeWidth: 3),
        ),
      ),
      SizedBox(width: 12),
      Expanded(child: Text(LibraryBookText.loading)),
    ],
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
  );
}

class _Button extends StatelessWidget {
  const _Button({
    required this.label,
    required this.onPressed,
    this.spoken,
    this.filled = true,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final String? spoken;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    const style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(_minTarget, _minTarget)),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      ),
    );
    final button = filled
        ? FilledButton(onPressed: onPressed, style: style, child: Text(label))
        : TextButton(onPressed: onPressed, style: style, child: Text(label));
    final labelled = spoken == null
        ? button
        : Semantics(
            button: true,
            enabled: onPressed != null,
            label: spoken,
            excludeSemantics: true,
            onTap: onPressed,
            child: button,
          );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: filled
            ? SizedBox(width: double.infinity, child: labelled)
            : labelled,
      ),
    );
  }
}

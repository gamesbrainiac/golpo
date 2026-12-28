import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/audio_output/cast_notice.dart';
import 'package:golpo/features/audio_output/cast_session_providers.dart';
import 'package:golpo/features/audio_output/output_presentation.dart';
import 'package:golpo/features/audio_output/output_route_providers.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';
import 'package:golpo/features/player/chapter_list_sheet.dart';
import 'package:golpo/features/player/download_handover_providers.dart';
import 'package:golpo/features/player/download_wait_notice.dart';
import 'package:golpo/features/player/playback_error_text.dart';
import 'package:golpo/features/player/playback_settings_controller.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo/features/player/queue_sheet.dart';
import 'package:golpo/features/player/sleep_timer_providers.dart';
import 'package:golpo/features/player/sleep_timer_sheet.dart';
import 'package:golpo/features/player/sleep_timer_text.dart';
import 'package:golpo/features/player/speed_sheet.dart';
import 'package:golpo/features/player/text/companion_link_watcher.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo/shell/shell_layout.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Path of the full-screen player route (a modal route above the tab shell).
const String playerRoutePath = '/player';

/// Name of the full-screen player route.
const String playerRouteName = 'player';

/// Keys of the player's parts, for tests.
const playerCoverKey = ValueKey('player-cover');
const playerTitleKey = ValueKey('player-title');
const playerAuthorKey = ValueKey('player-author');
const playerChapterButtonKey = ValueKey('player-chapter-button');
const playerCloseKey = ValueKey('player-close');
const playerPreviousChapterKey = ValueKey('player-previous-chapter');
const playerSkipBackKey = ValueKey('player-skip-back');
const playerPlayPauseKey = ValueKey('player-play-pause');
const playerSkipForwardKey = ValueKey('player-skip-forward');
const playerNextChapterKey = ValueKey('player-next-chapter');
const playerSpeedKey = ValueKey('player-speed');
const playerSleepTimerKey = ValueKey('player-sleep-timer');
const playerBookmarksKey = ValueKey('player-bookmarks');
const playerOutputKey = ValueKey('player-output');
const playerQueueKey = ValueKey('player-queue');
const playerErrorKey = ValueKey('player-error');
const playerErrorMessageKey = ValueKey('player-error-message');
const playerRetryKey = ValueKey('player-retry');
const playerSkipFileKey = ValueKey('player-skip-file');

/// The cover image of the book at the absolute [location], or null.
final playerCoverBytesProvider = FutureProvider.autoDispose
    .family<Uint8List?, String>((ref, location) {
      return ref.watch(coverFileReaderProvider)(location);
    });

/// Widest the player's content gets in portrait (a tablet held upright).
const double _portraitMaxContentWidth = 560;

/// Biggest cover edge: phones in portrait, wider portrait windows, landscape.
const double _phoneCoverMax = 320;
const double _portraitTabletCoverMax = 400;
const double _landscapeCoverMax = 440;

/// Widest the controls column gets in landscape, so the controls do not
/// stretch across a 1280 point window.
const double _landscapeControlsMaxWidth = 520;

/// Width from which a portrait window gets the bigger cover.
const double _tabletCoverWidth = 600;

/// Smallest cover in portrait: below it the body scrolls instead of shrinking
/// the cover further.
const double _minCover = 96;

/// Windows narrower than this (a 320 point phone) use tighter gutters and
/// smaller transport controls.
const double _compactWidth = 360;

/// Portrait bodies shorter than this (a 568 point phone) use tighter gaps.
const double _compactHeight = 640;

/// Text scale from which titles may wrap to more lines and the four controls
/// are measured for a two by two grid.
const double _largeTextScale = 1.3;

/// The biggest text scale of the number inside a skip icon: the number sits
/// in a fixed glyph and the button has a spoken label, so it is the one text
/// that does not follow the system size beyond this.
const double _skipNumberMaxScale = 1.3;

/// The full-screen player: close control, cover, title, author, chapter
/// button, the scrubber, transport controls and the row of four controls.
///
/// The parts are sections that two arrangements place: portrait (a centred
/// column, at most [_portraitMaxContentWidth] wide) and landscape (cover on
/// the left, titles and every control on the right in a column of at most
/// [_landscapeControlsMaxWidth], scrolling when the window is short). The
/// arrangement follows the window size ([ShellLayout.isLandscape]). Every
/// section keeps a global key, so turning the device moves the same widgets and
/// their state (an unfinished scrubber drag, for example) with them.
///
/// The four controls open sheets that later tasks build (speed picker
/// PLY-305, sleep timer, bookmarks, output picker PLY-703). Until then each
/// calls its callback, which defaults to doing nothing; the controls are
/// visible and enabled.
class FullScreenPlayer extends ConsumerWidget {
  const FullScreenPlayer({
    super.key,
    this.onOpenChapters,
    this.onOpenSpeed,
    this.onOpenSleepTimer,
    this.onOpenBookmarks,
    this.onOpenOutput,
    this.onOpenQueue,
  });

  /// Opens the chapter list; the default shows the chapter list sheet.
  final VoidCallback? onOpenChapters;

  /// Opens the speed picker (PLY-305).
  final VoidCallback? onOpenSpeed;

  /// Opens the sleep timer sheet.
  final VoidCallback? onOpenSleepTimer;

  /// Opens the bookmarks sheet.
  final VoidCallback? onOpenBookmarks;

  /// Opens the "Play on" output picker.
  final VoidCallback? onOpenOutput;

  /// Opens the queue sheet (where "Add this book to the queue" is).
  final VoidCallback? onOpenQueue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    final state = ref.watch(playbackStateProvider).value;
    final engine = ref.watch(playbackEngineProvider).value;
    final landscape = ShellLayout.isLandscape(MediaQuery.sizeOf(context));
    final close = Padding(
      padding: const EdgeInsets.all(GolpoSpacing.md),
      child: _IconTap(
        buttonKey: playerCloseKey,
        icon: Icons.keyboard_arrow_down,
        label: 'Close player',
        onPressed: () {
          if (context.canPop()) context.pop();
        },
      ),
    );
    final bookId = state?.bookId;
    var showText = false;
    Widget header = close;
    if (bookId != null) {
      // Keeps the remembered tab honest while this book's player is open.
      ref.watch(companionLinkWatcherProvider(bookId));
      final tab = ref.watch(effectivePlayerTabProvider(bookId));
      showText = tab == PlayerTab.text;
      final hasText = ref.watch(textSwitchVisibleProvider(bookId));
      header = SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            close,
            if (hasText)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: GolpoSpacing.md),
                child: PlayerTabSwitch(
                  selected: tab,
                  onSelect: (next) {
                    if (next == tab) return;
                    announceToScreenReader(context, tabAnnouncement(next));
                    unawaited(
                      ref
                          .read(playerTabControllerProvider)
                          .select(bookId, next),
                    );
                  },
                ),
              ),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: GolpoSpacing.md),
              child: _IconTap(
                buttonKey: playerQueueKey,
                icon: Icons.queue_music,
                label: 'Queue',
                onPressed:
                    onOpenQueue ?? () => unawaited(showQueueSheet(context)),
              ),
            ),
          ],
        ),
      );
      // With Text showing the text owns every vertical drag: dismissal binds
      // to the header only.
      header = _SwipeDownToClose(
        enabled: showText,
        opaque: true,
        child: header,
      );
    }
    return _SwipeDownToClose(
      enabled: !showText,
      child: Scaffold(
        backgroundColor: palette.ground,
        body: SafeArea(
          child: (state == null || engine == null || state.bookId == null)
              ? Column(
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: close,
                    ),
                    const Expanded(child: SizedBox.shrink()),
                  ],
                )
              : _PlayerBody(
                  state: state,
                  engine: engine,
                  landscape: landscape,
                  close: header,
                  showText: showText,
                  onOpenChapters: onOpenChapters,
                  onOpenSpeed: onOpenSpeed,
                  onOpenSleepTimer: onOpenSleepTimer,
                  onOpenBookmarks: onOpenBookmarks,
                  onOpenOutput: onOpenOutput,
                ),
        ),
      ),
    );
  }
}

class _PlayerBody extends ConsumerStatefulWidget {
  const _PlayerBody({
    required this.state,
    required this.engine,
    required this.landscape,
    required this.close,
    required this.showText,
    required this.onOpenChapters,
    required this.onOpenSpeed,
    required this.onOpenSleepTimer,
    required this.onOpenBookmarks,
    required this.onOpenOutput,
  });

  final PlaybackState state;
  final PlaybackEngine engine;
  final bool landscape;
  final Widget close;
  final bool showText;
  final VoidCallback? onOpenChapters;
  final VoidCallback? onOpenSpeed;
  final VoidCallback? onOpenSleepTimer;
  final VoidCallback? onOpenBookmarks;
  final VoidCallback? onOpenOutput;

  @override
  ConsumerState<_PlayerBody> createState() => _PlayerBodyState();
}

class _PlayerBodyState extends ConsumerState<_PlayerBody> {
  // One key per section: the arrangement may change (rotation) but a section
  // keeps its element and state.
  final _coverKey = GlobalKey(debugLabel: 'player cover section');
  // The cover area (cover and reader) is a section too: turning the device
  // moves the reader with its scroll position, loaded chapters, back stack and
  // follow state instead of opening the text again.
  final _slotKey = GlobalKey(debugLabel: 'player cover and text slot');
  final _titleAuthorKey = GlobalKey(debugLabel: 'player title and author');
  final _chapterKey = GlobalKey(debugLabel: 'player chapter button');
  final _scrubberKey = GlobalKey(debugLabel: 'player scrubber section');
  final _transportKey = GlobalKey(debugLabel: 'player transport section');
  final _controlsKey = GlobalKey(debugLabel: 'player controls section');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final state = widget.state;
    final engine = widget.engine;
    final landscape = widget.landscape;
    final book = state.book;
    final title = book?.title ?? state.error?.bookTitle ?? 'Loading…';
    final author = book?.author;
    final chapterTitle = state.chapterTitle;
    final location = book?.coverLocation;
    final coverBytes = location == null
        ? null
        : ref.watch(playerCoverBytesProvider(location)).value;
    final hasChapters = state.chapterCount > 1;
    final width = MediaQuery.sizeOf(context).width;
    final compactWidth = width < _compactWidth;
    final largeText =
        MediaQuery.textScalerOf(context).scale(10) / 10 > _largeTextScale;
    final coverMax = landscape
        ? _landscapeCoverMax
        : width >= _tabletCoverWidth
        ? _portraitTabletCoverMax
        : _phoneCoverMax;

    final cover = KeyedSubtree(
      key: _coverKey,
      child: _CoverSection(
        title: title,
        coverBytes: coverBytes,
        maxSide: coverMax,
      ),
    );
    // The cover area: the cover, or the reader of the book (task 2.15).
    Widget slot() => PlayerCoverTextSlot(
      key: _slotKey,
      bookId: state.bookId!,
      showText: widget.showText,
      cover: Center(child: cover),
      hiddenReaderWidth: landscape
          ? null
          : math.min(
              _portraitMaxContentWidth,
              width -
                  2 *
                      (compactWidth
                          ? GolpoSpacing.xxl
                          : GolpoSpacing.screenPadding),
            ),
    );
    // Portrait with Text on: the reader takes the title and author's area and
    // they are neither painted, hit nor read (task 2.29). Landscape keeps them.
    final hideTitles = widget.showText && !landscape;
    final fade = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : playerTabFade;
    final titleAuthor = KeyedSubtree(
      key: _titleAuthorKey,
      child: ExcludeSemantics(
        excluding: hideTitles,
        child: IgnorePointer(
          ignoring: hideTitles,
          child: AnimatedOpacity(
            opacity: hideTitles ? 0 : 1,
            duration: fade,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    key: playerTitleKey,
                    textAlign: TextAlign.center,
                    maxLines: largeText ? 4 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
                if (author != null && author.isNotEmpty) ...[
                  const SizedBox(height: GolpoSpacing.xs),
                  Text(
                    author,
                    key: playerAuthorKey,
                    textAlign: TextAlign.center,
                    maxLines: largeText ? 3 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    // The chapter button stays where it is in Text too: it is the only way to
    // the audio chapter list (the reader's Contents lists the text's chapters).
    final chapter = chapterTitle == null
        ? null
        : KeyedSubtree(
            key: _chapterKey,
            child: _ChapterButton(
              title: chapterTitle,
              position: (state.chapterIndex ?? 0) + 1,
              count: state.chapterCount,
              onPressed:
                  widget.onOpenChapters ??
                  () => unawaited(showChapterListSheet(context)),
            ),
          );
    final titles = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        titleAuthor,
        if (chapter != null) ...[
          const SizedBox(height: GolpoSpacing.lg),
          chapter,
        ],
      ],
    );
    final scrubber = KeyedSubtree(
      key: _scrubberKey,
      child: PlayerScrubber(state: state, engine: engine),
    );
    final transport = KeyedSubtree(
      key: _transportKey,
      child: _Transport(
        state: state,
        engine: engine,
        hasChapters: hasChapters,
        chapterIndex: state.chapterIndex,
      ),
    );
    final controls = KeyedSubtree(
      key: _controlsKey,
      child: _ControlRow(
        speedLabel: PlaybackSpeed.of(state.speed).label,
        speedNote: ref.watch(speedNoteProvider),
        onOpenSpeed:
            widget.onOpenSpeed ?? () => unawaited(showSpeedSheet(context)),
        onOpenSleepTimer:
            widget.onOpenSleepTimer ??
            () => unawaited(showSleepTimerSheet(context)),
        onOpenBookmarks:
            widget.onOpenBookmarks ??
            () => unawaited(showBookmarkSheet(context)),
        onOpenOutput:
            widget.onOpenOutput ?? () => unawaited(showPlayOnPicker(context)),
      ),
    );
    final switchFailure = ref.watch(downloadSwitchFailureProvider).value;
    final castNotice = ref.watch(castNoticeProvider);
    final trouble = state.error != null
        ? _ErrorPanel(error: state.error!, engine: engine, title: title)
        : hasDownloadNotice(state, switchFailure: switchFailure)
        ? DownloadWaitNotice(
            state: state,
            engine: engine,
            switchFailure: switchFailure,
          )
        : null;
    final error = castNotice == null
        ? trouble
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CastNoticeLine(notice: castNotice),
              ?trouble,
            ],
          );

    if (landscape) {
      return _LandscapeArrangement(
        close: widget.close,
        slot: slot(),
        titles: titles,
        scrubber: scrubber,
        error: error,
        transport: transport,
        controls: controls,
      );
    }
    return Column(
      children: [
        Align(alignment: AlignmentDirectional.centerStart, child: widget.close),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final gap = box.maxHeight < _compactHeight
                  ? GolpoSpacing.lg
                  : GolpoSpacing.huge;
              return SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: compactWidth
                      ? GolpoSpacing.xxl
                      : GolpoSpacing.screenPadding,
                ),
                // Content shorter than the window (a tablet) sits in the
                // middle; content taller than it scrolls.
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: box.maxHeight,
                      maxWidth: _portraitMaxContentWidth,
                    ),
                    // The cover takes what the other parts leave, never
                    // less than [_minCover] (then the body scrolls).
                    child: _CoverAndRest(
                      cover: slot(),
                      titles: Padding(
                        padding: EdgeInsets.only(top: gap),
                        child: titleAuthor,
                      ),
                      slotTakesTitles: hideTitles,
                      maxCover: coverMax,
                      minCover: _minCover,
                      topGap: GolpoSpacing.md,
                      rest: Column(
                        children: [
                          if (chapter != null) ...[
                            const SizedBox(height: GolpoSpacing.lg),
                            chapter,
                          ],
                          SizedBox(height: gap),
                          scrubber,
                          if (error != null) ...[SizedBox(height: gap), error],
                          SizedBox(height: gap),
                          transport,
                          SizedBox(height: gap),
                          controls,
                          SizedBox(height: gap),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The portrait body: [cover] on top, then [titles] (title and author), then
/// [rest]. With [slotTakesTitles] (Text on) the first child is as wide as the
/// body and as tall as the cover square plus the titles' height, and paints
/// over them; nothing else
/// moves. The cover square's side is computed as if the titles were shown.
///  The cover is a
/// square as big as the room that [rest] leaves in the window (the minimum
/// height the parent asks for), between [minCover] and [maxCover] and no wider
/// than the body; when even [minCover] does not fit, the whole is taller than
/// the window and the scroll view around it scrolls. Content shorter than the
/// window is centred vertically.
class _CoverAndRest extends MultiChildRenderObjectWidget {
  _CoverAndRest({
    required Widget cover,
    required Widget titles,
    required Widget rest,
    required this.slotTakesTitles,
    required this.maxCover,
    required this.minCover,
    required this.topGap,
  }) : super(children: [cover, titles, rest]);

  final bool slotTakesTitles;

  final double maxCover;
  final double minCover;
  final double topGap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCoverAndRest(maxCover, minCover, topGap, slotTakesTitles);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderCoverAndRest renderObject,
  ) {
    renderObject
      ..maxCover = maxCover
      ..minCover = minCover
      ..topGap = topGap
      ..slotTakesTitles = slotTakesTitles;
  }
}

class _CoverParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderCoverAndRest extends RenderBox
    with
        ContainerRenderObjectMixin<
          RenderBox,
          ContainerBoxParentData<RenderBox>
        >,
        RenderBoxContainerDefaultsMixin<
          RenderBox,
          ContainerBoxParentData<RenderBox>
        > {
  _RenderCoverAndRest(
    this._maxCover,
    this._minCover,
    this._topGap,
    this._slotTakesTitles,
  );

  bool _slotTakesTitles;

  set slotTakesTitles(bool value) {
    if (value == _slotTakesTitles) return;
    _slotTakesTitles = value;
    markNeedsLayout();
  }

  double _maxCover;
  double _minCover;
  double _topGap;

  set maxCover(double value) {
    if (value == _maxCover) return;
    _maxCover = value;
    markNeedsLayout();
  }

  set minCover(double value) {
    if (value == _minCover) return;
    _minCover = value;
    markNeedsLayout();
  }

  set topGap(double value) {
    if (value == _topGap) return;
    _topGap = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _CoverParentData) {
      child.parentData = _CoverParentData();
    }
  }

  RenderBox get _cover => firstChild!;
  RenderBox get _titles => childAfter(firstChild!)!;
  RenderBox get _rest => childAfter(_titles)!;

  /// The cover side and the whole height, given the heights of the titles and
  /// the rest (both shown in the plan, whatever the slot covers).
  (double, double) _plan(BoxConstraints constraints, double belowHeight) {
    final width = constraints.maxWidth;
    final upper = math.max(0.0, math.min(_maxCover, width));
    final lower = math.min(_minCover, upper);
    final room = constraints.minHeight - belowHeight - _topGap;
    final side = room.clamp(lower, upper);
    final total = _topGap + side + belowHeight;
    return (side, math.max(total, constraints.minHeight));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final tight = BoxConstraints.tightFor(width: constraints.maxWidth);
    final below =
        _titles.getDryLayout(tight).height + _rest.getDryLayout(tight).height;
    final (_, height) = _plan(constraints, below);
    return constraints.constrain(Size(constraints.maxWidth, height));
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final tight = BoxConstraints.tightFor(width: width);
    _titles.layout(tight, parentUsesSize: true);
    _rest.layout(tight, parentUsesSize: true);
    final titlesHeight = _titles.size.height;
    final below = titlesHeight + _rest.size.height;
    final (side, height) = _plan(constraints, below);
    final slotHeight = _slotTakesTitles ? side + titlesHeight : side;
    // Text: the reader takes the whole content width (and the cover's top
    // down to the titles' bottom); Cover: the square, as before.
    final slotWidth = _slotTakesTitles ? width : side;
    _cover.layout(BoxConstraints.tight(Size(slotWidth, slotHeight)));
    size = constraints.constrain(Size(width, height));
    final extra = height - (_topGap + side + below);
    final top = (extra / 2).roundToDouble() + _topGap;
    (_cover.parentData! as _CoverParentData).offset = Offset(
      (width - slotWidth) / 2,
      top,
    );
    (_titles.parentData! as _CoverParentData).offset = Offset(0, top + side);
    (_rest.parentData! as _CoverParentData).offset = Offset(
      0,
      top + side + titlesHeight,
    );
  }

  // The titles paint first so the reader covers them while it fades in.
  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in [_titles, _cover, _rest]) {
      context.paintChild(
        child,
        (child.parentData! as _CoverParentData).offset + offset,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// The cover, square, no bigger than [maxSide] and no bigger than the room
/// it is given (both ways when the height is bounded, as in landscape).
class _CoverSection extends StatelessWidget {
  const _CoverSection({
    required this.title,
    required this.coverBytes,
    required this.maxSide,
  });

  final String title;
  final Uint8List? coverBytes;
  final double maxSide;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        var room = box.maxWidth;
        if (box.maxHeight.isFinite && box.maxHeight < room) {
          room = box.maxHeight;
        }
        final side = room.clamp(0.0, maxSide);
        // Decorative: the title right after it already names the book.
        return ExcludeSemantics(
          child: SizedBox(
            key: playerCoverKey,
            width: side,
            height: side,
            child: BookCover(title: title, imageBytes: coverBytes, size: side),
          ),
        );
      },
    );
  }
}

/// Landscape: the close control and the cover on the left (the slot a later
/// companion-text pane may take over), titles, scrubber, transport and the
/// four-control row on the right. The right column is at most
/// [_landscapeControlsMaxWidth] wide, centred, and scrolls when the window is
/// too short for it; the close control sits in the left pane, so it stays
/// reachable then.
class _LandscapeArrangement extends StatelessWidget {
  const _LandscapeArrangement({
    required this.close,
    required this.slot,
    required this.titles,
    required this.scrubber,
    required this.error,
    required this.transport,
    required this.controls,
  });

  final Widget close;
  final Widget slot;
  final Widget titles;
  final Widget scrubber;
  final Widget? error;
  final Widget transport;
  final Widget controls;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            children: [
              Align(alignment: AlignmentDirectional.centerStart, child: close),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    GolpoSpacing.screenPadding,
                    0,
                    GolpoSpacing.screenPadding,
                    GolpoSpacing.screenPadding,
                  ),
                  child: slot,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: GolpoSpacing.screenPadding,
                vertical: GolpoSpacing.xxl,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: math.max(0, box.maxHeight - 2 * GolpoSpacing.xxl),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: _landscapeControlsMaxWidth,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(child: titles),
                        const SizedBox(height: GolpoSpacing.huge),
                        scrubber,
                        if (error != null) ...[
                          const SizedBox(height: GolpoSpacing.xxl),
                          error!,
                        ],
                        const SizedBox(height: GolpoSpacing.huge),
                        transport,
                        const SizedBox(height: GolpoSpacing.huge),
                        controls,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ChapterButton extends StatelessWidget {
  const _ChapterButton({
    required this.title,
    required this.position,
    required this.count,
    required this.onPressed,
  });

  final String title;
  final int position;
  final int count;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Semantics(
      button: true,
      label: 'Chapter $position of $count, $title',
      hint: 'Opens the chapter list',
      onTap: onPressed,
      excludeSemantics: true,
      child: Material(
        color: palette.raised,
        shape: const StadiumBorder(),
        child: InkWell(
          key: playerChapterButtonKey,
          customBorder: const StadiumBorder(),
          onTap: onPressed ?? () {},
          child: ConstrainedBox(
            // 48 points, the Android guideline, not just the 44 of the spec.
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: GolpoSpacing.xxl),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: GolpoSpacing.md,
                      ),
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                  ),
                  const SizedBox(width: GolpoSpacing.md),
                  Icon(Icons.expand_more, size: 20, color: palette.muted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Transport extends ConsumerWidget {
  const _Transport({
    required this.state,
    required this.engine,
    required this.hasChapters,
    required this.chapterIndex,
  });

  final PlaybackState state;
  final PlaybackEngine engine;
  final bool hasChapters;
  final int? chapterIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Rebuilds when an interval is changed in the playback settings.
    ref.watch(playbackSettingsChangesProvider);
    return LayoutBuilder(
      builder: (context, box) => _row(context, box.maxWidth),
    );
  }

  Widget _row(BuildContext context, double width) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    final back = engine.skipBackInterval.inSeconds;
    final forward = engine.skipForwardInterval.inSeconds;
    final playing = state.isPlaying;
    final hasNext = hasChapters && (chapterIndex ?? 0) < state.chapterCount - 1;
    // Five controls in a column that may be under 300 points (a 320 point
    // phone, or the right half of a short landscape window). Three tiers: 300 points for the normal sizes, 248 for the compact ones
    // and 232 for the smallest, which keep every target at 44 points.
    // A fourth tier (a short landscape phone with display cutouts leaves the
    // controls column about 233 points) shrinks play and pause to 48.
    final tier = width >= 300 ? 0 : (width >= 248 ? 1 : (width >= 240 ? 2 : 3));
    final primary = const [GolpoSizes.primaryControl, 64.0, 56.0, 48.0][tier];
    final secondary = const [
      GolpoSizes.secondaryControl,
      48.0,
      44.0,
      44.0,
    ][tier];
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _IconTap(
          buttonKey: playerPreviousChapterKey,
          compact: tier > 0,
          icon: Icons.skip_previous,
          label: 'Previous chapter',
          onPressed: hasChapters
              ? () => unawaited(
                  jumpAndAnnounce(context, engine, engine.previousChapter),
                )
              : null,
        ),
        _SkipButton(
          buttonKey: playerSkipBackKey,
          size: secondary,
          seconds: back,
          forward: false,
          label: 'Skip back $back seconds',
          onPressed: () => unawaited(engine.skipBack()),
        ),
        Tooltip(
          message: playing ? 'Pause' : 'Play',
          excludeFromSemantics: true,
          child: Semantics(
            button: true,
            label: playing ? 'Pause' : 'Play',
            onTap: () => unawaited(playing ? engine.pause() : engine.play()),
            excludeSemantics: true,
            child: Material(
              color: palette.accent,
              shape: const CircleBorder(),
              child: InkWell(
                key: playerPlayPauseKey,
                customBorder: const CircleBorder(),
                onTap: () =>
                    unawaited(playing ? engine.pause() : engine.play()),
                child: SizedBox.square(
                  dimension: primary,
                  child: Icon(
                    playing ? Icons.pause : Icons.play_arrow,
                    size: 40,
                    color: palette.onAccent,
                  ),
                ),
              ),
            ),
          ),
        ),
        _SkipButton(
          buttonKey: playerSkipForwardKey,
          size: secondary,
          seconds: forward,
          forward: true,
          label: 'Skip forward $forward seconds',
          onPressed: () => unawaited(engine.skipForward()),
        ),
        _IconTap(
          buttonKey: playerNextChapterKey,
          compact: tier > 0,
          icon: Icons.skip_next,
          label: 'Next chapter',
          onPressed: hasNext
              ? () => unawaited(
                  jumpAndAnnounce(context, engine, engine.nextChapter),
                )
              : null,
        ),
      ],
    );
  }
}

/// A skip button: a circular arrow with the interval in seconds in it.
class _SkipButton extends StatelessWidget {
  const _SkipButton({
    required this.buttonKey,
    required this.size,
    required this.seconds,
    required this.forward,
    required this.label,
    required this.onPressed,
  });

  /// The key of the button's semantics, so a finder by key lands on the node
  /// that is read.
  final Key buttonKey;
  final double size;
  final int seconds;
  final bool forward;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        key: buttonKey,
        button: true,
        label: label,
        onTap: onPressed,
        excludeSemantics: true,
        child: InkResponse(
          onTap: onPressed,
          radius: size / 2,
          child: SizedBox.square(
            dimension: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Transform.flip(
                  flipX: forward,
                  child: Icon(
                    Icons.replay,
                    size: size - 8,
                    color: palette.text,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: GolpoSpacing.xs),
                  // The number sits inside a fixed-size glyph; it follows
                  // the system text size up to [_skipNumberMaxScale] so
                  // three digits stay inside the arrow. The button has a
                  // spoken label with the interval.
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: _skipNumberMaxScale,
                    child: Text(
                      '$seconds',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: palette.text,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The four-control row: speed, sleep timer, bookmarks and output.
class _ControlRow extends ConsumerWidget {
  const _ControlRow({
    required this.speedLabel,
    required this.speedNote,
    required this.onOpenSpeed,
    required this.onOpenSleepTimer,
    required this.onOpenBookmarks,
    required this.onOpenOutput,
  });

  final String speedLabel;

  /// Why the speed is not the chosen one, or null.
  final String? speedNote;
  final VoidCallback? onOpenSpeed;
  final VoidCallback? onOpenSleepTimer;
  final VoidCallback? onOpenBookmarks;
  final VoidCallback? onOpenOutput;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final route = outputRouteOrDefault(ref.watch(outputRouteProvider));
    final outputName = outputText(route);
    final controls = [
      _LabelledControl(
        buttonKey: playerSpeedKey,
        icon: Icons.speed,
        text: speedLabel,
        note: speedNote,
        label: [
          'Speed, ${speedLabel.replaceAll('×', '')} times',
          ?speedNote,
        ].join(', '),
        onPressed: onOpenSpeed,
      ),
      _SleepControl(onPressed: onOpenSleepTimer),
      _LabelledControl(
        buttonKey: playerBookmarksKey,
        icon: Icons.bookmark_border,
        text: 'Bookmarks',
        label: 'Bookmarks',
        onPressed: onOpenBookmarks,
      ),
      _LabelledControl(
        buttonKey: playerOutputKey,
        icon: outputIcon(route),
        text: outputName,
        label: outputLabel(route),
        hint: outputControlHint,
        onPressed: onOpenOutput,
      ),
    ];
    final sleepRunning = ref.watch(
      sleepTimerStateProvider.select((v) => v.value?.isRunning ?? false),
    );
    // The countdown is the widest the sleep text gets (h:mm:ss).
    final texts = [
      speedLabel,
      sleepRunning ? '0:00:00' : sleepControlIdleText,
      'Bookmarks',
      outputName,
    ];
    final style = Theme.of(context).textTheme.labelSmall;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        // Four across when every label fits its quarter on one line;
        // otherwise two by two, where the labels may wrap to two lines.
        var widest = 0.0;
        for (final text in texts) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: style),
            textScaler: scaler,
            textDirection: direction,
            maxLines: 1,
          )..layout();
          widest = math.max(widest, painter.width);
          painter.dispose();
        }
        final fits = widest + 2 * GolpoSpacing.xs <= box.maxWidth / 4;
        if (fits) {
          return Row(children: [for (final c in controls) Expanded(child: c)]);
        }
        return Column(
          children: [
            Row(
              children: [for (final c in controls.take(2)) Expanded(child: c)],
            ),
            Row(
              children: [for (final c in controls.skip(2)) Expanded(child: c)],
            ),
          ],
        );
      },
    );
  }
}

/// The sleep timer control: "Sleep" until a timer runs, then the time left.
/// Only this widget follows the timer's per-second state, so the rest of the
/// screen does not rebuild each second.
class _SleepControl extends ConsumerWidget {
  const _SleepControl({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(sleepTimerStateProvider).value;
    return _LabelledControl(
      buttonKey: playerSleepTimerKey,
      icon: Icons.bedtime_outlined,
      text: state == null ? sleepControlIdleText : sleepControlText(state),
      label: state == null ? sleepControlIdleLabel : sleepControlLabel(state),
      onPressed: onPressed,
    );
  }
}

class _LabelledControl extends StatelessWidget {
  const _LabelledControl({
    required this.buttonKey,
    required this.icon,
    required this.text,
    required this.label,
    required this.onPressed,
    this.hint,
    this.note,
  });

  /// A second text under [text]; [label] must say it too.
  final String? note;

  /// What the control does, read after the label and in the tooltip.
  final String? hint;

  /// The key of the button's semantics, so a finder by key lands on the node
  /// that is read.
  final Key buttonKey;
  final IconData icon;
  final String text;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Tooltip(
      message: hint == null ? label : '$label. $hint',
      excludeFromSemantics: true,
      child: Semantics(
        key: buttonKey,
        button: true,
        label: label,
        hint: hint,
        onTap: onPressed ?? () {},
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(GolpoRadii.md),
          onTap: onPressed ?? () {},
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: GolpoSizes.minTapTarget,
              minWidth: GolpoSizes.minTapTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.md),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: palette.text),
                  const SizedBox(height: GolpoSpacing.xs),
                  Text(
                    text,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: palette.textSecondary,
                    ),
                  ),
                  if (note != null)
                    Text(
                      note!,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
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

/// The in-player error: the explanation, then the actions the engine offers
/// for this error (Retry, Skip file). The message is a live region, so a
/// screen reader announces it when it appears; the transport controls stay
/// where they are.
class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({
    required this.error,
    required this.engine,
    required this.title,
  });

  final PlaybackError error;
  final PlaybackEngine engine;
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final message = playbackErrorText(error);
    return DecoratedBox(
      key: playerErrorKey,
      decoration: BoxDecoration(
        color: palette.raised,
        borderRadius: BorderRadius.circular(GolpoRadii.card),
        border: Border.all(color: palette.danger),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GolpoSpacing.cardPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              liveRegion: true,
              container: true,
              label: '$title. $message',
              excludeSemantics: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline, color: palette.danger),
                  const SizedBox(width: GolpoSpacing.md),
                  Expanded(
                    child: Text(
                      message,
                      key: playerErrorMessageKey,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: palette.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (error.actions.isNotEmpty) ...[
              const SizedBox(height: GolpoSpacing.md),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: GolpoSpacing.md,
                children: [
                  for (final action in error.actions)
                    TextButton(
                      key: switch (action) {
                        PlaybackErrorAction.retry => playerRetryKey,
                        PlaybackErrorAction.skipFile => playerSkipFileKey,
                      },
                      style: TextButton.styleFrom(
                        minimumSize: const Size(
                          GolpoSizes.minTapTarget,
                          GolpoSizes.minTapTarget,
                        ),
                      ),
                      onPressed: () => unawaited(switch (action) {
                        PlaybackErrorAction.retry => engine.retry(),
                        PlaybackErrorAction.skipFile => engine.skipFile(),
                      }),
                      child: Text(switch (action) {
                        PlaybackErrorAction.retry => 'Retry',
                        PlaybackErrorAction.skipFile => 'Skip file',
                      }),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _IconTap extends StatelessWidget {
  const _IconTap({
    required this.buttonKey,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.compact = false,
  });

  /// The key of the button itself (not of this widget), so that a finder
  /// by key lands on the node a screen reader reads.
  final Key buttonKey;
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  /// A 44 point button (instead of 48) for tight rows.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    // The label is the icon's semantic label and the tooltip is for sighted
    // long-press and hover only, so there is one label and not two.
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: IconButton(
        key: buttonKey,
        icon: Icon(icon, semanticLabel: label),
        iconSize: compact ? 28 : 32,
        // The default tap target padding would make the button 48 points.
        // A disabled button is dimmed to the muted tone, which keeps 3:1 on
        // the ground in both themes (the theme's own 38 percent ink does not
        // in the light one).
        style: IconButton.styleFrom(
          disabledForegroundColor: palette.muted,
          tapTargetSize: compact ? MaterialTapTargetSize.shrinkWrap : null,
        ),
        onPressed: onPressed,
        constraints: const BoxConstraints(
          minWidth: GolpoSizes.minTapTarget,
          minHeight: GolpoSizes.minTapTarget,
        ),
      ),
    );
  }
}

/// Closes the player when the user flings downwards. A scrolling body keeps
/// its own vertical drag (the close control and the system back gesture
/// still close it there).
class _SwipeDownToClose extends StatelessWidget {
  const _SwipeDownToClose({
    required this.child,
    this.enabled = true,
    this.opaque = false,
  });

  final Widget child;

  /// Off while the text shows: the header carries its own detector then.
  final bool enabled;

  /// The whole area counts, not only its painted children (the header).
  final bool opaque;

  @override
  Widget build(BuildContext context) {
    // Always a GestureDetector (without handlers when off), so the subtree
    // below keeps its state when the text shows or hides.
    return GestureDetector(
      behavior: opaque ? HitTestBehavior.opaque : HitTestBehavior.deferToChild,
      onVerticalDragEnd: !enabled
          ? null
          : (details) {
              if ((details.primaryVelocity ?? 0) > 300 && context.canPop()) {
                context.pop();
              }
            },
      child: child,
    );
  }
}

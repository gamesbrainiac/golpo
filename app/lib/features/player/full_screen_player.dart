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
import 'package:golpo/features/player/frosted_panel.dart';
import 'package:golpo/features/player/playback_error_text.dart';
import 'package:golpo/features/player/playback_settings_controller.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo/features/player/queue_sheet.dart';
import 'package:golpo/features/player/recap/recap_availability.dart';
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

/// The panel with the controls over the text (Text on).
const playerTextPanelKey = ValueKey('player-text-panel');

/// The button of the slim panel that opens the controls it has no room for.
const playerMoreKey = ValueKey('player-more');

/// The cover image of the book at the absolute [location], or null.
final playerCoverBytesProvider = FutureProvider.autoDispose
    .family<Uint8List?, String>((ref, location) {
      return ref.watch(coverFileReaderProvider)(location);
    });

/// Widest the player's content gets in portrait (a tablet held upright), and
/// the two rows of the panel over the text in either orientation.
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

/// Play and pause on the panel over the text.
const double _panelPlaySize = 52;

/// Landscape windows lower than this (a phone on its side) have no room for
/// the two rows of the panel over the text: it is one slim row there.
const double _slimPanelBelowHeight = 480;

/// A window narrower than this has no room for the slim row either (a piece of
/// a split screen): the two rows stay and scroll.
const double _slimPanelMinWidth = 480;

/// Widest the slim row gets.
const double _slimPanelMaxWidth = 840;

/// Play and pause on the slim row.
const double _slimPlaySize = 48;

/// The most of the window's height the panel over the text takes before its
/// content scrolls: the text always keeps the rest.
const double _panelMaxShare = 0.5;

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
/// With Text or Recap on there is a third arrangement, the same in both
/// orientations:
/// the text reaches to the lower edge of the screen and the same controls, in a
/// compact form, lie over it on a [FrostedPanel]. In a low landscape window
/// (a phone on its side) they are one slim row there.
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
    var tab = PlayerTab.cover;
    Widget header = close;
    if (bookId != null) {
      // Keeps the remembered tab honest while this book's player is open.
      ref.watch(companionLinkWatcherProvider(bookId));
      final shown = tab = ref.watch(effectivePlayerTabProvider(bookId));
      header = _Header(
        close: close,
        queue: Padding(
          padding: const EdgeInsetsDirectional.only(end: GolpoSpacing.md),
          child: _IconTap(
            buttonKey: playerQueueKey,
            icon: Icons.queue_music,
            label: 'Queue',
            onPressed: onOpenQueue ?? () => unawaited(showQueueSheet(context)),
          ),
        ),
        tabs: [
          PlayerTab.cover,
          if (ref.watch(textSwitchVisibleProvider(bookId))) PlayerTab.text,
          if (ref.watch(recapAvailableProvider)) PlayerTab.recap,
        ],
        selected: shown,
        onSelect: (next) {
          if (next == shown) return;
          announceToScreenReader(context, tabAnnouncement(next));
          unawaited(ref.read(playerTabControllerProvider).select(bookId, next));
        },
      );
      // With Text or Recap showing it owns every vertical drag: dismissal
      // binds to the header only.
      header = _SwipeDownToClose(
        enabled: tab != PlayerTab.cover,
        opaque: true,
        child: header,
      );
    }
    return _SwipeDownToClose(
      enabled: tab == PlayerTab.cover,
      child: (state == null || engine == null || state.bookId == null)
          ? Scaffold(
              backgroundColor: palette.ground,
              body: SafeArea(
                child: Column(
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: close,
                    ),
                    const Expanded(child: SizedBox.shrink()),
                  ],
                ),
              ),
            )
          : _PlayerBody(
              state: state,
              engine: engine,
              landscape: landscape,
              close: header,
              tab: tab,
              onOpenChapters: onOpenChapters,
              onOpenSpeed: onOpenSpeed,
              onOpenSleepTimer: onOpenSleepTimer,
              onOpenBookmarks: onOpenBookmarks,
              onOpenOutput: onOpenOutput,
            ),
    );
  }
}

/// The close control, the switch when there is more than the cover, and the
/// queue. Three segments that do not fit between the two buttons move closer
/// together, and then to a row of their own, where a very large label is drawn
/// smaller to fit the window.
class _Header extends StatelessWidget {
  const _Header({
    required this.close,
    required this.queue,
    required this.tabs,
    required this.selected,
    required this.onSelect,
  });

  final Widget close;
  final Widget queue;
  final List<PlayerTab> tabs;
  final PlayerTab selected;
  final ValueChanged<PlayerTab> onSelect;

  /// The two buttons with the room around them, and beside the switch.
  static const double _buttons = 48 + 2 * GolpoSpacing.md + 48;
  static const double _besideSwitch = 2 * GolpoSpacing.md;

  PlayerTabSwitch _switch([
    double sidePadding = playerTabPadding,
    bool fillsWidth = false,
  ]) => PlayerTabSwitch(
    fillsWidth: fillsWidth,
    tabs: tabs,
    sidePadding: sidePadding,
    selected: selected,
    onSelect: onSelect,
  );

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: tabs.contains(PlayerTab.recap)
        ? LayoutBuilder(builder: _measured)
        : _row(_switch(), showSwitch: tabs.length > 1),
  );

  Widget _row(Widget tabSwitch, {bool showSwitch = true}) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      close,
      if (showSwitch)
        Padding(
          padding: const EdgeInsetsDirectional.only(end: GolpoSpacing.md),
          child: tabSwitch,
        ),
      queue,
    ],
  );

  Widget _measured(BuildContext context, BoxConstraints box) {
    final style = Theme.of(context).textTheme.labelLarge;
    var words = 0.0;
    for (final tab in tabs) {
      words += _textWidth(context, playerTabLabel(tab), style).ceilToDouble();
    }
    final room = box.maxWidth - _buttons - _besideSwitch;
    for (final padding in [playerTabPadding, playerTabTightPadding]) {
      if (words + 2 * padding * tabs.length <= room) {
        return _row(_switch(padding));
      }
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [close, queue],
        ),
        Padding(
          padding: const EdgeInsets.only(
            left: GolpoSpacing.md,
            right: GolpoSpacing.md,
            bottom: GolpoSpacing.md,
          ),
          child: _switch(
            playerTabTightPadding,
            words + 2 * playerTabTightPadding * tabs.length >
                box.maxWidth - 2 * GolpoSpacing.md,
          ),
        ),
      ],
    );
  }
}

class _PlayerBody extends ConsumerStatefulWidget {
  const _PlayerBody({
    required this.state,
    required this.engine,
    required this.landscape,
    required this.close,
    required this.tab,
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
  final PlayerTab tab;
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
    final width = MediaQuery.sizeOf(context).width;
    final compactWidth = width < _compactWidth;
    final largeText =
        MediaQuery.textScalerOf(context).scale(10) / 10 > _largeTextScale;
    final coverMax = landscape
        ? _landscapeCoverMax
        : width >= _tabletCoverWidth
        ? _portraitTabletCoverMax
        : _phoneCoverMax;
    // Text or Recap on: the controls lie over it on a panel.
    final overText = widget.tab != PlayerTab.cover;
    final slim =
        overText &&
        landscape &&
        width >= _slimPanelMinWidth &&
        MediaQuery.sizeOf(context).height < _slimPanelBelowHeight;
    final gutter = compactWidth ? GolpoSpacing.xxl : GolpoSpacing.screenPadding;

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
      showText: widget.tab == PlayerTab.text,
      showRecap: widget.tab == PlayerTab.recap,
      cover: Center(child: cover),
      hiddenReaderWidth: math.max(
        0,
        landscape
            ? width - MediaQuery.paddingOf(context).horizontal - 2 * gutter
            : math.min(_portraitMaxContentWidth, width - 2 * gutter),
      ),
    );
    final titleAuthor = KeyedSubtree(
      key: _titleAuthorKey,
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
    );
    // The chapter button is there in Text too: it is the only way to
    // the audio chapter list (the reader's Contents lists the text's chapters).
    final openChapters =
        widget.onOpenChapters ?? () => unawaited(showChapterListSheet(context));
    final chapterLabel =
        'Chapter ${(state.chapterIndex ?? 0) + 1} of ${state.chapterCount}, '
        '$chapterTitle';
    final chapter = chapterTitle == null
        ? null
        : KeyedSubtree(
            key: _chapterKey,
            child: _ChapterButton(
              title: chapterTitle,
              label: chapterLabel,
              compact: overText,
              onPressed: openChapters,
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
      // The bar moves with every position: it repaints alone.
      child: RepaintBoundary(
        child: PlayerScrubber(
          state: state,
          engine: engine,
          compact: overText,
          slim: slim,
        ),
      ),
    );
    final speedNote = ref.watch(speedNoteProvider);
    final tools = _Tools(
      chapterTitle: chapterTitle,
      chapterLabel: chapterLabel,
      onOpenChapters: openChapters,
      speedLabel: PlaybackSpeed.of(state.speed).label,
      speedNote: speedNote,
      onOpenSpeed:
          widget.onOpenSpeed ?? () => unawaited(showSpeedSheet(context)),
      onOpenSleepTimer:
          widget.onOpenSleepTimer ??
          () => unawaited(showSleepTimerSheet(context)),
      onOpenBookmarks:
          widget.onOpenBookmarks ?? () => unawaited(showBookmarkSheet(context)),
      onOpenOutput:
          widget.onOpenOutput ?? () => unawaited(showPlayOnPicker(context)),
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

    if (overText) {
      return Scaffold(
        backgroundColor: palette.ground,
        // The body goes on under the panel and is told the panel's height as
        // its bottom padding, in the same layout; snack bars show above it.
        extendBody: true,
        bottomNavigationBar: _TextPanel(
          key: playerTextPanelKey,
          state: state,
          engine: engine,
          chapter: chapter,
          scrubber: scrubber,
          error: error,
          tools: tools,
          slim: slim,
          sidePadding: compactWidth ? GolpoSpacing.xs : GolpoSpacing.lg,
        ),
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: widget.close,
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      // In landscape the reader is as wide as the window and
                      // centres its column in it.
                      constraints: BoxConstraints(
                        maxWidth: landscape
                            ? double.infinity
                            : _portraitMaxContentWidth,
                      ),
                      child: slot(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final transport = KeyedSubtree(
      key: _transportKey,
      child: _Transport(state: state, engine: engine),
    );
    final controls = KeyedSubtree(
      key: _controlsKey,
      child: _ControlRow(tools: tools),
    );
    return Scaffold(
      backgroundColor: palette.ground,
      body: SafeArea(
        child: landscape
            ? _LandscapeArrangement(
                close: widget.close,
                slot: slot(),
                titles: titles,
                scrubber: scrubber,
                error: error,
                transport: transport,
                controls: controls,
              )
            : Column(
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: widget.close,
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final gap = box.maxHeight < _compactHeight
                            ? GolpoSpacing.lg
                            : GolpoSpacing.huge;
                        return SingleChildScrollView(
                          padding: EdgeInsets.symmetric(horizontal: gutter),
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
                                maxCover: coverMax,
                                minCover: _minCover,
                                topGap: GolpoSpacing.md,
                                rest: Column(
                                  children: [
                                    SizedBox(height: gap),
                                    titleAuthor,
                                    if (chapter != null) ...[
                                      const SizedBox(height: GolpoSpacing.lg),
                                      chapter,
                                    ],
                                    SizedBox(height: gap),
                                    scrubber,
                                    if (error != null) ...[
                                      SizedBox(height: gap),
                                      error,
                                    ],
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
              ),
      ),
    );
  }
}

/// The portrait body under Cover: [cover] on top, then [rest]. The cover is a
/// square as big as the room that [rest] leaves in the window (the minimum
/// height the parent asks for), between [minCover] and [maxCover] and no wider
/// than the body; when even [minCover] does not fit, the whole is taller than
/// the window and the scroll view around it scrolls. Content shorter than the
/// window is centred vertically.
class _CoverAndRest extends MultiChildRenderObjectWidget {
  _CoverAndRest({
    required Widget cover,
    required Widget rest,
    required this.maxCover,
    required this.minCover,
    required this.topGap,
  }) : super(children: [cover, rest]);

  final double maxCover;
  final double minCover;
  final double topGap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCoverAndRest(maxCover, minCover, topGap);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderCoverAndRest renderObject,
  ) {
    renderObject
      ..maxCover = maxCover
      ..minCover = minCover
      ..topGap = topGap;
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
  _RenderCoverAndRest(this._maxCover, this._minCover, this._topGap);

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
  RenderBox get _rest => childAfter(firstChild!)!;

  /// The cover side and the whole height, given the height of the rest.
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
    final (_, height) = _plan(constraints, _rest.getDryLayout(tight).height);
    return constraints.constrain(Size(constraints.maxWidth, height));
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final tight = BoxConstraints.tightFor(width: width);
    _rest.layout(tight, parentUsesSize: true);
    final below = _rest.size.height;
    final (side, height) = _plan(constraints, below);
    _cover.layout(BoxConstraints.tight(Size.square(side)));
    size = constraints.constrain(Size(width, height));
    final extra = height - (_topGap + side + below);
    final top = (extra / 2).roundToDouble() + _topGap;
    (_cover.parentData! as _CoverParentData).offset = Offset(
      (width - side) / 2,
      top,
    );
    (_rest.parentData! as _CoverParentData).offset = Offset(0, top + side);
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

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

/// Landscape under Cover: the close control and the cover on the left, titles,
/// scrubber, transport and the four-control row on the right. The right column is at most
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

const String _chapterHint = 'Opens the chapter list';

class _ChapterButton extends StatelessWidget {
  const _ChapterButton({
    required this.title,
    required this.label,
    required this.onPressed,
    this.compact = false,
  });

  /// The plain, lower form for the panel over the text.
  final bool compact;

  final String title;

  /// What a screen reader says.
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final minSize = compact ? GolpoSizes.minTapTarget : 48.0;
    final largeText =
        MediaQuery.textScalerOf(context).scale(10) / 10 > _largeTextScale;
    return Semantics(
      button: true,
      label: label,
      hint: _chapterHint,
      onTap: onPressed,
      excludeSemantics: true,
      child: Material(
        type: compact ? MaterialType.transparency : MaterialType.canvas,
        color: compact ? null : palette.raised,
        shape: const StadiumBorder(),
        child: InkWell(
          key: playerChapterButtonKey,
          customBorder: const StadiumBorder(),
          onTap: onPressed ?? () {},
          child: ConstrainedBox(
            // 48 points, the Android guideline, not just the 44 of the spec.
            constraints: BoxConstraints(minHeight: minSize, minWidth: minSize),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? GolpoSpacing.md : GolpoSpacing.xxl,
              ),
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
                        maxLines: compact && !largeText ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: compact
                            ? theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w600,
                              )
                            : theme.textTheme.labelLarge,
                      ),
                    ),
                  ),
                  SizedBox(width: compact ? GolpoSpacing.xs : GolpoSpacing.md),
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
  const _Transport({required this.state, required this.engine});

  final PlaybackState state;
  final PlaybackEngine engine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Rebuilds when an interval is changed in the playback settings.
    ref.watch(playbackSettingsChangesProvider);
    return LayoutBuilder(
      builder: (context, box) => _row(context, box.maxWidth),
    );
  }

  Widget _row(BuildContext context, double width) {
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
        _ChapterStep(
          state: state,
          engine: engine,
          forward: false,
          compact: tier > 0,
        ),
        _SkipButton(engine: engine, forward: false, size: secondary),
        _PlayButton(state: state, engine: engine, size: primary),
        _SkipButton(engine: engine, forward: true, size: secondary),
        _ChapterStep(
          state: state,
          engine: engine,
          forward: true,
          compact: tier > 0,
        ),
      ],
    );
  }
}

/// Previous chapter, or next chapter when [forward]; disabled where there is
/// none.
class _ChapterStep extends StatelessWidget {
  const _ChapterStep({
    required this.state,
    required this.engine,
    required this.forward,
    required this.compact,
  });

  final PlaybackState state;
  final PlaybackEngine engine;
  final bool forward;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final hasChapters = state.chapterCount > 1;
    final enabled =
        hasChapters &&
        (!forward || (state.chapterIndex ?? 0) < state.chapterCount - 1);
    return _IconTap(
      buttonKey: forward ? playerNextChapterKey : playerPreviousChapterKey,
      compact: compact,
      icon: forward ? Icons.skip_next : Icons.skip_previous,
      label: forward ? 'Next chapter' : 'Previous chapter',
      onPressed: enabled
          ? () => unawaited(
              jumpAndAnnounce(
                context,
                engine,
                forward ? engine.nextChapter : engine.previousChapter,
              ),
            )
          : null,
    );
  }
}

/// Play, or pause while it plays.
class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.state,
    required this.engine,
    required this.size,
  });

  final PlaybackState state;
  final PlaybackEngine engine;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    final playing = state.isPlaying;
    return Tooltip(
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
            onTap: () => unawaited(playing ? engine.pause() : engine.play()),
            child: SizedBox.square(
              dimension: size,
              child: Icon(
                playing ? Icons.pause : Icons.play_arrow,
                size: math.min(40, size - 20),
                color: palette.onAccent,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A skip button: a circular arrow with the interval in seconds in it.
class _SkipButton extends StatelessWidget {
  const _SkipButton({
    required this.engine,
    required this.forward,
    required this.size,
  });

  final PlaybackEngine engine;
  final bool forward;
  final double size;

  @override
  Widget build(BuildContext context) {
    final seconds =
        (forward ? engine.skipForwardInterval : engine.skipBackInterval)
            .inSeconds;
    final label = 'Skip ${forward ? 'forward' : 'back'} $seconds seconds';
    void onPressed() =>
        unawaited(forward ? engine.skipForward() : engine.skipBack());
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        // On the semantics, so a finder by key lands on the node that is
        // read.
        key: forward ? playerSkipForwardKey : playerSkipBackKey,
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

/// How a control of the player is drawn.
enum _ControlForm {
  /// Icon and word, with space around them: under Cover.
  labelled,

  /// Without words (the speed is its value, a running sleep timer its time
  /// left): on the panel over the text.
  compact,

  /// Icon and words side by side: in the menu of the slim panel, whose entry
  /// takes the tap.
  menu,
}

/// What the controls beside the transport (speed, sleep timer, bookmarks and
/// output, and on the slim panel the chapter list) show and open.
class _Tools {
  const _Tools({
    required this.chapterTitle,
    required this.chapterLabel,
    required this.onOpenChapters,
    required this.speedLabel,
    required this.speedNote,
    required this.onOpenSpeed,
    required this.onOpenSleepTimer,
    required this.onOpenBookmarks,
    required this.onOpenOutput,
  });

  /// The audio chapter that plays, or null while there is none.
  final String? chapterTitle;
  final String chapterLabel;
  final VoidCallback onOpenChapters;
  final String speedLabel;

  /// Why the speed is not the chosen one, or null.
  final String? speedNote;
  final VoidCallback onOpenSpeed;
  final VoidCallback onOpenSleepTimer;
  final VoidCallback onOpenBookmarks;
  final VoidCallback onOpenOutput;

  /// The chapter list as an icon, for the slim panel.
  Widget chapterControl(_ControlForm form) => _LabelledControl(
    buttonKey: playerChapterButtonKey,
    icon: Icons.toc,
    text: form == _ControlForm.menu ? chapterLabel : null,
    label: chapterLabel,
    hint: _chapterHint,
    form: form,
    onPressed: onOpenChapters,
  );

  /// The four controls in their order.
  List<Widget> controls(
    OutputRoute route, {
    _ControlForm form = _ControlForm.labelled,
  }) {
    final compact = form == _ControlForm.compact;
    return [
      _LabelledControl(
        buttonKey: playerSpeedKey,
        icon: compact ? null : Icons.speed,
        text: form == _ControlForm.menu ? 'Speed $speedLabel' : speedLabel,
        note: compact ? null : speedNote,
        label: [
          'Speed, ${speedLabel.replaceAll('×', '')} times',
          ?speedNote,
        ].join(', '),
        form: form,
        onPressed: onOpenSpeed,
      ),
      _SleepControl(onPressed: onOpenSleepTimer, form: form),
      _LabelledControl(
        buttonKey: playerBookmarksKey,
        icon: Icons.bookmark_border,
        text: compact ? null : 'Bookmarks',
        label: 'Bookmarks',
        form: form,
        onPressed: onOpenBookmarks,
      ),
      _LabelledControl(
        buttonKey: playerOutputKey,
        icon: outputIcon(route),
        text: switch (form) {
          _ControlForm.labelled => outputText(route),
          _ControlForm.compact => null,
          _ControlForm.menu => outputLabel(route),
        },
        label: outputLabel(route),
        hint: outputControlHint,
        form: form,
        onPressed: onOpenOutput,
      ),
    ];
  }
}

/// The width of [text] on one line at the system's text size.
double _textWidth(BuildContext context, String text, TextStyle? style) =>
    TextPainter.computeWidth(
      text: TextSpan(text: text, style: style),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      maxLines: 1,
    );

/// The style of the speed on the panel over the text.
TextStyle? _panelSpeedStyle(ThemeData theme) =>
    theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600);

/// The controls over the text (add-companion-texts tasks 2.33 and 2.34): the
/// chapter with the steps beside it, the scrubber, then everything else in one
/// row, or in two where large text leaves no room for one. The [slim] form is
/// one row for everything ([_SlimRow]). An [error] stands on top. Taller than its share of the window it scrolls, resting at the
/// controls.
class _TextPanel extends StatelessWidget {
  const _TextPanel({
    required this.state,
    required this.engine,
    required this.chapter,
    required this.scrubber,
    required this.error,
    required this.tools,
    required this.slim,
    required this.sidePadding,
    super.key,
  });

  final PlaybackState state;
  final PlaybackEngine engine;
  final Widget? chapter;
  final Widget scrubber;
  final Widget? error;
  final _Tools tools;
  final bool slim;
  final double sidePadding;

  @override
  Widget build(BuildContext context) {
    final error = this.error;
    return FrostedPanel(
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: GolpoSpacing.sm),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * _panelMaxShare,
          ),
          child: SingleChildScrollView(
            reverse: true,
            padding: EdgeInsets.fromLTRB(
              sidePadding,
              GolpoSpacing.xs,
              sidePadding,
              0,
            ),
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: slim
                      ? _slimPanelMaxWidth
                      : _portraitMaxContentWidth,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.all(GolpoSpacing.md),
                        child: error,
                      ),
                    if (slim)
                      _SlimRow(
                        state: state,
                        engine: engine,
                        scrubber: scrubber,
                        tools: tools,
                      )
                    else ...[
                      Row(
                        children: [
                          _ChapterStep(
                            state: state,
                            engine: engine,
                            forward: false,
                            compact: true,
                          ),
                          Expanded(child: Center(child: chapter)),
                          _ChapterStep(
                            state: state,
                            engine: engine,
                            forward: true,
                            compact: true,
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: GolpoSpacing.sm,
                        ),
                        child: scrubber,
                      ),
                      _PanelControls(
                        state: state,
                        engine: engine,
                        tools: tools,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The widths the speed and the sleep timer take on the panel over the text,
/// and whether the timer runs.
({double speed, double sleep, bool sleepRuns}) _panelWidths(
  BuildContext context,
  WidgetRef ref,
  _Tools tools,
) {
  final theme = Theme.of(context);
  // The countdown's hours come and go; its seconds do not change its width.
  final clock = ref.watch(
    sleepTimerStateProvider.select((v) {
      final state = v.value;
      return state == null || !state.isRunning
          ? ''
          : sleepControlText(state).replaceAll(RegExp(r'\d'), '0');
    }),
  );
  return (
    speed: math.max(
      GolpoSizes.minTapTarget,
      _textWidth(context, tools.speedLabel, _panelSpeedStyle(theme)),
    ),
    sleep: math.max(
      GolpoSizes.minTapTarget,
      _textWidth(context, clock, theme.textTheme.labelSmall),
    ),
    sleepRuns: clock.isNotEmpty,
  );
}

/// Why the speed is not the chosen one, under the controls on the panel. The
/// speed control's label says it.
class _PanelSpeedNote extends StatelessWidget {
  const _PanelSpeedNote(this.note);

  final String note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return ExcludeSemantics(
      child: Text(
        note,
        textAlign: TextAlign.center,
        style: theme.textTheme.labelSmall?.copyWith(color: palette.text),
      ),
    );
  }
}

/// The panel in a low window (add-companion-texts task 2.34): the transport,
/// the scrubber, then the chapter list, speed, sleep timer, bookmarks and
/// output. What does not fit beside a usable scrubber is behind one more
/// button, with its words; a running sleep timer is the last to go there.
class _SlimRow extends ConsumerWidget {
  const _SlimRow({
    required this.state,
    required this.engine,
    required this.scrubber,
    required this.tools,
  });

  final PlaybackState state;
  final PlaybackEngine engine;
  final Widget scrubber;
  final _Tools tools;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Rebuilds when an interval is changed in the playback settings.
    ref.watch(playbackSettingsChangesProvider);
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    final route = outputRouteOrDefault(ref.watch(outputRouteProvider));
    final (:speed, :sleep, :sleepRuns) = _panelWidths(context, ref, tools);
    const target = GolpoSizes.minTapTarget;
    final hasChapter = tools.chapterTitle != null;
    List<Widget> drawn(_ControlForm form) => [
      if (hasChapter) tools.chapterControl(form),
      ...tools.controls(route, form: form),
    ];
    final buttons = drawn(_ControlForm.compact);
    final entries = drawn(_ControlForm.menu);
    final opens = [
      if (hasChapter) tools.onOpenChapters,
      tools.onOpenSpeed,
      tools.onOpenSleepTimer,
      tools.onOpenBookmarks,
      tools.onOpenOutput,
    ];
    final widths = [if (hasChapter) target, speed, sleep, target, target];
    final sleepAt = hasChapter ? 2 : 1;
    final fixed =
        4 * target +
        _slimPlaySize +
        2 * GolpoSpacing.sm +
        compactScrubberWidth(context, state);
    final note = tools.speedNote;
    return LayoutBuilder(
      builder: (context, box) {
        var room = box.maxWidth - fixed;
        final all = [for (var i = 0; i < widths.length; i++) i];
        final shown = <int>{};
        if (widths.reduce((a, b) => a + b) <= room) {
          shown.addAll(all);
        } else {
          room -= target;
          for (final i in [if (sleepRuns) sleepAt, ...all]) {
            if (widths[i] > room || !shown.add(i)) continue;
            room -= widths[i];
          }
        }
        final folded = all.where((i) => !shown.contains(i)).toList();
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _ChapterStep(
                  state: state,
                  engine: engine,
                  forward: false,
                  compact: true,
                ),
                _SkipButton(engine: engine, forward: false, size: target),
                _PlayButton(state: state, engine: engine, size: _slimPlaySize),
                _SkipButton(engine: engine, forward: true, size: target),
                _ChapterStep(
                  state: state,
                  engine: engine,
                  forward: true,
                  compact: true,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: GolpoSpacing.sm,
                    ),
                    child: scrubber,
                  ),
                ),
                for (final i in all)
                  if (shown.contains(i))
                    SizedBox(width: widths[i], child: buttons[i]),
                if (folded.isNotEmpty)
                  PopupMenuButton<void>(
                    key: playerMoreKey,
                    tooltip: 'More controls',
                    icon: const Icon(Icons.more_horiz),
                    iconColor: palette.text,
                    padding: EdgeInsets.zero,
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(target),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    itemBuilder: (_) => [
                      for (final i in folded)
                        PopupMenuItem<void>(
                          height: target,
                          onTap: opens[i],
                          child: entries[i],
                        ),
                    ],
                  ),
              ],
            ),
            if (note != null) _PanelSpeedNote(note),
          ],
        );
      },
    );
  }
}

/// Speed, sleep timer, skip back, play or pause, skip forward, bookmarks and
/// output in one row. Where they do not fit side by side the transport gets a
/// row of its own above the others.
class _PanelControls extends ConsumerWidget {
  const _PanelControls({
    required this.state,
    required this.engine,
    required this.tools,
  });

  final PlaybackState state;
  final PlaybackEngine engine;
  final _Tools tools;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Rebuilds when an interval is changed in the playback settings.
    ref.watch(playbackSettingsChangesProvider);
    final controls = tools.controls(
      outputRouteOrDefault(ref.watch(outputRouteProvider)),
      form: _ControlForm.compact,
    );
    final widths = _panelWidths(context, ref, tools);
    const target = GolpoSizes.minTapTarget;
    // Skip back and forward, bookmarks and output.
    final others = widths.speed + widths.sleep + 4 * target;
    final note = tools.speedNote;
    return LayoutBuilder(
      builder: (context, box) {
        // A 320 point phone has room for a play button of 48.
        final play = (box.maxWidth - others).clamp(48.0, _panelPlaySize);
        final transport = [
          _SkipButton(engine: engine, forward: false, size: target),
          _PlayButton(state: state, engine: engine, size: play),
          _SkipButton(engine: engine, forward: true, size: target),
        ];
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (others + play <= box.maxWidth)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  ...controls.take(2),
                  ...transport,
                  ...controls.skip(2),
                ],
              )
            else ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: transport,
              ),
              Row(children: [for (final c in controls) Expanded(child: c)]),
            ],
            if (note != null) _PanelSpeedNote(note),
          ],
        );
      },
    );
  }
}

/// The four-control row: speed, sleep timer, bookmarks and output.
class _ControlRow extends ConsumerWidget {
  const _ControlRow({required this.tools});

  final _Tools tools;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final route = outputRouteOrDefault(ref.watch(outputRouteProvider));
    final controls = tools.controls(route);
    final sleepRunning = ref.watch(
      sleepTimerStateProvider.select((v) => v.value?.isRunning ?? false),
    );
    // The countdown is the widest the sleep text gets (h:mm:ss).
    final texts = [
      tools.speedLabel,
      sleepRunning ? '0:00:00' : sleepControlIdleText,
      'Bookmarks',
      outputText(route),
    ];
    final style = Theme.of(context).textTheme.labelSmall;
    return LayoutBuilder(
      builder: (context, box) {
        // Four across when every label fits its quarter on one line;
        // otherwise two by two, where the labels may wrap to two lines.
        var widest = 0.0;
        for (final text in texts) {
          widest = math.max(widest, _textWidth(context, text, style));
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
  const _SleepControl({required this.onPressed, required this.form});

  final _ControlForm form;

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(sleepTimerStateProvider).value;
    return _LabelledControl(
      buttonKey: playerSleepTimerKey,
      icon: Icons.bedtime_outlined,
      text: switch (form) {
        _ControlForm.menu when state != null && state.isRunning =>
          '$sleepControlIdleLabel ${sleepControlText(state)}',
        _ControlForm.menu => sleepControlIdleLabel,
        _ when state != null && state.isRunning => sleepControlText(state),
        _ControlForm.compact => null,
        _ControlForm.labelled => sleepControlIdleText,
      },
      label: state == null ? sleepControlIdleLabel : sleepControlLabel(state),
      form: form,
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
    this.form = _ControlForm.labelled,
  });

  final _ControlForm form;

  /// A second text under [text]; [label] must say it too.
  final String? note;

  /// What the control does, read after the label and in the tooltip.
  final String? hint;

  /// The key of the button's semantics, so a finder by key lands on the node
  /// that is read.
  final Key buttonKey;
  final IconData? icon;

  /// The text under [icon] (or alone); null for none.
  final String? text;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final compact = form == _ControlForm.compact;
    // On the glass over the text every word has the full colour.
    final quiet = compact ? palette.text : palette.textSecondary;
    if (form == _ControlForm.menu) {
      return Semantics(
        key: buttonKey,
        label: label,
        hint: hint,
        excludeSemantics: true,
        child: Row(
          children: [
            Icon(icon, color: palette.text),
            const SizedBox(width: GolpoSpacing.lg),
            Expanded(
              child: Text(text!, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      );
    }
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
              padding: EdgeInsets.symmetric(
                vertical: compact ? 0 : GolpoSpacing.md,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) Icon(icon, color: palette.text),
                  if (!compact) const SizedBox(height: GolpoSpacing.xs),
                  if (text != null)
                    Text(
                      text!,
                      maxLines: compact ? 1 : 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: icon == null
                          ? _panelSpeedStyle(theme)
                          : theme.textTheme.labelSmall?.copyWith(color: quiet),
                    ),
                  if (note != null)
                    Text(
                      note!,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(color: quiet),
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

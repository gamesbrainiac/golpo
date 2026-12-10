import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/player/chapter_list_sheet.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo/features/player/speed_sheet.dart';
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
        key: playerCloseKey,
        icon: Icons.keyboard_arrow_down,
        label: 'Close player',
        onPressed: () {
          if (context.canPop()) context.pop();
        },
      ),
    );
    return _SwipeDownToClose(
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
                  close: close,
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
  final _titlesKey = GlobalKey(debugLabel: 'player titles section');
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
    final titles = KeyedSubtree(
      key: _titlesKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            key: playerTitleKey,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.headlineSmall,
          ),
          if (author != null && author.isNotEmpty) ...[
            const SizedBox(height: GolpoSpacing.xs),
            Text(
              author,
              key: playerAuthorKey,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: palette.textSecondary,
              ),
            ),
          ],
          if (chapterTitle != null) ...[
            const SizedBox(height: GolpoSpacing.lg),
            _ChapterButton(
              title: chapterTitle,
              onPressed:
                  widget.onOpenChapters ??
                  () => unawaited(showChapterListSheet(context)),
            ),
          ],
        ],
      ),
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
        onOpenSpeed:
            widget.onOpenSpeed ?? () => unawaited(showSpeedSheet(context)),
        onOpenSleepTimer: widget.onOpenSleepTimer,
        onOpenBookmarks: widget.onOpenBookmarks,
        onOpenOutput: widget.onOpenOutput,
      ),
    );
    final errorText = state.error == null
        ? null
        : Text(
            state.error!.message ?? 'Playback stopped because of an error.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          );

    if (landscape) {
      return _LandscapeArrangement(
        close: widget.close,
        cover: cover,
        titles: titles,
        scrubber: scrubber,
        transport: transport,
        controls: controls,
        error: errorText,
      );
    }
    return Column(
      children: [
        Align(alignment: AlignmentDirectional.centerStart, child: widget.close),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: GolpoSpacing.screenPadding,
              ),
              // Content shorter than the window (a tablet) sits in the middle.
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: _portraitMaxContentWidth,
                    ),
                    child: Column(
                      children: [
                        const SizedBox(height: GolpoSpacing.md),
                        cover,
                        const SizedBox(height: GolpoSpacing.huge),
                        titles,
                        const SizedBox(height: GolpoSpacing.huge),
                        scrubber,
                        const SizedBox(height: GolpoSpacing.huge),
                        transport,
                        const SizedBox(height: GolpoSpacing.huge),
                        controls,
                        if (errorText != null) ...[
                          const SizedBox(height: GolpoSpacing.xxl),
                          errorText,
                        ],
                        const SizedBox(height: GolpoSpacing.huge),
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
        return Semantics(
          container: true,
          image: true,
          label: 'Cover of $title',
          excludeSemantics: true,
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
    required this.cover,
    required this.titles,
    required this.scrubber,
    required this.transport,
    required this.controls,
    required this.error,
  });

  final Widget close;
  final Widget cover;
  final Widget titles;
  final Widget scrubber;
  final Widget transport;
  final Widget controls;
  final Widget? error;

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
                  child: Center(child: cover),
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
                        const SizedBox(height: GolpoSpacing.huge),
                        transport,
                        const SizedBox(height: GolpoSpacing.huge),
                        controls,
                        if (error != null) ...[
                          const SizedBox(height: GolpoSpacing.xxl),
                          error!,
                        ],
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
  const _ChapterButton({required this.title, required this.onPressed});

  final String title;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Semantics(
      button: true,
      label: 'Chapters, current chapter $title',
      excludeSemantics: true,
      child: Material(
        color: palette.raised,
        shape: const StadiumBorder(),
        child: InkWell(
          key: playerChapterButtonKey,
          customBorder: const StadiumBorder(),
          onTap: onPressed ?? () {},
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: GolpoSizes.minTapTarget,
              minWidth: GolpoSizes.minTapTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: GolpoSpacing.xxl),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge,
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

class _Transport extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    final back = engine.skipBackInterval.inSeconds;
    final forward = engine.skipForwardInterval.inSeconds;
    final playing = state.isPlaying;
    final hasNext = hasChapters && (chapterIndex ?? 0) < state.chapterCount - 1;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _IconTap(
          key: playerPreviousChapterKey,
          icon: Icons.skip_previous,
          label: 'Previous chapter',
          onPressed: hasChapters
              ? () => unawaited(engine.previousChapter())
              : null,
        ),
        _SkipButton(
          key: playerSkipBackKey,
          seconds: back,
          forward: false,
          label: 'Skip back $back seconds',
          onPressed: () => unawaited(engine.skipBack()),
        ),
        Tooltip(
          message: playing ? 'Pause' : 'Play',
          child: Semantics(
            button: true,
            label: playing ? 'Pause' : 'Play',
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
                  dimension: GolpoSizes.primaryControl,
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
          key: playerSkipForwardKey,
          seconds: forward,
          forward: true,
          label: 'Skip forward $forward seconds',
          onPressed: () => unawaited(engine.skipForward()),
        ),
        _IconTap(
          key: playerNextChapterKey,
          icon: Icons.skip_next,
          label: 'Next chapter',
          onPressed: hasNext ? () => unawaited(engine.nextChapter()) : null,
        ),
      ],
    );
  }
}

/// A skip button: a circular arrow with the interval in seconds in it.
class _SkipButton extends StatelessWidget {
  const _SkipButton({
    super.key,
    required this.seconds,
    required this.forward,
    required this.label,
    required this.onPressed,
  });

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
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: InkResponse(
          onTap: onPressed,
          radius: GolpoSizes.secondaryControl / 2,
          child: SizedBox.square(
            dimension: GolpoSizes.secondaryControl,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Transform.flip(
                  flipX: forward,
                  child: Icon(Icons.replay, size: 48, color: palette.text),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: GolpoSpacing.xs),
                  child: Text(
                    '$seconds',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: palette.text,
                      fontWeight: FontWeight.w700,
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
class _ControlRow extends StatelessWidget {
  const _ControlRow({
    required this.speedLabel,
    required this.onOpenSpeed,
    required this.onOpenSleepTimer,
    required this.onOpenBookmarks,
    required this.onOpenOutput,
  });

  final String speedLabel;
  final VoidCallback? onOpenSpeed;
  final VoidCallback? onOpenSleepTimer;
  final VoidCallback? onOpenBookmarks;
  final VoidCallback? onOpenOutput;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _LabelledControl(
            key: playerSpeedKey,
            icon: Icons.speed,
            text: speedLabel,
            label: 'Playback speed, $speedLabel',
            onPressed: onOpenSpeed,
          ),
        ),
        Expanded(
          child: _LabelledControl(
            key: playerSleepTimerKey,
            icon: Icons.bedtime_outlined,
            text: 'Sleep',
            label: 'Sleep timer',
            onPressed: onOpenSleepTimer,
          ),
        ),
        Expanded(
          child: _LabelledControl(
            key: playerBookmarksKey,
            icon: Icons.bookmark_border,
            text: 'Bookmarks',
            label: 'Bookmarks',
            onPressed: onOpenBookmarks,
          ),
        ),
        Expanded(
          child: _LabelledControl(
            key: playerOutputKey,
            icon: Icons.smartphone,
            text: 'Phone',
            label: 'Audio output, Phone',
            onPressed: onOpenOutput,
          ),
        ),
      ],
    );
  }
}

class _LabelledControl extends StatelessWidget {
  const _LabelledControl({
    super.key,
    required this.icon,
    required this.text,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String text;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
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
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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

class _IconTap extends StatelessWidget {
  const _IconTap({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon),
      iconSize: 32,
      tooltip: label,
      onPressed: onPressed,
      constraints: const BoxConstraints(
        minWidth: GolpoSizes.minTapTarget,
        minHeight: GolpoSizes.minTapTarget,
      ),
    );
  }
}

/// Closes the player when the user flings downwards. A scrolling body keeps
/// its own vertical drag (the close control and the system back gesture
/// still close it there).
class _SwipeDownToClose extends StatelessWidget {
  const _SwipeDownToClose({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) > 300 && context.canPop()) {
          context.pop();
        }
      },
      child: child,
    );
  }
}

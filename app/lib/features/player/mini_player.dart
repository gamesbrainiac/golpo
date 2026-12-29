import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/audio_output/cast_notice.dart';
import 'package:golpo/features/audio_output/cast_session_providers.dart';
import 'package:golpo/features/audio_output/output_presentation.dart';
import 'package:golpo/features/audio_output/output_route_providers.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/player/download_handover_providers.dart';
import 'package:golpo/features/player/download_wait_notice.dart';
import 'package:golpo/features/player/frosted_panel.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/playback_error_text.dart';
import 'package:golpo/features/player/playback_settings_controller.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the mini player's parts, for tests.
const miniPlayerKey = ValueKey('mini-player');
const miniPlayerOpenKey = ValueKey('mini-player-open');
const miniPlayerProgressKey = ValueKey('mini-player-progress');
const miniPlayerPlayPauseKey = ValueKey('mini-player-play-pause');
const miniPlayerSkipForwardKey = ValueKey('mini-player-skip-forward');
const miniPlayerOutputKey = ValueKey('mini-player-output');
const miniPlayerRetryKey = ValueKey('mini-player-retry');
const miniPlayerSkipFileKey = ValueKey('mini-player-skip-file');

/// Narrowest the mini player is for the Output icon to sit beside play/pause
/// and skip (spec "Mini player space"): below it the icon is omitted so the
/// title keeps room and play/pause stays a full target.
const double _outputIconMinWidth = 380;

/// The measures of the mini player in a window: larger where there is room,
/// a little smaller on a phone, held upright or on its side.
typedef _MiniSizes = ({
  double cover,
  double play,
  double other,
  double playIcon,
  double icon,
  double title,
  double subtitle,
  double start,
  double end,
  double vertical,
  double gap,
});

const _MiniSizes _wideSizes = (
  cover: 64,
  play: 60,
  other: 56,
  playIcon: 32,
  icon: 30,
  title: 18,
  subtitle: 14.5,
  start: 16,
  end: 20,
  vertical: 10,
  gap: 10,
);

const _MiniSizes _phoneSizes = (
  cover: 54,
  play: 54,
  other: 52,
  playIcon: 30,
  icon: 28,
  title: 16,
  subtitle: 13.5,
  start: 12,
  end: 10,
  vertical: 9,
  gap: 6,
);

/// The shortest side of a window that gets the [_wideSizes].
const double _wideWindow = 600;

/// The mini player's actions in an error are 48 point targets (the
/// guideline's size, larger than the 44 point minimum of the rest of the
/// app); its controls are larger still ([_MiniSizes]).
const double _miniTarget = 48;

/// An upward fling faster than this (logical pixels per second) opens the
/// full-screen player, like a tap.
const double _openFlingVelocity = 300;

/// The mini player: cover, title, chapter, play or pause, skip forward and a
/// thin progress line, with an inline error line (Retry, Skip file) when the
/// engine reports one. Shown only while a book is loaded or failing; the shell
/// mounts it above the bottom bar, or at the bottom of the content beside the
/// rail. Tapping the cover and text, or swiping up, opens the full-screen
/// player; the buttons never do.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The engine is created by the first book tap, not by this widget: until
    // then nothing of the player (or the database behind it) is touched.
    if (!ref.watch(playbackEngineProvider.exists)) {
      return const SizedBox.shrink();
    }
    final state = ref.watch(playbackStateProvider).value;
    final engine = ref.watch(playbackEngineProvider).value;
    if (state == null || engine == null || state.bookId == null) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final book = state.book;
    final title = book?.title ?? state.error?.bookTitle ?? 'Loading…';
    final busy =
        state.status == PlaybackStatus.loading ||
        state.status == PlaybackStatus.buffering;
    final subtitle = busy
        ? 'Loading…'
        : state.status == PlaybackStatus.waiting
        ? DownloadWaitText.waiting
        : (state.chapterTitle ?? _nonEmpty(book?.author));
    final switchFailure = ref.watch(downloadSwitchFailureProvider).value;
    final playing = state.isPlaying;
    // Rebuilds when the interval is changed in the playback settings.
    ref.watch(playbackSettingsChangesProvider);
    final forward = engine.skipForwardInterval.inSeconds;
    final location = book?.coverLocation;
    final coverBytes = location == null
        ? null
        : ref.watch(playerCoverBytesProvider(location)).value;
    final total = state.total.inMilliseconds;
    final progress = total <= 0
        ? 0.0
        : (state.position.inMilliseconds / total).clamp(0.0, 1.0);
    final error = state.error;
    final route = outputRouteOrDefault(ref.watch(outputRouteProvider));
    final castNotice = ref.watch(castNoticeProvider);
    final sizes = MediaQuery.sizeOf(context).shortestSide >= _wideWindow
        ? _wideSizes
        : _phoneSizes;

    return FrostedPanel(
      bar: true,
      child: SafeArea(
        top: false,
        child: GestureDetector(
          key: miniPlayerKey,
          behavior: HitTestBehavior.opaque,
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0) < -_openFlingVelocity) {
              unawaited(context.push(playerRoutePath));
            }
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(
                child: LinearProgressIndicator(
                  key: miniPlayerProgressKey,
                  value: progress,
                  minHeight: 4,
                  color: palette.accent,
                  backgroundColor: progressTrackColor(palette, palette.raised),
                ),
              ),
              Padding(
                padding: EdgeInsetsDirectional.only(
                  start: sizes.start,
                  end: sizes.end,
                  top: sizes.vertical,
                  bottom: sizes.vertical,
                ),
                child: LayoutBuilder(
                  builder: (context, box) => Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          button: true,
                          container: true,
                          label:
                              'Open player: $title'
                              '${subtitle == null ? '' : ', $subtitle'}',
                          onTap: () => unawaited(context.push(playerRoutePath)),
                          excludeSemantics: true,
                          child: InkWell(
                            key: miniPlayerOpenKey,
                            borderRadius: BorderRadius.circular(GolpoRadii.md),
                            onTap: () =>
                                unawaited(context.push(playerRoutePath)),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: sizes.cover,
                              ),
                              child: Row(
                                children: [
                                  BookCover(
                                    title: title,
                                    imageBytes: coverBytes,
                                    size: sizes.cover,
                                    radius: GolpoRadii.lg,
                                  ),
                                  SizedBox(width: sizes.gap + 6),
                                  Expanded(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(fontSize: sizes.title),
                                        ),
                                        if (subtitle != null) ...[
                                          const SizedBox(height: 3),
                                          Text(
                                            subtitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  fontSize: sizes.subtitle,
                                                  color: palette.text,
                                                ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: sizes.gap),
                      if (box.maxWidth + sizes.start + sizes.end >=
                          _outputIconMinWidth) ...[
                        _MiniButton(
                          size: sizes.other,
                          iconSize: sizes.icon,
                          color: palette.textSecondary,
                          buttonKey: miniPlayerOutputKey,
                          icon: outputIcon(route),
                          label: outputLabel(route),
                          hint: outputControlHint,
                          onPressed: () => unawaited(showPlayOnPicker(context)),
                        ),
                        SizedBox(width: sizes.gap),
                      ],
                      _MiniButton(
                        size: sizes.play,
                        iconSize: sizes.playIcon,
                        color: palette.onAccent,
                        background: palette.accent,
                        buttonKey: miniPlayerPlayPauseKey,
                        icon: playing ? Icons.pause : Icons.play_arrow,
                        label: playing ? 'Pause' : 'Play',
                        onPressed: () =>
                            unawaited(playing ? engine.pause() : engine.play()),
                      ),
                      SizedBox(width: sizes.gap),
                      _MiniButton(
                        size: sizes.other,
                        iconSize: sizes.icon,
                        color: palette.text,
                        buttonKey: miniPlayerSkipForwardKey,
                        icon: _forwardIcons[forward],
                        glyph: _forwardIcons.containsKey(forward)
                            ? null
                            : _SkipNumber(seconds: forward, size: sizes.icon),
                        label: 'Skip forward $forward seconds',
                        onPressed: () => unawaited(engine.skipForward()),
                      ),
                    ],
                  ),
                ),
              ),
              if (error != null) _ErrorLine(error: error, engine: engine),
              if (castNotice != null) CastNoticeLine(notice: castNotice),
              if (hasDownloadNotice(
                state,
                switchFailure: switchFailure,
                includeWaiting: false,
              ))
                DownloadWaitNotice(
                  state: state,
                  engine: engine,
                  switchFailure: switchFailure,
                  includeWaiting: false,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String? _nonEmpty(String? text) => (text == null || text.isEmpty) ? null : text;

/// The Material icons that carry their own number; any other interval draws
/// its number in a [_SkipNumber].
const _forwardIcons = <int, IconData>{
  5: Icons.forward_5,
  10: Icons.forward_10,
  30: Icons.forward_30,
};

/// A forward arrow with [seconds] in it, for intervals Material has no icon
/// for.
class _SkipNumber extends StatelessWidget {
  const _SkipNumber({required this.seconds, required this.size});

  final int seconds;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Transform.flip(flipX: true, child: Icon(Icons.replay, size: size)),
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1,
              child: Text(
                '$seconds',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: size / 3,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniButton extends StatelessWidget {
  const _MiniButton({
    required this.buttonKey,
    this.icon,
    this.glyph,
    required this.label,
    required this.onPressed,
    required this.size,
    required this.iconSize,
    required this.color,
    this.background,
    this.hint,
  });

  /// The side of the button, which is also its target.
  final double size;
  final double iconSize;
  final Color color;

  /// The colour of the round button; none when null.
  final Color? background;

  /// What the button does, in its tooltip and read after its label.
  final String? hint;

  /// The key of the button itself, so a finder lands on the node that is read.
  final Key buttonKey;

  /// The icon, unless [glyph] draws it.
  final IconData? icon;
  final Widget? glyph;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    // One label: the icon's; the tooltip is for long-press and hover only.
    return Tooltip(
      message: hint == null ? label : '$label. $hint',
      excludeFromSemantics: true,
      child: IconButton(
        key: buttonKey,
        icon: glyph == null
            ? Icon(icon, semanticLabel: hint == null ? label : '$label. $hint')
            : Semantics(label: label, excludeSemantics: true, child: glyph),
        onPressed: onPressed,
        iconSize: iconSize,
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          foregroundColor: color,
          backgroundColor: background,
          fixedSize: Size.square(size),
          minimumSize: Size.square(size),
        ),
      ),
    );
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine({required this.error, required this.engine});

  final PlaybackError error;
  final PlaybackEngine engine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: GolpoSpacing.md,
        bottom: GolpoSpacing.xs,
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: GolpoSpacing.md,
        children: [
          // A live region: the error is announced when it appears.
          Semantics(
            liveRegion: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 20,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: GolpoSpacing.sm),
                Flexible(
                  child: Text(
                    playbackErrorText(error),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: palette.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (final action in error.actions)
            TextButton(
              key: switch (action) {
                PlaybackErrorAction.retry => miniPlayerRetryKey,
                PlaybackErrorAction.skipFile => miniPlayerSkipFileKey,
              },
              style: TextButton.styleFrom(
                minimumSize: const Size(_miniTarget, _miniTarget),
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
    );
  }
}

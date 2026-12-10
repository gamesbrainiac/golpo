import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the mini player's parts, for tests.
const miniPlayerKey = ValueKey('mini-player');
const miniPlayerOpenKey = ValueKey('mini-player-open');
const miniPlayerProgressKey = ValueKey('mini-player-progress');
const miniPlayerPlayPauseKey = ValueKey('mini-player-play-pause');
const miniPlayerSkipForwardKey = ValueKey('mini-player-skip-forward');
const miniPlayerRetryKey = ValueKey('mini-player-retry');
const miniPlayerSkipFileKey = ValueKey('mini-player-skip-file');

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
        : (state.chapterTitle ?? _nonEmpty(book?.author));
    final playing = state.isPlaying;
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

    return SafeArea(
      top: false,
      child: Material(
        key: miniPlayerKey,
        color: palette.raised,
        child: GestureDetector(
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
                  minHeight: 2,
                  color: palette.accent,
                  backgroundColor: palette.ground,
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: GolpoSpacing.md,
                  end: GolpoSpacing.xs,
                  top: GolpoSpacing.xs,
                  bottom: GolpoSpacing.xs,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        button: true,
                        container: true,
                        label:
                            'Open player: $title'
                            '${subtitle == null ? '' : ', $subtitle'}',
                        excludeSemantics: true,
                        child: InkWell(
                          key: miniPlayerOpenKey,
                          borderRadius: BorderRadius.circular(GolpoRadii.md),
                          onTap: () => unawaited(context.push(playerRoutePath)),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: GolpoSizes.minTapTarget,
                            ),
                            child: Row(
                              children: [
                                BookCover(
                                  title: title,
                                  imageBytes: coverBytes,
                                  size: 40,
                                ),
                                const SizedBox(width: GolpoSpacing.md),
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
                                        style: theme.textTheme.titleSmall,
                                      ),
                                      if (subtitle != null)
                                        Text(
                                          subtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: palette.textSecondary,
                                              ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    _MiniButton(
                      key: miniPlayerPlayPauseKey,
                      icon: playing ? Icons.pause : Icons.play_arrow,
                      label: playing ? 'Pause' : 'Play',
                      onPressed: () =>
                          unawaited(playing ? engine.pause() : engine.play()),
                    ),
                    _MiniButton(
                      key: miniPlayerSkipForwardKey,
                      icon: Icons.forward_30,
                      label: 'Skip forward $forward seconds',
                      onPressed: () => unawaited(engine.skipForward()),
                    ),
                  ],
                ),
              ),
              if (error != null) _ErrorLine(error: error, engine: engine),
            ],
          ),
        ),
      ),
    );
  }
}

String? _nonEmpty(String? text) => (text == null || text.isEmpty) ? null : text;

class _MiniButton extends StatelessWidget {
  const _MiniButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon),
      tooltip: label,
      onPressed: onPressed,
      constraints: const BoxConstraints(
        minWidth: GolpoSizes.minTapTarget,
        minHeight: GolpoSizes.minTapTarget,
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
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: GolpoSpacing.md,
        bottom: GolpoSpacing.xs,
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: GolpoSpacing.md,
        children: [
          Text(
            playbackErrorText(error),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
          for (final action in error.actions)
            TextButton(
              key: switch (action) {
                PlaybackErrorAction.retry => miniPlayerRetryKey,
                PlaybackErrorAction.skipFile => miniPlayerSkipFileKey,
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
    );
  }
}

/// The one-line explanation of [error] the mini player shows.
String playbackErrorText(PlaybackError error) {
  final file = error.fileName == null ? '' : ' (${error.fileName})';
  return switch (error.kind) {
    PlaybackErrorKind.unknownBook => 'This book is no longer in the library.',
    PlaybackErrorKind.noFiles => 'This book has no audio files.',
    PlaybackErrorKind.missingFiles => 'A file of this book is missing$file.',
    PlaybackErrorKind.fileMissing => 'A file of this book is missing$file.',
    PlaybackErrorKind.decode => 'A file of this book cannot be played$file.',
    PlaybackErrorKind.interrupted => 'Playback was interrupted.',
    PlaybackErrorKind.unknown => 'Playback stopped because of an error.',
  };
}

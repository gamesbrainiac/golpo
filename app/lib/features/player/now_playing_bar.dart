// TEMPORARY SCAFFOLDING (PLY-113): a bare now-playing bar so the owner can
// hear a book before the real player exists. It is replaced by the mini
// player of task 3.6 (board id PLY-306) and the full-screen player of task
// 3.2 (PLY-302); delete this file then, together with its slot in
// `app/lib/shell/app_shell.dart` and `test/features/player/now_playing_bar_test.dart`.
// It implements no player-ui scenario on purpose: those stay @wip for their
// own tasks.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the bar, for tests.
const nowPlayingBarKey = ValueKey('now-playing-bar');

/// A slim bar with the loaded book: title, elapsed and total time, skip back,
/// play or pause, skip forward, and an inline error line with the engine's
/// actions (Retry, Skip file). Shown only while a book is loaded or failing.
class NowPlayingBar extends ConsumerWidget {
  const NowPlayingBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The engine is created by the first book tap, not by this bar: until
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
    final title = state.book?.title ?? state.error?.bookTitle ?? 'Loading…';
    final busy =
        state.status == PlaybackStatus.loading ||
        state.status == PlaybackStatus.buffering;
    final playing = state.isPlaying;
    final back = engine.skipBackInterval.inSeconds;
    final forward = engine.skipForwardInterval.inSeconds;
    final time =
        '${formatPlaybackTime(state.position)} / '
        '${formatPlaybackTime(state.total)}';
    final error = state.error;

    return SafeArea(
      top: false,
      child: Material(
        key: nowPlayingBarKey,
        color: palette.raised,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: GolpoSpacing.md,
            vertical: GolpoSpacing.xs,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => unawaited(context.push(playerRoutePath)),
                      child: Semantics(
                        container: true,
                        label:
                            'Now playing: $title, $time'
                            '${busy ? ', loading' : ''}',
                        excludeSemantics: true,
                        child: Padding(
                          padding: const EdgeInsets.only(left: GolpoSpacing.md),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall,
                              ),
                              Text(
                                busy ? '$time · Loading…' : time,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: palette.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  _BarButton(
                    key: const ValueKey('now-playing-skip-back'),
                    icon: Icons.replay,
                    label: 'Skip back $back seconds',
                    onPressed: () => unawaited(engine.skipBack()),
                  ),
                  _BarButton(
                    key: const ValueKey('now-playing-play-pause'),
                    icon: playing ? Icons.pause : Icons.play_arrow,
                    label: playing ? 'Pause' : 'Play',
                    onPressed: () =>
                        unawaited(playing ? engine.pause() : engine.play()),
                  ),
                  _BarButton(
                    key: const ValueKey('now-playing-skip-forward'),
                    icon: Icons.forward_30,
                    label: 'Skip forward $forward seconds',
                    onPressed: () => unawaited(engine.skipForward()),
                  ),
                ],
              ),
              if (error != null) _ErrorLine(error: error, engine: engine),
            ],
          ),
        ),
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({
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
      padding: const EdgeInsets.only(
        left: GolpoSpacing.md,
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
              key: ValueKey('now-playing-${action.name}'),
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

/// The one-line explanation of [error] the bar shows.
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

/// `m:ss`, or `h:mm:ss` from one hour.
String formatPlaybackTime(Duration d) {
  final total = d.isNegative ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = (total % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

import 'dart:async';

import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the notice's parts, for tests.
const downloadWaitNoticeKey = ValueKey('download-wait-notice');
const downloadKeepWaitingKey = ValueKey('download-keep-waiting');
const downloadStopWaitingKey = ValueKey('download-stop-waiting');

/// What the player says while the book plays from a download that has not
/// delivered the next file (add-search-and-downloads task 3.21; downloads
/// spec "Play while downloading"; playback-engine spec "Catch up with the
/// download" and "Offline while waiting").
abstract final class DownloadWaitText {
  /// The player reached the end of the downloaded files and waits.
  static const waiting = 'Waiting for download…';

  /// No download progress for the stall timeout.
  static const stalled =
      'The download has stopped. Keep waiting, or stop and listen later.';

  static const keepWaiting = 'Keep waiting';
  static const stop = 'Stop';
}

/// Whether [DownloadWaitNotice] has something to say in [state].
bool hasDownloadNotice(
  PlaybackState state, {
  PlaybackHandoverResult? switchFailure,
  bool includeWaiting = true,
}) =>
    state.error == null &&
    ((includeWaiting && state.status == PlaybackStatus.waiting) ||
        state.stalled ||
        _failureOf(state, switchFailure) != null);

String? _failureOf(PlaybackState state, PlaybackHandoverResult? failure) =>
    failure != null &&
        failure.bookId == state.bookId &&
        !failure.switched &&
        !state.isPlaying
    ? failure.message ?? DownloadPlaybackStrings.switchFailed
    : null;

/// The wait line (a live region, so a screen reader hears it appear), and
/// Keep waiting / Stop once the wait stalled, and the message of a switch to
/// the library copy that failed. Targets are 44 points.
class DownloadWaitNotice extends StatelessWidget {
  const DownloadWaitNotice({
    required this.state,
    required this.engine,
    this.switchFailure,
    this.includeWaiting = true,
    super.key,
  });

  final PlaybackState state;
  final PlaybackEngine engine;
  final PlaybackHandoverResult? switchFailure;

  /// Whether the plain "Waiting for download…" line is drawn (the mini
  /// player shows it as its subtitle instead).
  final bool includeWaiting;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final failure = _failureOf(state, switchFailure);
    final String message;
    if (state.stalled) {
      message = DownloadWaitText.stalled;
    } else if (failure != null) {
      message = failure;
    } else if (includeWaiting && state.status == PlaybackStatus.waiting) {
      message = DownloadWaitText.waiting;
    } else {
      return const SizedBox.shrink();
    }
    return Padding(
      key: downloadWaitNoticeKey,
      padding: const EdgeInsetsDirectional.only(
        start: GolpoSpacing.md,
        bottom: GolpoSpacing.xs,
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: GolpoSpacing.md,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(color: palette.text),
            ),
          ),
          if (state.stalled)
            for (final action in state.waitingActions)
              TextButton(
                key: switch (action) {
                  WaitingAction.keepWaiting => downloadKeepWaitingKey,
                  WaitingAction.stop => downloadStopWaitingKey,
                },
                style: TextButton.styleFrom(
                  minimumSize: const Size(
                    GolpoSizes.minTapTarget,
                    GolpoSizes.minTapTarget,
                  ),
                ),
                onPressed: () => unawaited(switch (action) {
                  WaitingAction.keepWaiting => engine.keepWaiting(),
                  WaitingAction.stop => engine.pause(),
                }),
                child: Text(switch (action) {
                  WaitingAction.keepWaiting => DownloadWaitText.keepWaiting,
                  WaitingAction.stop => DownloadWaitText.stop,
                }),
              ),
        ],
      ),
    );
  }
}

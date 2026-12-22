import 'package:golpo/features/player/player_announcer.dart';
import 'package:material_ui/material_ui.dart';

// The states of the Text slot and the one view that shows every state other
// than "ready" (add-companion-texts task 2.16, spec "Reader states and
// failures"). One model, so `ReaderHost`, the error boundary and the card
// driven states (downloading again) all say the same words the same way.
//
// Every view scrolls instead of overflowing: the slot is the cover's square,
// which at 200 percent text on a 320 point phone is small.

/// Key of the rebuild progress bar.
const readerProgressKey = ValueKey('reader-progress');

/// Key of the opening (loading) state.
const readerLoadingKey = ValueKey('reader-loading');

/// Key of the downloading-again state.
const readerDownloadingKey = ValueKey('reader-downloading');

/// Key of the file-missing state.
const readerFileMissingKey = ValueKey('reader-file-missing');

/// Key of the fix action of the file-missing state.
const readerFixMissingKey = ValueKey('reader-fix-missing');

/// Key of the could-not-open state.
const readerOpenFailedKey = ValueKey('reader-open-failed');

/// Key of its Retry action.
const readerRetryOpenKey = ValueKey('reader-retry-open');

/// Key of its Unlink action.
const readerUnlinkKey = ValueKey('reader-unlink');

const double _minTarget = 48;

/// What the Text slot is in.
sealed class ReaderSlotState {
  const ReaderSlotState();
}

/// The text is being opened.
final class ReaderLoading extends ReaderSlotState {
  const ReaderLoading();
}

/// The cache is being made (first conversion after a link) or rebuilt;
/// [fraction] is null while unknown.
final class ReaderConverting extends ReaderSlotState {
  const ReaderConverting(this.fraction);

  final double? fraction;
}

/// The text file is downloading again; [label] is the download's own words.
final class ReaderDownloading extends ReaderSlotState {
  const ReaderDownloading({this.fraction, this.label = 'Downloading the text'});

  final double? fraction;
  final String label;
}

/// The text is open and shown by the reader.
final class ReaderReady extends ReaderSlotState {
  const ReaderReady();
}

/// The original file is gone; [action] is the card's fix label ("Download
/// again" or "Add the file again"), null when no fix is offered.
final class ReaderMissing extends ReaderSlotState {
  const ReaderMissing(this.action);

  final String? action;
}

/// The text could not be opened (or the reader crashed): Retry and Unlink.
final class ReaderFailed extends ReaderSlotState {
  const ReaderFailed();
}

/// No text is linked. Should never be visible: the player falls back to
/// Cover when the link goes away.
final class ReaderNoText extends ReaderSlotState {
  const ReaderNoText();
}

/// Words of the states.
abstract final class ReaderStateText {
  static const loading = 'Opening text';
  static const converting = 'Preparing the text';
  static const convertingDetail = 'This happens once. You can keep listening.';
  static const missingTitle = 'Text file missing';
  static const missingDetail =
      'The file of this text is no longer on the device.';
  static const failedTitle = 'This text could not be opened';
  static const failedDetail = 'Playback is not affected.';
  static const retry = 'Retry';
  static const unlink = 'Unlink';
  static const ready = 'The text is ready';

  /// What a screen reader says once when [state] is entered; null for
  /// states that say nothing.
  static String? announcement(ReaderSlotState state) => switch (state) {
    ReaderConverting() => converting,
    ReaderDownloading(:final label) => label,
    ReaderMissing() => missingTitle,
    ReaderFailed() => failedTitle,
    ReaderLoading() || ReaderReady() || ReaderNoText() => null,
  };
}

/// Shows [state] (never [ReaderReady]: the reader itself shows that).
/// Announces it politely once when it appears; progress updates of the same
/// state do not announce again.
class ReaderStateView extends StatefulWidget {
  const ReaderStateView({
    super.key,
    required this.state,
    this.onFix,
    this.onRetry,
    this.onUnlink,
  });

  final ReaderSlotState state;
  final VoidCallback? onFix;
  final VoidCallback? onRetry;
  final VoidCallback? onUnlink;

  @override
  State<ReaderStateView> createState() => _ReaderStateViewState();
}

class _ReaderStateViewState extends State<ReaderStateView> {
  @override
  void initState() {
    super.initState();
    final words = ReaderStateText.announcement(widget.state);
    if (words == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) announceToScreenReader(context, words);
    });
  }

  @override
  void didUpdateWidget(ReaderStateView old) {
    super.didUpdateWidget(old);
    if (old.state.runtimeType == widget.state.runtimeType) return;
    final words = ReaderStateText.announcement(widget.state);
    if (words != null) announceToScreenReader(context, words);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (key, title, detail, bar, actions) = switch (widget.state) {
      ReaderLoading() ||
      ReaderReady() => (null, null, null, null, const <_Action>[]),
      ReaderConverting(:final fraction) => (
        null,
        _percent(ReaderStateText.converting, fraction),
        ReaderStateText.convertingDetail,
        fraction,
        const <_Action>[],
      ),
      ReaderDownloading(:final fraction, :final label) => (
        null,
        _percent(label, fraction),
        null,
        fraction,
        const <_Action>[],
      ),
      ReaderMissing(:final action) => (
        readerFileMissingKey,
        ReaderStateText.missingTitle,
        ReaderStateText.missingDetail,
        null,
        [
          if (action != null && widget.onFix != null)
            _Action(readerFixMissingKey, action, widget.onFix!),
        ],
      ),
      ReaderFailed() => (
        readerOpenFailedKey,
        ReaderStateText.failedTitle,
        ReaderStateText.failedDetail,
        null,
        [
          if (widget.onRetry != null)
            _Action(readerRetryOpenKey, ReaderStateText.retry, widget.onRetry!),
          if (widget.onUnlink != null)
            _Action(readerUnlinkKey, ReaderStateText.unlink, widget.onUnlink!),
        ],
      ),
      ReaderNoText() => (
        const ValueKey('reader-no-text-state'),
        'No text is linked to this audiobook',
        null,
        null,
        const <_Action>[],
      ),
    };
    final progress =
        widget.state is ReaderConverting || widget.state is ReaderDownloading;
    if (title == null) {
      return Center(
        child: Semantics(
          label: ReaderStateText.loading,
          child: const CircularProgressIndicator(),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            key: key,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    header: !progress,
                    liveRegion: progress,
                    child: Text(
                      title,
                      style: theme.textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  if (detail != null) ...[
                    const SizedBox(height: 8),
                    Text(detail, textAlign: TextAlign.center),
                  ],
                  if (progress) ...[
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                      key: widget.state is ReaderConverting
                          ? readerProgressKey
                          : readerDownloadingKey,
                      value: bar,
                    ),
                  ],
                  if (actions.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        for (final a in actions)
                          OutlinedButton(
                            key: a.key,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(_minTarget, _minTarget),
                            ),
                            onPressed: a.onTap,
                            child: Text(a.label),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _percent(String label, double? fraction) =>
      fraction == null ? label : '$label, ${(fraction * 100).round()} percent';
}

final class _Action {
  const _Action(this.key, this.label, this.onTap);

  final Key key;
  final String label;
  final VoidCallback onTap;
}

import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo/features/player/text/reader/reader_source.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// Opens a text and shows the state it is in (add-companion-texts task 2.13,
// spec "Reader states and failures"): progress while the cache is rebuilt,
// "Text file missing" with the fix the caller offers, "This text could not be
// opened" with Retry and Unlink, and the reader once it is ready. The
// Cover / Text switch (2.15) puts it in the player.

/// Key of the rebuild progress.
const readerProgressKey = ValueKey('reader-progress');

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

/// Opens [open] and shows the reader, or the state that stopped it.
class ReaderHost extends StatefulWidget {
  const ReaderHost({
    super.key,
    required this.open,
    required this.appearance,
    required this.launcher,
    this.initialLocation,
    this.controller,
    this.onLocationChanged,
    this.onChapterChanged,
    this.onHearingThis,
    this.onListenFromHere,
    this.missingFileAction,
    this.onFixMissingFile,
    this.onUnlink,
  });

  final ReaderOpen open;
  final ReaderAppearance appearance;
  final ExternalLinkLauncher launcher;

  /// Where to open once the text is open (the saved position, fitted to the
  /// manifest with `ReadingPositionStore.restore`); the start by default.
  final Future<TextLocation> Function(ReaderTextSource source)? initialLocation;
  final ReaderController? controller;
  final ValueChanged<TextLocation>? onLocationChanged;
  final ValueChanged<int>? onChapterChanged;
  final ValueChanged<TextLocation>? onHearingThis;
  final ValueChanged<TextLocation>? onListenFromHere;

  /// The label of the fix for a missing file ("Download again" or "Add the
  /// file again"), and what it does; without them no action is shown.
  final String? missingFileAction;
  final VoidCallback? onFixMissingFile;

  /// Unlinks the text from the failure state; without it no Unlink is shown.
  final VoidCallback? onUnlink;

  @override
  State<ReaderHost> createState() => _ReaderHostState();
}

class _ReaderHostState extends State<ReaderHost> {
  ReaderOpenOutcome? _outcome;
  TextLocation _start = TextLocation.start;
  double? _progress;
  bool _rebuilding = false;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    final attempt = ++_attempt;
    setState(() {
      _outcome = null;
      _progress = null;
      _rebuilding = false;
    });
    ReaderOpenOutcome outcome;
    try {
      outcome = await widget.open((fraction) {
        if (!mounted || attempt != _attempt) return;
        setState(() {
          _rebuilding = true;
          _progress = fraction;
        });
      });
      // A failing opener is a failure state, never an exception in the tab.
    } on Object catch (e) {
      outcome = ReaderOpenFailed('$e');
    }
    if (!mounted || attempt != _attempt) return;
    if (outcome is ReaderOpened) {
      try {
        _start =
            await widget.initialLocation?.call(outcome.source) ??
            TextLocation.start;
      } on Object {
        _start = TextLocation.start;
      }
      if (!mounted || attempt != _attempt) return;
    }
    setState(() => _outcome = outcome);
  }

  @override
  void dispose() {
    _attempt++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    switch (_outcome) {
      case null:
        return _rebuilding
            ? _Progress(fraction: _progress)
            : Center(
                child: Semantics(
                  label: 'Opening text',
                  child: const CircularProgressIndicator(),
                ),
              );
      case ReaderOpened(:final source):
        return ReaderView(
          source: source,
          appearance: widget.appearance,
          launcher: widget.launcher,
          initialLocation: _start,
          controller: widget.controller,
          onLocationChanged: widget.onLocationChanged,
          onChapterChanged: widget.onChapterChanged,
          onHearingThis: widget.onHearingThis,
          onListenFromHere: widget.onListenFromHere,
        );
      case ReaderFileMissing():
        return _State(
          key: readerFileMissingKey,
          title: 'Text file missing',
          detail: 'The file of this text is no longer on the device.',
          actions: [
            if (widget.missingFileAction != null &&
                widget.onFixMissingFile != null)
              _Action(
                readerFixMissingKey,
                widget.missingFileAction!,
                widget.onFixMissingFile!,
              ),
          ],
        );
      case ReaderOpenFailed():
        return _State(
          key: readerOpenFailedKey,
          title: 'This text could not be opened',
          detail: 'Playback is not affected.',
          actions: [
            _Action(readerRetryOpenKey, 'Retry', _run),
            if (widget.onUnlink != null)
              _Action(readerUnlinkKey, 'Unlink', widget.onUnlink!),
          ],
        );
    }
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.fraction});

  final double? fraction;

  @override
  Widget build(BuildContext context) {
    final percent = fraction == null ? null : (fraction! * 100).round();
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                percent == null
                    ? 'Preparing the text'
                    : 'Preparing the text, $percent percent',
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(key: readerProgressKey, value: fraction),
          ],
        ),
      ),
    );
  }
}

final class _Action {
  const _Action(this.key, this.label, this.onTap);

  final Key key;
  final String label;
  final VoidCallback onTap;
}

class _State extends StatelessWidget {
  const _State({
    super.key,
    required this.title,
    required this.detail,
    required this.actions,
  });

  final String title;
  final String detail;
  final List<_Action> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 8),
            Text(detail, textAlign: TextAlign.center),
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
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: a.onTap,
                    child: Text(a.label),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:golpo/features/companion_text/companion_text_composition.dart'
    show logCompanionTextProblem;
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo/features/player/text/reader/paragraph_actions.dart';
import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo/features/player/text/reader/reader_source.dart';
import 'package:golpo/features/player/text/reader/reader_states.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

export 'package:golpo/features/player/text/reader/reader_states.dart'
    show
        readerFileMissingKey,
        readerFixMissingKey,
        readerOpenFailedKey,
        readerProgressKey,
        readerRetryOpenKey,
        readerUnlinkKey;

// Opens a text and shows the state it is in (add-companion-texts task 2.13,
// spec "Reader states and failures"): progress while the cache is rebuilt,
// "Text file missing" with the fix the caller offers, "This text could not be
// opened" with Retry and Unlink, and the reader once it is ready. The
// Cover / Text switch (2.15) puts it in the player.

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
    this.onUserScroll,
    this.onUserNavigated,
    this.onHearingThis,
    this.onListenFromHere,
    this.onClearCorrections,
    this.paragraphOffer,
    this.missingFileAction,
    this.onFixMissingFile,
    this.onUnlink,
    this.external,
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
  final ValueChanged<int?>? onUserScroll;
  final ValueChanged<int>? onUserNavigated;
  final ValueChanged<TextLocation>? onHearingThis;
  final ValueChanged<TextLocation>? onListenFromHere;

  /// A clear action was chosen on the paragraph sheet.
  final void Function(ParagraphChoice choice, TextLocation place)?
  onClearCorrections;
  final ParagraphOfferOf? paragraphOffer;

  /// The label of the fix for a missing file ("Download again" or "Add the
  /// file again"), and what it does; without them no action is shown.
  final String? missingFileAction;
  final VoidCallback? onFixMissingFile;

  /// Unlinks the text from the failure state; without it no Unlink is shown.
  final VoidCallback? onUnlink;

  /// A state the card says the text is in (downloading again): shown in
  /// place of whatever the opener last answered, and the text is opened
  /// again when it goes away.
  final ReaderSlotState? external;

  @override
  State<ReaderHost> createState() => _ReaderHostState();
}

class _ReaderHostState extends State<ReaderHost> {
  ReaderOpenOutcome? _outcome;
  TextLocation _start = TextLocation.start;
  double? _progress;
  bool _rebuilding = false;
  int _attempt = 0;
  Timer? _stall;
  Type? _announcedKind;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  @override
  void didUpdateWidget(ReaderHost old) {
    super.didUpdateWidget(old);
    if (old.external != null && widget.external == null) unawaited(_run());
  }

  void _armStall() {
    _stall?.cancel();
    _stall = Timer(readerOpenStallLimit, () {
      if (!mounted || _outcome != null) return;
      _attempt++;
      logCompanionTextProblem('The text did not open in time');
      setState(() => _outcome = const ReaderOpenFailed('stalled'));
    });
  }

  Future<void> _run() async {
    final attempt = ++_attempt;
    setState(() {
      _outcome = null;
      _progress = null;
      _rebuilding = false;
    });
    _armStall();
    ReaderOpenOutcome outcome;
    try {
      outcome = await widget.open((fraction) {
        if (!mounted || attempt != _attempt) return;
        _armStall();
        setState(() {
          _rebuilding = true;
          _progress = fraction;
        });
      });
      // A failing opener is a failure state, never an exception in the tab.
    } on Object catch (e) {
      logCompanionTextProblem('The text did not open', e);
      outcome = const ReaderOpenFailed('threw');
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
    _stall?.cancel();
    setState(() => _outcome = outcome);
  }

  @override
  void dispose() {
    _attempt++;
    _stall?.cancel();
    super.dispose();
  }

  ReaderSlotState get _state {
    final external = widget.external;
    if (external != null) return external;
    return switch (_outcome) {
      null => _rebuilding ? ReaderConverting(_progress) : const ReaderLoading(),
      ReaderOpened() => const ReaderReady(),
      ReaderFileMissing() => ReaderMissing(
        widget.onFixMissingFile == null ? null : widget.missingFileAction,
      ),
      ReaderOpenFailed() => const ReaderFailed(),
    };
  }

  // Said once when the kind of state changes; "ready" only after a wait the
  // user was told about.
  void _announceChange(ReaderSlotState state) {
    final kind = state.runtimeType;
    final before = _announcedKind;
    _announcedKind = kind;
    if (before == null || before == kind || state is! ReaderReady) return;
    if (before == ReaderConverting || before == ReaderDownloading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) announceToScreenReader(context, ReaderStateText.ready);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    _announceChange(state);
    final outcome = _outcome;
    if (state is ReaderReady && outcome is ReaderOpened) {
      return ReaderView(
        source: outcome.source,
        appearance: widget.appearance,
        launcher: widget.launcher,
        initialLocation: _start,
        controller: widget.controller,
        onLocationChanged: widget.onLocationChanged,
        onChapterChanged: widget.onChapterChanged,
        onUserScroll: widget.onUserScroll,
        onUserNavigated: widget.onUserNavigated,
        onHearingThis: widget.onHearingThis,
        onListenFromHere: widget.onListenFromHere,
        onClearCorrections: widget.onClearCorrections,
        paragraphOffer: widget.paragraphOffer,
      );
    }
    // Clear of what lies over the lower part of the text.
    return SafeArea(
      child: ReaderStateView(
        state: state,
        onFix: widget.onFixMissingFile,
        onRetry: () => unawaited(_run()),
        onUnlink: widget.onUnlink,
      ),
    );
  }
}

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart'
    show logCompanionTextProblem;
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/player/text/auto_scroll/auto_scroll_providers.dart';
import 'package:golpo/features/player/text/auto_scroll/text_auto_scroll.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/chrome/listen_from_chapter.dart';
import 'package:golpo/features/player/text/chrome/paragraph_actions_providers.dart';
import 'package:golpo/features/player/text/chrome/passing_message.dart';
import 'package:golpo/features/player/text/chrome/reader_chrome_providers.dart';
import 'package:golpo/features/player/text/chrome/reader_chrome_text.dart';
import 'package:golpo/features/player/text/chrome/reader_contents_sheet.dart';
import 'package:golpo/features/player/text/chrome/reader_top_row.dart';
import 'package:golpo/features/player/text/chrome/state_icon_button.dart'
    show topRowTarget;
import 'package:golpo/features/player/text/follow_providers.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart'
    show followingAgain, followingEnded;
import 'package:golpo/features/player/text/reader/paragraph_actions.dart';
import 'package:golpo/features/player/text/reader/reader_boundary.dart';
import 'package:golpo/features/player/text/reader/reader_column.dart';
import 'package:golpo/features/player/text/reader/reader_highlight.dart';
import 'package:golpo/features/player/text/reader/reader_host.dart';
import 'package:golpo/features/player/text/reader/reader_placement.dart';
import 'package:golpo/features/player/text/reader/reader_source.dart';
import 'package:golpo/features/player/text/reader/reader_states.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/features/player/text/reader_appearance_providers.dart';
import 'package:golpo/features/player/text/reader_appearance_sheet.dart';
import 'package:golpo/features/settings/listening_controller.dart'
    show listeningEnabledProvider, listeningLanguageProvider;
import 'package:golpo/platform/external_links/external_link_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// The composed reader of one audiobook (add-companion-texts task 2.14): looks
// up the book's linked text, opens it through the real opener, restores and
// saves the reading position, applies the live appearance and shows the
// chrome (chapter title, Contents, Appearance) above `ReaderHost`.
//
// For the Cover / Text switch (task 2.15): put `ReaderScreenBody(bookId:)` in
// the text slot, nothing else is needed; give it the slot's bounded height
// (it is a Column with an Expanded reader). Do NOT wrap it in, or bind it to,
// the player's vertical drag-to-dismiss or any other vertical or horizontal
// drag recogniser: dismissal binds to the header only, and the text must own
// every vertical drag inside the slot.
//
// What lies over the lower part of the slot (the controls in portrait, task
// 2.33) is told by the bottom padding of the MediaQuery: the text goes on
// under it, everything else here stands above it.

/// Key of the state shown when no text is linked.
const readerNoTextKey = ValueKey('reader-no-text');

/// The most of the slot's height the chrome (title, indicator, notes and
/// the action) may take before it scrolls.
const double _chromeShare = 0.55;

/// The same while there is something to answer under the text, and the most
/// that part may take before it scrolls: the text always keeps the rest.
const double _chromeShareWithQuestion = 0.4;
const double _questionShare = 0.35;

/// The reader of the text linked to [bookId].
class ReaderScreenBody extends ConsumerWidget {
  const ReaderScreenBody({
    super.key,
    required this.bookId,
    this.textShown = true,
  });

  final String bookId;

  /// Whether the Text tab is showing (false while the cover is: the reader
  /// stays mounted offstage). Follow mode moves the reader only while shown.
  final bool textShown;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ReaderErrorBoundary(
    onUnlink: () => unawaited(unlinkFromReader(context, ref, bookId)),
    child: _content(ref),
  );

  Widget _content(WidgetRef ref) {
    final link = ref.watch(readerLinkProvider(bookId));
    return link.when(
      loading: () => const SafeArea(child: _Opening()),
      error: (_, _) => const SafeArea(child: _NoText()),
      data: (link) => link == null
          ? const SafeArea(child: _NoText())
          : _LinkedReader(
              key: ValueKey('reader-${link.textId}'),
              bookId: bookId,
              link: link,
              textShown: textShown,
            ),
    );
  }
}

/// Unlinks the text of [bookId] from the reader's failure state: asks Keep
/// file, Delete file or Cancel with the dialog of the Companion text card,
/// then unlinks through the card's port. The link watcher then returns the
/// player to Cover. Never throws; a refusal is logged by type only.
Future<void> unlinkFromReader(
  BuildContext context,
  WidgetRef ref,
  String bookId,
) async {
  try {
    final port = ref.read(companionTextCardPortProvider);
    final card = ref.read(companionCardStateProvider(bookId)).value;
    final text = switch (card) {
      CardLinked(:final text) || CardFileMissing(:final text) => text,
      _ => null,
    };
    final link = ref.read(readerLinkProvider(bookId)).value;
    final choice = await showUnlinkDialog(
      context,
      title: text?.title ?? link?.title ?? '',
      format: text?.formatLabel,
      sizeLabel: text?.sizeLabel,
    );
    if (choice == null) return;
    await port.unlink(bookId, choice);
  } on Object catch (e) {
    logCompanionTextProblem('Unlink from the reader failed', e);
  }
}

class _Opening extends StatelessWidget {
  const _Opening();

  @override
  Widget build(BuildContext context) => Center(
    child: Semantics(
      label: 'Opening text',
      child: const CircularProgressIndicator(),
    ),
  );
}

class _NoText extends StatelessWidget {
  const _NoText();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      key: readerNoTextKey,
      child: Padding(
        padding: const EdgeInsets.all(GolpoSpacing.screenPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(
                readerNoTextTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: GolpoSpacing.sm),
            const Text(readerNoTextDetail, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

class _LinkedReader extends ConsumerStatefulWidget {
  const _LinkedReader({
    super.key,
    required this.bookId,
    required this.link,
    required this.textShown,
  });

  final String bookId;
  final ReaderLink link;
  final bool textShown;

  @override
  ConsumerState<_LinkedReader> createState() => _LinkedReaderState();
}

class _LinkedReaderState extends ConsumerState<_LinkedReader>
    with WidgetsBindingObserver {
  final ReaderController _controller = ReaderController();
  ReaderTextSource? _source;
  ReaderPositionSession? _session;
  int? _chapter;
  int? _spoken;
  Timer? _announce;

  // Follow mode (task 3.11).
  late final TextFollowController _follow;
  ProviderSubscription<TextFollowController>? _keep;
  StreamSubscription<FollowJump>? _commands;
  StreamSubscription<TextFollowState>? _states;
  TextFollowState _followState = TextFollowState.initial;
  FollowJump? _pending;
  bool _draining = false;
  bool _followOpened = false;
  bool _restored = false;
  TextFollowLocation? _savedForFollow;
  bool _savedFree = false;
  bool? _lastFreeWritten;
  ReaderPositions? _positions;
  WordIndex? _wordIndex;
  ListeningTextSearch? _listeningSearch;

  /// False once the text has turned out to have nothing to search.
  bool _searchable = true;

  // Auto-scroll and the margin marker (task 3.21).
  late final TextAutoScroll _autoScroll;
  ProviderSubscription<AutoScrollPlayback?>? _playbackSub;

  /// Keeps the correction counts the clear actions name current.
  ProviderSubscription<AsyncValue<Map<int, int>>>? _countsSub;
  bool _reducedMotion = false;

  /// What is shown over the text for a few seconds.
  final PassingMessage _message = PassingMessage();

  /// The audio chapter without a text whose note was shown.
  int? _notedChapter;

  /// Bumped to open the text again (after the missing file was fixed).
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final provider = textFollowControllerProvider(widget.bookId);
    _follow = ref.read(provider);
    _keep = ref.listenManual(provider, (_, _) {});
    _followState = _follow.state;
    _commands = _follow.commands.listen(_onJump);
    _states = _follow.states.listen((state) {
      _announceIndicator(_followState.indicator, state.indicator);
      _followState = state;
      _rebuild();
    });
    _controller
      ..addListener(_drain)
      ..addListener(_readerChanged);
    _autoScroll = TextAutoScroll(
      bookId: widget.bookId,
      follow: _follow,
      reader: _controller,
      watcher: ref.read(autoScrollEstimateWatcherProvider),
      now: ref.read(autoScrollClockProvider),
      reducedMotion: () => _reducedMotion,
      onSeek: _endHighlight,
    );
    _countsSub = ref.listenManual(
      correctionCountsProvider(widget.bookId),
      (_, _) {},
    );
    _playbackSub = ref.listenManual(
      autoScrollPlaybackProvider(widget.bookId),
      (_, next) => _autoScroll.playbackChanged(next),
      fireImmediately: true,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(_LinkedReader old) {
    super.didUpdateWidget(old);
    if (old.textShown == widget.textShown) return;
    if (!widget.textShown) {
      _message.hide();
      _endHighlight(fade: false);
    }
    _syncShown();
  }

  void _rebuild() {
    if (!mounted) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller
      ..removeListener(_drain)
      ..removeListener(_readerChanged);
    unawaited(_commands?.cancel());
    unawaited(_states?.cancel());
    _keep?.close();
    _playbackSub?.close();
    _countsSub?.close();
    _autoScroll.dispose();
    _announce?.cancel();
    _message.dispose();
    // The reader reported its last place when it was deactivated.
    _safely(() => _session?.close());
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _autoScroll.resumed = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) return;
    _safely(() => _session?.flush(ReadingSaveTrigger.background));
  }

  /// Runs a saver call so that neither a throw nor a failed future leaves
  /// the reader (the position is a convenience, never worth a crash).
  void _safely(Future<void>? Function() call) {
    try {
      unawaited(
        call()?.catchError(
          (Object e) => logCompanionTextProblem('A position was not saved', e),
        ),
      );
    } on Object catch (e) {
      logCompanionTextProblem('A position was not saved', e);
    }
  }

  Future<ReaderOpenOutcome> _open(
    void Function(double? fraction) onProgress,
  ) async {
    final factory = await ref.read(readerOpenFactoryProvider.future);
    final outcome = await factory(widget.link.textId)(onProgress);
    if (outcome is ReaderOpened) {
      _source = outcome.source;
      unawaited(_loadIndex(outcome.source));
    }
    return outcome;
  }

  /// The word index the estimate is computed from, when the text has one.
  Future<void> _loadIndex(ReaderTextSource source) async {
    if (source is! WordIndexSource) {
      setState(() => _searchable = false);
      return;
    }
    try {
      final index = await (source as WordIndexSource).wordIndex();
      if (mounted && identical(_source, source)) {
        _autoScroll.indexReady(index);
        setState(() {
          _wordIndex = index;
          _listeningSearch = index != null && source is ListeningSearchSource
              ? (source as ListeningSearchSource).listeningSearch(index)
              : null;
          _searchable = _listeningSearch != null;
        });
      }
    } on Object catch (e) {
      logCompanionTextProblem('The word index is not available', e);
      if (mounted) setState(() => _searchable = false);
    }
  }

  Future<TextLocation> _restore(ReaderTextSource source) async {
    final positions = await ref.read(readerPositionsProvider.future);
    final at = await positions.restore(
      widget.bookId,
      widget.link.textId,
      source,
    );
    _positions = positions;
    try {
      _savedFree = await positions.savedWhileFree(widget.bookId);
    } on Object catch (e) {
      logCompanionTextProblem('The follow mark was not read', e);
      _savedFree = false;
    }
    _lastFreeWritten = _savedFree;
    _safely(() => _session?.close());
    _session = positions.session(widget.bookId, widget.link.textId, at);
    var start = at;
    try {
      _savedForFollow = TextFollowLocation(
        chapterIndex: at.chapterIndex,
        blockIndex: at.blockIndex,
        charOffset: at.charOffset,
      );
      _restored = true;
      _syncShown();
      // A jump the tab opening asked for is where the reader opens, so the
      // text does not open in one place and move at once.
      final pending = _pending;
      if (pending != null && pending.reason != FollowJumpReason.retarget) {
        _pending = null;
        start = pending.savedLocation == null
            ? TextLocation(chapterIndex: pending.textChapter)
            : at;
        _follow.jumpSettled(pending.id);
        // The reader opens where the jump says: the estimate is not known
        // yet, so a moving jump is followed by the landing at the estimate.
        _autoScroll.followJumpLanded(
          atEstimate: pending.savedLocation == null,
          landedAtEstimate: false,
        );
      }
    } on Object catch (e) {
      logCompanionTextProblem('Follow mode did not start', e);
    }
    if (mounted) {
      setState(() {
        _chapter = start.chapterIndex;
        _spoken = start.chapterIndex;
      });
    }
    return start;
  }

  /// Tells the follow machine the Text tab was shown or hidden.
  void _syncShown() {
    if (!_restored) return;
    if (widget.textShown && !_followOpened) {
      _followOpened = true;
      final saved = _savedForFollow;
      _savedForFollow = null;
      // With listening on, the text opens where the audio is, also when it was
      // left at a place the listener had scrolled to (LOC-607).
      _follow.textOpened(
        saved: saved,
        savedWhileFree: _savedFree && !ref.read(listeningEnabledProvider),
      );
      _autoScroll
        ..refollowed()
        ..shown = true;
    } else if (!widget.textShown && _followOpened) {
      _followOpened = false;
      _pending = null;
      _autoScroll.shown = false;
      _follow.textClosed();
    }
  }

  void _onJump(FollowJump jump) {
    _pending = jump;
    unawaited(_drain());
  }

  /// Carries out the waiting follow move once the reader can take it (never
  /// while it is loading, converting or has failed; it is tried again when
  /// the reader reports it is ready).
  Future<void> _drain() async {
    if (_draining || !mounted) return;
    _draining = true;
    try {
      while (mounted) {
        final jump = _pending;
        if (jump == null || !_controller.isReady) break;
        _pending = null;
        await _execute(jump);
      }
    } on Object catch (e) {
      logCompanionTextProblem('A follow move failed', e);
    } finally {
      _draining = false;
    }
  }

  Future<void> _execute(FollowJump jump) async {
    final saved = jump.savedLocation;
    var landedAtEstimate = false;
    try {
      if (saved != null) {
        await _controller.jumpTo(
          TextLocation(
            chapterIndex: saved.chapterIndex,
            blockIndex: saved.blockIndex,
            charOffset: saved.charOffset,
          ),
        );
      } else {
        // The estimated paragraph of the chapter, when it is known; else the
        // chapter start (the estimate then lands on the first sample).
        final at = _autoScroll.estimatedPositionFor(jump.audioChapter);
        landedAtEstimate = _autoScroll.estimateKnownFor(jump.audioChapter);
        var placed = false;
        if (at != null && at.chapter == jump.textChapter) {
          placed =
              await _controller.placeAt(
                chapter: at.chapter,
                block: at.block,
                fraction: at.blockFraction,
                anchor: kAutoScrollAnchor,
                animated: false,
              ) ==
              ReaderPlacement.finished;
        }
        if (!placed) {
          await _controller.jumpTo(
            TextLocation(chapterIndex: jump.textChapter),
          );
        }
      }
    } on Object catch (e) {
      logCompanionTextProblem('A follow move failed', e);
    }
    // The chrome says "Chapter N, title" once for a move it sees; a move the
    // follow machine did not mark as announced is not said at all, except the
    // jump of the user's own tap on the indicator, which the toggle cannot
    // describe: where the text went is said once.
    if (!jump.announce && jump.reason != FollowJumpReason.toggle) {
      _spoken = _controller.currentChapter ?? jump.textChapter;
    }
    if (mounted) {
      _follow.jumpSettled(jump.id);
      _autoScroll.followJumpLanded(
        atEstimate: saved == null,
        landedAtEstimate: landedAtEstimate,
      );
    }
  }

  void _onUserScroll(int? chapter) {
    _movedSinceAsked = true;
    _endHighlight();
    try {
      _pending = null;
      _autoScroll.userScrolled();
      _follow.readerScrolled(
        chapter ?? _controller.currentChapter ?? _chapter ?? 0,
        byUser: true,
      );
    } on Object catch (e) {
      logCompanionTextProblem('Follow mode missed a scroll', e);
    }
  }

  void _onUserNavigated(int chapter) {
    _movedSinceAsked = true;
    _endHighlight();
    try {
      _pending = null;
      _follow.userNavigated(chapter);
    } on Object catch (e) {
      logCompanionTextProblem('Follow mode missed a link', e);
    }
  }

  /// The user's own tap on the indicator is read by the toggle itself.
  bool _tapping = false;

  /// Following ending by a scroll or a link is said once, politely; the tap
  /// is not (the focused toggle reads its new state), and nothing is said
  /// while the Text tab is hidden.
  void _announceIndicator(FollowIndicator before, FollowIndicator now) {
    if (_tapping || !widget.textShown || !mounted) return;
    if (before.on && !now.on && now.enabled) {
      announceToScreenReader(
        context,
        _earStandsIn ? followingEnded : '${now.label}, off',
      );
    }
  }

  void _onIndicator() {
    try {
      _tapping = true;
      _follow.indicatorTapped();
      if (_follow.state.following) _autoScroll.refollowed();
    } on Object catch (e) {
      logCompanionTextProblem('The follow toggle failed', e);
    } finally {
      // The state arrives as a stream event, queued before this microtask.
      scheduleMicrotask(() => _tapping = false);
    }
  }

  /// The position button was tapped. Turning following on marks the paragraph
  /// the audio is estimated to be in, once the text is there.
  void _onPositionButton() {
    _endHighlight();
    _onIndicator();
    if (_follow.state.following) _markEstimate();
  }

  /// The note about an audio chapter without a text is shown once, when that
  /// chapter is reached; the red button keeps saying it.
  void _syncNote(String? note) {
    if (note == null) {
      _notedChapter = null;
      _message.hide(kFollowNoMatchNote);
      return;
    }
    final chapter = _followState.audioChapter;
    if (!widget.textShown || chapter == null || chapter == _notedChapter) {
      return;
    }
    _notedChapter = chapter;
    _say(note);
  }

  /// Shows [text] over the text for a few seconds and says it once.
  void _say(String text) {
    _message.show(context, text);
    announceToScreenReader(context, text);
  }

  /// The "Go to the estimated position" action of the indicator, or of the
  /// ear in its place (screen readers): turns following on and lands at the
  /// estimate, or, when it is already on, lands there again. Focus is never
  /// moved by the ticks. The ear is no toggle that could say its new state.
  void _goToEstimate() {
    final wasFree = !_follow.state.following;
    _backToAudio(_autoScroll.landNow);
    if (!wasFree || !_follow.state.following) return;
    if (_earStandsIn) {
      announceToScreenReader(context, followingAgain);
    } else {
      _markEstimate();
    }
  }

  /// Turns following on and goes to the estimated place; [following] is what
  /// to do when it is on already.
  void _backToAudio(VoidCallback following) {
    try {
      final now = _follow.state;
      final audio = now.audioChapter;
      if (now.following) {
        following();
      } else if (now.indicator.enabled) {
        _onIndicator();
      } else if (audio != null &&
          (_autoScroll.estimateFor(audio)?.hasEstimate ?? false)) {
        // A book without chapters has no match, but can have an estimate.
        _follow.listenFromChapter(audio);
        _autoScroll.landNow();
      }
    } on Object catch (e) {
      logCompanionTextProblem('The jump to the estimate failed', e);
    }
  }

  // ------------------------------------------ finding by listening (LOC-602)

  /// The ear is there and the position button is not (LOC-606): it brings the
  /// text back to the audio as well.
  bool _earStandsIn = false;

  /// The listener moved the text after "Find my place": it stays with them.
  bool _movedSinceAsked = false;

  /// "Find my place" was tapped. The text goes back to the audio at once and
  /// follows, whatever listening then comes to; what it finds corrects it.
  void _findAsked() {
    _movedSinceAsked = false;
    _endHighlight();
    _backToAudio(_autoScroll.landUnlessInZone);
  }

  /// "Find my place" found the place: turns following on, lands there once and
  /// marks the sentence with the last word that was heard.
  /// A place found by itself needs nothing here: the estimate changes, and the
  /// scroll policy decides as always.
  void _placeFound(HeardPlace place) {
    if (_movedSinceAsked) return;
    try {
      final audio = _follow.state.audioChapter;
      if (audio == null) return;
      _pending = null;
      _autoScroll.landAfterCorrection();
      // Also while following: a jump of the tap that still runs is over.
      _follow.listenFromChapter(audio);
      final index = _wordIndex;
      if (index == null) return;
      final before = index.chapters[place.chapter].startOfBlock(place.block);
      _autoScroll.whenArrived(
        () => _controller.highlight(
          ReaderHighlightTarget(
            chapter: place.chapter,
            block: place.block,
            word: place.word - before,
            sentence: true,
          ),
        ),
      );
    } on Object catch (e) {
      logCompanionTextProblem('The jump to the found place failed', e);
    }
  }

  // ------------------------------------------- marking the place (LOC-610)

  /// Marks the paragraph of the estimated place, once the text is there.
  void _markEstimate() => _autoScroll.whenArrived(() {
    final audio = _follow.state.audioChapter;
    final at = audio == null ? null : _autoScroll.estimatedPositionFor(audio);
    final index = _wordIndex;
    if (at == null || index == null) return false;
    final words = index.chapters[at.chapter].wordsInBlock(at.block);
    return _controller.highlight(
      ReaderHighlightTarget(
        chapter: at.chapter,
        block: at.block,
        word: (at.blockFraction * words).ceil().clamp(1, math.max(1, words)),
        sentence: false,
      ),
    );
  });

  /// Whatever was marked, or was going to be, is over: the listener went
  /// somewhere else, moved the audio or tapped again.
  void _endHighlight({bool fade = true}) {
    _autoScroll.forgetArrival();
    _controller.clearHighlight(fade: fade);
  }

  /// A landing was laid out. The rows are measured after the frame.
  void _readerChanged() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _autoScroll.readerSettled();
  });

  /// What can be searched by listening, or null while it cannot.
  ListeningText? _listeningText() {
    final index = _wordIndex;
    final search = _listeningSearch;
    final source = _source;
    final matches = ref.watch(followMatchesProvider(widget.bookId)).value;
    if (index == null || search == null || source == null || matches == null) {
      return null;
    }
    return ListeningText(
      textId: widget.link.textId,
      language:
          source.manifest.language ?? ref.watch(listeningLanguageProvider),
      index: index,
      matches: matches,
      search: search,
    );
  }

  bool _listening = false;

  /// "Listen from this chapter": sets following BEFORE the audio moves (so
  /// the audio chapter change that follows issues no second jump and the
  /// reader stays where it is), then asks the engine's chapter navigation to
  /// go to the start of [audioChapter]. The play state is the engine's to
  /// keep. Announced once, by the engine's landing chapter.
  Future<void> _listenFrom(int audioChapter) async {
    if (_listening) return;
    _listening = true;
    var moved = false;
    try {
      final port = ref.read(listenFromPortProvider);
      final announce = announcerFor(context);
      final loaded = await port.loadedBookId();
      if (!mounted) return;
      // The reader only shows the playing book's text; never move another.
      if (loaded != widget.bookId) return;
      _autoScroll.sendingAudio(audioChapter, 0);
      _follow.listenFromChapter(audioChapter);
      final text = await port.seekToChapter(audioChapter);
      moved = true;
      if (text != null) announce(text);
    } on Object catch (e) {
      logCompanionTextProblem('Listen from this chapter failed', e);
    } finally {
      _autoScroll.audioSent(failed: !moved);
      _listening = false;
    }
  }

  // ------------------------------------------------- paragraph actions (3.22)

  /// What the paragraph sheet offers for [place], from what is known now.
  ParagraphOffer _offerFor(TextLocation place) {
    final playback = ref.read(autoScrollPlaybackProvider(widget.bookId));
    final matches = ref.read(followMatchesProvider(widget.bookId)).value;
    final wholeBook = playback?.origin == AudioChapterOrigin.wholeBook;
    final audio = wholeBook ? 0 : matches?.audioFor(place.chapterIndex);
    final estimate = playback == null
        ? null
        : _autoScroll.estimateFor(playback.audioChapter);
    final wholeBookOff =
        wholeBook &&
        estimate != null &&
        estimate.reason == NoEstimateReason.wholeBookOff;
    // Mark: only inside the chapter that is playing.
    final ParagraphActionState hearing;
    if (playback == null) {
      hearing = const ParagraphActionState.disabled(hearingNeedsPlayback);
    } else if (!wholeBook && matches == null) {
      hearing = const ParagraphActionState.disabled(hearingMatchesNotReady);
    } else if (!wholeBook && audio != playback.audioChapter) {
      hearing = const ParagraphActionState.disabled(hearingOtherChapter);
    } else if (wholeBookOff) {
      hearing = const ParagraphActionState.disabled(hearingWholeBookOff);
    } else if (estimate == null) {
      hearing = const ParagraphActionState.disabled(hearingNoEstimate);
    } else if (estimate.kind == EstimateKind.startOnly) {
      hearing = const ParagraphActionState.disabled(hearingTooShort);
    } else if (!estimate.hasEstimate || estimate.space == null) {
      hearing = const ParagraphActionState.disabled(hearingNoEstimate);
    } else if (estimate.firstWordOfBlock(place.chapterIndex, place.blockIndex) <
        0) {
      hearing = const ParagraphActionState.disabled(hearingNoWords);
    } else {
      hearing = const ParagraphActionState.enabled();
    }
    // Listen: not offered where the text chapter has no audio.
    final ParagraphActionState listen;
    if (audio == null || wholeBookOff) {
      listen = const ParagraphActionState.hidden();
    } else if (playback == null) {
      listen = const ParagraphActionState.disabled(listenNeedsPlayback);
    } else if (_wordIndex == null) {
      listen = const ParagraphActionState.disabled(listenTextNotReady);
    } else {
      listen = const ParagraphActionState.enabled();
    }
    // Clear: the counts come from the stored points of this book.
    final counts =
        ref.read(correctionCountsProvider(widget.bookId)).value ??
        const <int, int>{};
    final inChapter = audio == null ? 0 : (counts[audio] ?? 0);
    final inBook = counts.values.fold<int>(0, (a, b) => a + b);
    final ParagraphActionState clearChapter = wholeBook
        ? const ParagraphActionState.hidden()
        : inChapter > 0
        ? const ParagraphActionState.enabled()
        : const ParagraphActionState.disabled(clearChapterNone);
    final ParagraphActionState clearBook = inBook > 0
        ? const ParagraphActionState.enabled()
        : const ParagraphActionState.disabled(clearBookNone);
    return ParagraphOffer(
      hearingThis: hearing,
      listenFromHere: listen,
      clearChapter: clearChapter,
      clearBook: clearBook,
    );
  }

  bool _clearing = false;

  /// "Clear corrections for this chapter / the whole book": asks first,
  /// naming how many corrections go and for what, then removes them. Only
  /// the stored points change: the estimate and the margin marker follow
  /// from the store by themselves, and the link, the text, the follow mode
  /// and the listening position are left as they are.
  Future<void> _clearCorrections(
    ParagraphChoice choice,
    TextLocation place,
  ) async {
    if (_clearing) return;
    _clearing = true;
    try {
      final announce = announcerFor(context);
      final wholeBookScope = choice == ParagraphChoice.clearBook;
      final playback = ref.read(autoScrollPlaybackProvider(widget.bookId));
      final matches = ref.read(followMatchesProvider(widget.bookId)).value;
      final bookIsOneChapter = playback?.origin == AudioChapterOrigin.wholeBook;
      final audio = bookIsOneChapter
          ? 0
          : matches?.audioFor(place.chapterIndex);
      final counts =
          ref.read(correctionCountsProvider(widget.bookId)).value ??
          const <int, int>{};
      final count = wholeBookScope
          ? counts.values.fold<int>(0, (a, b) => a + b)
          : (audio == null ? 0 : (counts[audio] ?? 0));
      if (count == 0) return;
      final sure = await showClearCorrectionsDialog(
        context,
        count: count,
        wholeBook: wholeBookScope,
      );
      if (!sure || !mounted) return;
      final store = await ref.read(correctionPointStoreProvider.future);
      var ok = true;
      try {
        if (wholeBookScope) {
          await store.clearBook(widget.bookId);
        } else {
          await store.clearChapter(widget.bookId, audio!);
        }
      } on Object catch (e) {
        ok = false;
        logCompanionTextProblem('Clearing the corrections failed', e);
      }
      if (!mounted) return;
      final text = !ok
          ? clearFailed
          : wholeBookScope
          ? clearedBook
          : clearedChapter;
      announce(text);
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
        );
    } on Object catch (e) {
      logCompanionTextProblem('Clearing the corrections failed', e);
    } finally {
      _clearing = false;
    }
  }

  bool _marking = false;

  /// "I'm hearing this": stores a correction point at the playback position
  /// now for the first word of the paragraph. The estimate, the marker and
  /// the auto-scroll follow from the stored point by themselves.
  Future<void> _hearingThis(TextLocation place) async {
    if (_marking) return;
    _marking = true;
    try {
      final announce = announcerFor(context);
      final offer = _offerFor(place);
      final playback = ref.read(autoScrollPlaybackProvider(widget.bookId));
      final estimate = playback == null
          ? null
          : _autoScroll.estimateFor(playback.audioChapter);
      if (offer.hearingThis is! ParagraphActionEnabled ||
          playback == null ||
          estimate == null ||
          estimate.space == null) {
        return;
      }
      final store = await ref.read(correctionPointStoreProvider.future);
      final outcome = await store.add(
        bookId: widget.bookId,
        audioChapter: playback.origin == AudioChapterOrigin.wholeBook
            ? 0
            : playback.audioChapter,
        audioMs: playback.positionMs,
        word: estimate.firstWordOfBlock(place.chapterIndex, place.blockIndex),
        chapter: estimate.space!,
        durationMs: playback.durationMs,
      );
      if (!mounted) return;
      final stored = outcome.status == CorrectionStatus.stored;
      if (stored && _follow.state.following) _autoScroll.refollowed();
      final text = stored ? hearingMarked : hearingNotMarked;
      announce(text);
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
        );
    } on Object catch (e) {
      logCompanionTextProblem('Marking the paragraph failed', e);
    } finally {
      _marking = false;
    }
  }

  /// "Listen from about here": moves the audio to the estimated time of the
  /// paragraph through the engine's position API (the play or pause state is
  /// the engine's to keep), turns following on and lets the reader land at
  /// the estimate once.
  Future<void> _listenFromHere(TextLocation place) async {
    if (_listening) return;
    _listening = true;
    var moved = false;
    try {
      final port = ref.read(paragraphActionsPortProvider);
      final announce = announcerFor(context);
      final loaded = await port.loadedBookId();
      if (!mounted || loaded != widget.bookId) return;
      final matches = ref.read(followMatchesProvider(widget.bookId)).value;
      final playback = ref.read(autoScrollPlaybackProvider(widget.bookId));
      final wholeBook = playback?.origin == AudioChapterOrigin.wholeBook;
      final audio = wholeBook ? 0 : matches?.audioFor(place.chapterIndex);
      final index = _wordIndex;
      if (audio == null || index == null) return;
      final facts = await port.chapterFacts(audio);
      if (!mounted || facts == null) return;
      final db = await ref.read(chapterEstimateSourceProvider.future);
      final estimate = await db.estimate(
        bookId: widget.bookId,
        audioChapter: audio,
        index: index,
        origin: facts.origin,
        durationMs: facts.durationMs,
        textChapter: wholeBook ? null : place.chapterIndex,
      );
      if (!mounted) return;
      final ms = estimate.msOfBlock(place.chapterIndex, place.blockIndex);
      if (ms < 0) {
        announce(listenNoEstimate);
        return;
      }
      // Following is set BEFORE the audio moves, as for "Listen from this
      // chapter": the audio chapter change that may follow issues no second
      // jump, and the next sample lands at the new estimate once.
      _autoScroll.sendingAudio(audio, ms);
      _follow.listenFromChapter(audio);
      await port.seekInChapter(audio, ms);
      moved = true;
      announce(listenAnnouncement);
    } on Object catch (e) {
      logCompanionTextProblem('Listen from about here failed', e);
    } finally {
      _autoScroll.audioSent(failed: !moved);
      _listening = false;
    }
  }

  void _onLocation(TextLocation location) {
    try {
      final free = !_follow.state.following;
      final positions = _positions;
      if (positions != null && free != _lastFreeWritten) {
        _lastFreeWritten = free;
        _safely(() => positions.setSavedWhileFree(widget.bookId, free: free));
      }
      _session?.update(location);
    } on Object catch (e) {
      logCompanionTextProblem('A position was not saved', e);
    }
  }

  void _onChapter(int chapter) {
    if (!mounted || chapter == _chapter) return;
    try {
      _follow.readerScrolled(chapter, byUser: false);
    } on Object catch (e) {
      logCompanionTextProblem('Follow mode missed a chapter', e);
    }
    setState(() => _chapter = chapter);
    // Said once, for the chapter a scroll comes to rest in, never for each
    // chapter a fling passes.
    _announce?.cancel();
    _announce = Timer(readerChapterAnnounceDelay, _speakChapter);
  }

  void _speakChapter() {
    final chapter = _chapter;
    if (!mounted || chapter == null || chapter == _spoken) return;
    // Nothing is said while the cover is showing.
    if (!widget.textShown) return;
    _spoken = chapter;
    announceToScreenReader(
      context,
      'Chapter ${chapter + 1}, ${_titleOf(chapter)}',
    );
  }

  String _titleOf(int chapter) {
    final chapters = _source?.manifest.chapters;
    if (chapters == null || chapter < 0 || chapter >= chapters.length) {
      return readerPlainTitle(widget.link.title);
    }
    final title = readerPlainTitle(chapters[chapter].title);
    return title.isEmpty ? 'Chapter ${chapter + 1}' : title;
  }

  String _chapterLabel(int? chapter) =>
      chapter == null ? '' : 'Chapter ${chapter + 1}, ${_titleOf(chapter)}';

  String get _shownTitle {
    final chapter = _chapter;
    if (chapter == null || _source == null) {
      return readerPlainTitle(widget.link.title);
    }
    return _titleOf(chapter);
  }

  void _openContents() {
    final source = _source;
    if (source == null) return;
    final entries = readerContentsOf(source.manifest);
    unawaited(
      showReaderContentsSheet(
        context,
        entries: entries,
        current: readerCurrentEntry(entries, _controller.location),
        chapterCount: source.manifest.chapters.length,
        onPick: (target) {
          _onUserNavigated(target.chapterIndex);
          unawaited(_controller.jumpTo(target));
        },
      ),
    );
  }

  /// True from the moment the fix of a missing file was started until the
  /// card says it ended: the slot then shows the download or the conversion
  /// the card reports, and opens the text again when it is done.
  bool _fixing = false;

  Future<void> _fixMissing() async {
    _fixing = true;
    try {
      final result = await ref
          .read(companionTextCardPortProvider)
          .fixMissingFile(widget.bookId);
      if (!mounted) return;
      // Done means started. A download or conversion the card already
      // reports is shown; otherwise the text is opened again at once (the
      // card's later states are still watched through [_fixing]).
      final card = ref.read(companionCardStateProvider(widget.bookId)).value;
      final running = card is CardDownloading || card is CardConverting;
      setState(() {
        if (result != CardActionResult.done) {
          _fixing = false;
        } else if (!running) {
          _attempt++;
        }
      });
    } on Object catch (e) {
      logCompanionTextProblem('Fixing the missing file failed', e);
      _fixing = false;
    }
  }

  void _cardChanged(CompanionCardState? before, CompanionCardState now) {
    if (!_fixing) return;
    if (now is CardDownloading || now is CardConverting) return;
    setState(() {
      _fixing = false;
      if (now is CardLinked) _attempt++;
    });
  }

  ReaderSlotState? _externalFor(CompanionCardState? card) {
    if (!_fixing) return null;
    return switch (card) {
      CardDownloading(:final fraction, :final label) => ReaderDownloading(
        fraction: fraction,
        label: label,
      ),
      CardConverting(:final fraction) => ReaderConverting(fraction),
      _ => null,
    };
  }

  /// The position button; what keeps its place until the matches are [known];
  /// or null while the ear stands in for it. An audio chapter without a text
  /// always has it: it is the one notice of that (task 2.31).
  Widget? _position({required bool known, required bool earWorks}) {
    final indicator = _followState.indicator;
    _earStandsIn = earWorks && (indicator.enabled || !known);
    if (_earStandsIn) return null;
    if (!known) return const SizedBox(width: topRowTarget);
    return FollowIndicatorButton(
      key: followIndicatorKey,
      indicator: indicator,
      onTap: _onPositionButton,
      onGoToEstimate: _goToEstimate,
      onExplain: () => _say(kFollowNoMatchNote),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appearance =
        ref.watch(readerAppearanceProvider).value ?? const ReaderAppearance();
    ref.listen(companionCardStateProvider(widget.bookId), (before, now) {
      final state = now.value;
      if (state != null) _cardChanged(before?.value, state);
    });
    final card = ref.watch(companionCardStateProvider(widget.bookId)).value;
    final fixLabel = card is CardFileMissing
        ? card.actionLabel
        : readerFixMissingFallback;
    // The indicator waits for the first answer about the matches, so it does
    // not flash "No matching text" while they are being worked out.
    final matchesKnown = ref
        .watch(followMatchesProvider(widget.bookId))
        .hasValue;
    final note = matchesKnown ? _followState.note : null;
    final offer = listenFromOffer(
      shown: _chapter,
      playing: _followState.audioChapter,
      matches: ref.watch(followMatchesProvider(widget.bookId)).value,
    );
    // Neither the playing audio chapter nor the text chapter in view has a
    // match: the red position button is the one notice (task 2.31).
    final bothUnmatched = note != null && offer is ListenFromUnmatched;
    if (note != null || _notedChapter != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncNote(note);
      });
    }
    final listeningOn = ref.watch(listeningEnabledProvider);
    return ListeningScope(
      bookId: widget.bookId,
      enabled: listeningOn,
      text: listeningOn ? _listeningText() : null,
      textSearchable: _searchable,
      textShown: widget.textShown,
      chapterLabel: _chapterLabel,
      message: _message,
      onAsked: _findAsked,
      onFound: _placeFound,
      onGoToEstimate: matchesKnown && _followState.indicator.enabled
          ? _goToEstimate
          : null,
      builder: (context, ear, under, {required earWorks}) => LayoutBuilder(
        builder: (context, box) {
          final media = MediaQuery.of(context);
          final open = box.maxHeight - media.padding.bottom;
          return Column(
            children: [
              // At large text sizes in a small slot the chrome may take at most
              // this share of the height and scrolls inside it, so the text is
              // never squeezed to nothing and nothing overflows.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: box.hasBoundedHeight
                      ? open *
                            (under == null
                                ? _chromeShare
                                : _chromeShareWithQuestion)
                      : double.infinity,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      // The chrome sits over the reading column, not at the far
                      // edges of a wide pane (task 2.17).
                      ReaderColumnFrame(
                        appearance: appearance,
                        child: ReaderTopRow(
                          title: _shownTitle,
                          onFullTitle: () =>
                              _message.show(context, _shownTitle),
                          ear: ear,
                          position: _position(
                            known: matchesKnown,
                            earWorks: earWorks,
                          ),
                          onContents: _source == null ? null : _openContents,
                          onAppearance: () =>
                              unawaited(showReaderAppearanceSheet(context)),
                        ),
                      ),
                      switch (offer) {
                        ListenFromAction(:final audioChapter) =>
                          ReaderColumnFrame(
                            appearance: appearance,
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(
                                start: GolpoSpacing.screenPadding,
                                end: GolpoSpacing.sm,
                              ),
                              child: ListenFromChapterButton(
                                key: listenFromChapterKey,
                                chapterLabel: _chapterLabel(_chapter),
                                onTap: () =>
                                    unawaited(_listenFrom(audioChapter)),
                              ),
                            ),
                          ),
                        ListenFromUnmatched() when bothUnmatched =>
                          const SizedBox.shrink(),
                        ListenFromUnmatched() => const FollowNote(
                          text: noMatchingAudioNote,
                          noteKey: noAudioNoteKey,
                        ),
                        ListenFromNothing() => const SizedBox.shrink(),
                      },
                    ],
                  ),
                ),
              ),
              Expanded(
                // With a question under the text it is that which ends above
                // what is covered, and the text ends above the question.
                child: MediaQuery(
                  data: under == null
                      ? media
                      : media.removePadding(removeBottom: true),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ReaderHost(
                        key: ValueKey('host-${widget.link.textId}-$_attempt'),
                        open: _open,
                        appearance: appearance,
                        launcher: ref.watch(externalLinkLauncherProvider),
                        controller: _controller,
                        initialLocation: _restore,
                        onLocationChanged: _onLocation,
                        onChapterChanged: _onChapter,
                        onUserScroll: _onUserScroll,
                        onUserNavigated: _onUserNavigated,
                        paragraphOffer: _offerFor,
                        onHearingThis: (place) =>
                            unawaited(_hearingThis(place)),
                        onListenFromHere: (place) =>
                            unawaited(_listenFromHere(place)),
                        onClearCorrections: (choice, place) =>
                            unawaited(_clearCorrections(choice, place)),
                        missingFileAction: fixLabel,
                        onFixMissingFile: () => unawaited(_fixMissing()),
                        onUnlink: () => unawaited(
                          unlinkFromReader(context, ref, widget.bookId),
                        ),
                        external: _externalFor(card),
                      ),
                      // Over the text, so that it never moves a line.
                      ReaderColumnFrame(
                        appearance: appearance,
                        child: SafeArea(
                          child: PassingMessageView(message: _message),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (under != null)
                SafeArea(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: box.hasBoundedHeight
                          ? open * _questionShare
                          : double.infinity,
                    ),
                    child: SingleChildScrollView(
                      child: ReaderColumnFrame(
                        appearance: appearance,
                        child: under,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

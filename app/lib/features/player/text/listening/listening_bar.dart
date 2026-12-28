import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart'
    show ChapterMatchSummary;
import 'package:golpo/features/companion_text/companion_text_composition.dart'
    show logCompanionTextProblem;
import 'package:golpo/features/companion_text/review/match_undo_bar.dart';
import 'package:golpo/features/companion_text/review/review_port.dart';
import 'package:golpo/features/companion_text/review/review_strings.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/text/chrome/passing_message.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';
import 'package:golpo/features/player/text/listening/listening_providers.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/features/settings/listening_text.dart'
    show
        listeningAllow,
        listeningDownloadNo,
        listeningDownloadQuestion,
        listeningDownloadQuestionAndroid,
        listeningDownloadYes,
        listeningLoading;
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// "Find my place" in the Text tab (locate-by-listening tasks 6.2 to 6.4). It
// feeds the listening service with the text and the tab, and hands out two
// parts: the ear for the top row, which shows the state, and what needs an
// answer, for the place under the text. Everything else it says goes by
// itself. It opens no dialog, never scrolls and never takes the focus.

/// Keys of the parts, for tests.
const listeningBarKey = ValueKey('listening-bar');
const listeningQuestionKey = ValueKey('listening-question');
const languageDataYesKey = ValueKey('listening-language-yes');
const languageDataNoKey = ValueKey('listening-language-no');
const chapterSuggestionKey = ValueKey('listening-suggestion');
const matchThisChapterKey = ValueKey('listening-match-chapter');
const suggestionNotNowKey = ValueKey('listening-not-now');

const double _minTarget = 48;

/// See the library comment.
class ListeningScope extends ConsumerStatefulWidget {
  /// The listening of [bookId]'s reader.
  const ListeningScope({
    required this.bookId,
    required this.enabled,
    required this.text,
    required this.textSearchable,
    required this.textShown,
    required this.chapterLabel,
    required this.message,
    required this.onAsked,
    required this.onFound,
    required this.onGoToEstimate,
    required this.builder,
    super.key,
  });

  final String bookId;

  /// The switch in Settings.
  final bool enabled;

  /// What can be searched; null while it is not known.
  final ListeningText? text;

  /// False when the text has turned out to have nothing to search.
  final bool textSearchable;

  /// Whether the Text tab is showing.
  final bool textShown;

  /// "Chapter 7, The Arrival" for text chapter 6.
  final String Function(int chapter) chapterLabel;

  /// Where the reasons are shown.
  final PassingMessage message;

  /// "Find my place" was chosen: brings the text back to the audio at once.
  /// Called on every tap, also while it listens already.
  final VoidCallback onAsked;

  /// It found the place: where the last word that was heard is.
  final ValueChanged<HeardPlace> onFound;

  /// Brings the text back without listening, for a screen reader; null while
  /// the audio chapter has no place in the text.
  final VoidCallback? onGoToEstimate;

  /// Builds the Text tab around [ear], null while listening is switched off,
  /// and [under], null while there is nothing to answer.
  /// [earWorks] is false when the ear cannot bring the text back: switched
  /// off, or not possible with this text or on this device. It stays true
  /// while that is not known yet.
  final Widget Function(
    BuildContext context,
    Widget? ear,
    Widget? under, {
    required bool earWorks,
  })
  builder;

  @override
  ConsumerState<ListeningScope> createState() => _ListeningScopeState();
}

class _ListeningScopeState extends ConsumerState<ListeningScope> {
  final FocusNode _find = FocusNode(debugLabel: findMyPlaceLabel);
  final FocusNode _bar = FocusNode(
    debugLabel: 'Listening',
    canRequestFocus: false,
    skipTraversal: true,
  );

  late final ProviderSubscription<AsyncValue<ListeningService?>> _services;
  ProviderSubscription<PlaybackState?>? _playback;
  PlaybackPlace _place = PlaybackPlace();
  ListeningService? _service;
  StreamSubscription<ListeningState>? _states;
  ListeningState _state = const ListeningState();
  bool _asking = false;

  /// What the ear shows while it neither listens nor is unavailable. It holds
  /// longer than the service's answer: until a seek or another chapter.
  EarState _ear = EarState.none;

  /// Why there is no place, for [EarState.notFound].
  String? _reason;

  /// The system asks for its permission or loads the language data.
  bool _preparing = false;

  /// What the listener has to answer first: language data or permission.
  ListeningProblem? _question;

  // "Match this chapter" and its Undo.
  bool _busy = false;
  MatchEdit? _edit;

  @override
  void initState() {
    super.initState();
    _services = ref.listenManual(
      listeningServiceProvider(widget.bookId),
      (_, next) => setState(() => _attach(next)),
    );
    _attach(_services.read());
  }

  @override
  void didUpdateWidget(ListeningScope old) {
    super.didUpdateWidget(old);
    if (old.textShown != widget.textShown) {
      _service?.textShown = widget.textShown;
      if (!widget.textShown) _edit = null;
    }
    final (a, b) = (old.text, widget.text);
    if (a?.textId != b?.textId) _forget();
    if (a?.textId != b?.textId ||
        a?.language != b?.language ||
        a?.matches != b?.matches ||
        !identical(a?.index, b?.index)) {
      _service?.textChanged(b);
    }
  }

  @override
  void dispose() {
    unawaited(_states?.cancel());
    _playback?.close();
    _services.close();
    _find.dispose();
    _bar.dispose();
    super.dispose();
  }

  void _attach(AsyncValue<ListeningService?> value) {
    final next = value.isLoading ? null : value.value;
    if (identical(next, _service)) return;
    unawaited(_states?.cancel());
    _playback?.close();
    _states = null;
    _playback = null;
    _service = next;
    _state = next?.state ?? const ListeningState();
    _edit = null;
    _forget();
    if (next == null) return;
    _states = next.states.listen(_changed);
    _place = PlaybackPlace();
    _playback = ref.listenManual(
      listeningPlaybackProvider,
      (_, state) => _played(state),
      fireImmediately: true,
    );
    next
      ..textChanged(widget.text)
      ..textShown = widget.textShown;
  }

  void _forget() {
    _ear = EarState.none;
    _reason = null;
    _question = null;
  }

  void _played(PlaybackState? state) {
    final moved = _place.movedTo(state, ref.read(playbackClockProvider).now());
    // Undo of a match belongs to the chapter it was offered in.
    final undoOver = _edit != null && _edit!.audio != state?.chapterIndex;
    if (!undoOver && (!moved || _ear == EarState.none)) return;
    setState(() {
      if (undoOver) _edit = null;
      if (moved) {
        _ear = EarState.none;
        _reason = null;
      }
    });
  }

  void _changed(ListeningState next) {
    if (!mounted) return;
    final before = _state.status;
    final status = next.status;
    final stopped =
        next.blocked == ListeningProblem.microphoneRisk &&
        _state.blocked != ListeningProblem.microphoneRisk;
    setState(() {
      _state = next;
      if (status is! ListeningIdle || next.suggestion != null) _edit = null;
      if (!identical(status, before)) _take(status);
    });
    if (stopped) unawaited(_stopForGood());
    if (identical(status, before)) return;
    if (status is ListeningNow) {
      widget.message.hide();
      if (widget.textShown) announceToScreenReader(context, listeningNowLabel);
    }
    // By itself only a changed place is worth a word; what was asked for is
    // said by [_ask].
    if (status is ListeningPlaceFound && !status.requested && status.changed) {
      announceToScreenReader(context, placeFoundLabel);
    }
  }

  /// Android only: a safeguard against the microphone ended listening on this
  /// device. The listener is told, also when nobody had asked, and the switch
  /// goes off, which takes the ear away (design D6).
  Future<void> _stopForGood() async {
    _say(listeningProblemText(ListeningProblem.microphoneRisk));
    try {
      await ref.read(listeningSwitchProvider.notifier).stopForGood();
    } on Object catch (e) {
      logCompanionTextProblem('Listening was not switched off', e);
    }
  }

  /// What [status] leaves behind when the service has forgotten it.
  void _take(ListeningStatus status) {
    switch (status) {
      case ListeningIdle():
        break;
      case ListeningNow():
        _question = null;
      case ListeningPlaceFound():
        _ear = EarState.found;
        _reason = null;
        _question = null;
      case ListeningNotSure():
        _notFound(placeNotSureLabel);
      case ListeningNotAvailable(problem: ListeningProblem.needsPermission)
          when _onAndroid:
        _notFound(microphoneNeededLabel);
      case ListeningNotAvailable(
        problem: final problem &&
            (ListeningProblem.needsDownload ||
                ListeningProblem.needsPermission),
      ):
        // Nothing was looked for yet: the ear waits for the answer.
        _question = problem;
      case ListeningNotAvailable(:final problem):
        _notFound(listeningProblemText(problem));
    }
  }

  bool get _onAndroid => ref.read(listeningOnAndroidProvider);

  void _notFound(String reason) {
    _ear = EarState.notFound;
    _reason = reason;
    _question = null;
  }

  /// The ear was tapped.
  void _tapped() {
    widget.onAsked();
    unawaited(_ask());
  }

  Future<void> _ask() async {
    final service = _service;
    if (service == null || _asking || _preparing) return;
    _asking = true;
    final offered = _state.suggestion;
    final announce = announcerFor(context);
    try {
      await service.findMyPlace();
      if (!mounted || !identical(service, _service)) return;
      final now = service.state;
      if (!identical(now, _state)) _changed(now);
      setState(() => _take(now.status));
      if (now.status case ListeningPlaceFound(requested: true, :final place)) {
        widget.onFound(place);
      }
      final suggestion = now.suggestion;
      final String? said;
      switch (now.status) {
        case ListeningPlaceFound():
          said = placeFoundLabel;
        case ListeningNotAvailable(problem: ListeningProblem.microphoneRisk):
          said = null; // [_stopForGood] has said it.
        case ListeningNotSure() || ListeningNotAvailable():
          said = _questionText ?? _reason;
          if (_question == null) _showReason();
        case _ when suggestion != null && !identical(suggestion, offered):
          // Heard, but not in the chapter that belongs to the audio.
          setState(() => _notFound(placeNotSureLabel));
          said = soundsLike(widget.chapterLabel(suggestion.textChapter));
        case _:
          said = null;
      }
      if (said != null && widget.textShown) announce(said);
    } on Object catch (e) {
      logCompanionTextProblem('Find my place failed', e);
    } finally {
      _asking = false;
    }
  }

  void _showReason() {
    final reason = _reason;
    if (reason != null && widget.textShown) {
      widget.message.show(context, reason);
    }
  }

  /// Shows [text] for a while and says it.
  void _say(String text) {
    if (!widget.textShown) return;
    widget.message.show(context, text);
    announceToScreenReader(context, text);
  }

  /// The listener agreed that the system loads the data of the text's
  /// language, or asks for its permission; then the place is looked for.
  Future<void> _prepare() async {
    final service = _service;
    if (service == null || _asking || _preparing) return;
    _keepFocus();
    // The yes goes on with what was asked for; a scroll after it counts.
    widget.onAsked();
    setState(() {
      _preparing = true;
      _question = null;
    });
    _say(listeningLoading);
    try {
      await service.prepareLanguage();
    } on Object catch (e) {
      logCompanionTextProblem('The language data was not loaded', e);
    }
    if (!mounted) return;
    setState(() => _preparing = false);
    widget.message.hide(listeningLoading);
    // Ready or not, this answers: with the place, or with what is missing.
    if (widget.textShown && identical(service, _service)) await _ask();
  }

  /// "Not now": the question is not put again until the listener chooses
  /// "Find my place" again.
  void _decline(ListeningProblem question) {
    _keepFocus();
    setState(() => _notFound(listeningProblemText(question)));
    announceToScreenReader(
      context,
      question == ListeningProblem.needsDownload
          ? languageDataNotLoaded
          : notAllowedNow,
    );
  }

  /// Keyboard focus does not get lost with the button that was just used.
  void _keepFocus() {
    if (_bar.hasFocus) _find.requestFocus();
  }

  void _notNow() {
    _keepFocus();
    _service?.refuseSuggestion();
    announceToScreenReader(context, notNowSaid);
  }

  Future<void> _match(ChapterSuggestion offered) => _editing(() async {
    final service = _service;
    final announce = announcerFor(context);
    final edit = await ref
        .read(chapterMatchReviewPortProvider)
        .setTextChapter(
          widget.bookId,
          offered.audioChapter,
          offered.textChapter,
        );
    // Stores the place that was heard for the new match.
    await service?.suggestionMatched(offered);
    if (!mounted) return;
    ref.invalidate(chapterMatchSummaryProvider(widget.bookId));
    _keepFocus();
    setState(() {
      _edit = edit;
      _ear = EarState.found;
      _reason = null;
    });
    announce('${MatchUndoBar.sentences(edit).join('. ')}.');
  }, failed: ChapterReviewText.saveFailed);

  Future<void> _undoMatch(MatchEdit edit) => _editing(() async {
    final announce = announcerFor(context);
    final snapshot = await ref
        .read(chapterMatchReviewPortProvider)
        .undo(widget.bookId, edit.undo);
    if (!mounted) return;
    ref.invalidate(chapterMatchSummaryProvider(widget.bookId));
    _keepFocus();
    setState(() {
      _edit = null;
      _ear = EarState.none;
    });
    announce(
      ChapterReviewText.undone(ChapterMatchSummary.fromSnapshot(snapshot).line),
    );
  }, failed: ChapterReviewText.undoFailed);

  Future<void> _editing(
    Future<void> Function() edit, {
    required String failed,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await edit();
    } on Object catch (e) {
      logCompanionTextProblem('A chapter match was not changed', e);
      if (!mounted) return;
      final expired = e is MatchEditException && _edit != null;
      if (expired) setState(() => _edit = null);
      _say(expired ? ChapterReviewText.undoExpired : failed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// What has to be answered first, or null.
  String? get _questionText => switch (_question) {
    ListeningProblem.needsDownload =>
      (_onAndroid
          ? listeningDownloadQuestionAndroid
          : listeningDownloadQuestion)(
        SearchStrings.languageName(widget.text?.language ?? ''),
      ),
    final question? => listeningProblemText(question),
    null => null,
  };

  /// Why it cannot listen here at all, or null; also null while that is not
  /// known yet.
  String? get _impossible {
    if (!widget.textSearchable) return textNotSearchable;
    if (_state.blocked case final blocked?) {
      return listeningProblemText(blocked);
    }
    final services = _services.read();
    return !services.isLoading && services.value == null
        ? listeningProblemText(ListeningProblem.notReady)
        : null;
  }

  /// Why it cannot listen now, or null.
  String? get _unavailable =>
      _impossible ??
      (_service == null || widget.text == null
          ? listeningProblemText(ListeningProblem.notReady)
          : null);

  Widget _earButton() {
    final unavailable = _unavailable;
    final (state, value, reason) = switch (_ear) {
      _ when _preparing => (EarState.working, listeningLoading, null),
      _ when _state.status is ListeningNow => (
        EarState.working,
        listeningNowLabel,
        null,
      ),
      _ when unavailable != null => (
        EarState.unavailable,
        unavailable,
        unavailable,
      ),
      EarState.found => (EarState.found, placeFoundLabel, null),
      EarState.notFound => (EarState.notFound, placeNotFoundLabel, _reason),
      _ => (EarState.none, placeNoneLabel, null),
    };
    return ListeningEar(
      state: state,
      value: value,
      focusNode: _find,
      onListen: unavailable == null ? _tapped : null,
      onGoToEstimate: widget.onGoToEstimate,
      onExplain: reason == null ? null : () => _say(reason),
    );
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    widget.enabled ? _earButton() : null,
    widget.enabled && _service != null ? _under() : null,
    earWorks: widget.enabled && _impossible == null,
  );

  Widget? _under() {
    final suggestion = _state.suggestion;
    final edit = _edit;
    final question = _question;
    final parts = [
      if (question != null) _questionPart(question),
      if (suggestion != null) _suggestion(suggestion),
      if (edit != null)
        MatchUndoBar(
          edit: edit,
          busy: _busy,
          onUndo: () => unawaited(_undoMatch(edit)),
          padding: const EdgeInsets.all(GolpoSpacing.sm),
        ),
    ];
    if (parts.isEmpty) return null;
    return Focus(
      key: listeningBarKey,
      focusNode: _bar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: GolpoSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [const Divider(height: 1), ...parts],
        ),
      ),
    );
  }

  Widget _questionPart(ListeningProblem question) => Column(
    key: listeningQuestionKey,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        container: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            GolpoSpacing.sm,
            GolpoSpacing.sm,
            GolpoSpacing.sm,
            0,
          ),
          child: Text(_questionText!),
        ),
      ),
      Wrap(
        spacing: GolpoSpacing.sm,
        children: [
          _button(
            key: languageDataYesKey,
            label: question == ListeningProblem.needsDownload
                ? listeningDownloadYes
                : listeningAllow,
            onPressed: () => unawaited(_prepare()),
          ),
          _button(
            key: languageDataNoKey,
            label: listeningDownloadNo,
            onPressed: () => _decline(question),
          ),
        ],
      ),
    ],
  );

  Widget _suggestion(ChapterSuggestion offered) {
    final label = widget.chapterLabel(offered.textChapter);
    return Column(
      key: chapterSuggestionKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: GolpoSpacing.sm),
            child: Text(soundsLike(label)),
          ),
        ),
        Wrap(
          spacing: GolpoSpacing.sm,
          children: [
            _button(
              key: matchThisChapterKey,
              label: matchThisChapterLabel,
              spoken: '$matchThisChapterLabel, $label',
              onPressed: _busy ? null : () => unawaited(_match(offered)),
            ),
            _button(
              key: suggestionNotNowKey,
              label: notNowLabel,
              spoken: '$notNowLabel, keep the chapter match',
              onPressed: _busy ? null : _notNow,
            ),
          ],
        ),
      ],
    );
  }

  Widget _button({
    required Key key,
    required String label,
    required VoidCallback? onPressed,
    String? spoken,
  }) => Semantics(
    container: true,
    button: true,
    enabled: onPressed != null,
    label: spoken ?? label,
    excludeSemantics: true,
    onTap: onPressed,
    child: TextButton(
      key: key,
      onPressed: onPressed,
      style: const ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(_minTarget, _minTarget)),
      ),
      child: Text(label),
    ),
  );
}

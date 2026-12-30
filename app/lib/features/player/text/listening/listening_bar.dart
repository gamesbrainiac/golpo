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
import 'package:golpo/features/library/import/import_lifecycle.dart'
    show appLifecycleProvider;
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/player/text/chrome/passing_message.dart';
import 'package:golpo/features/player/text/listening/listening_providers.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/features/settings/listening_text.dart'
    show
        listeningDownloadNo,
        listeningDownloadQuestion,
        listeningDownloadQuestionAndroid,
        listeningDownloadYes,
        listeningExplanation,
        listeningExplanationYes,
        listeningLanguageDeclined,
        listeningLoading,
        listeningOffer,
        listeningOfferYes,
        listeningStaysOff;
import 'package:golpo/platform/listening/speech_window_recogniser_provider.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// Finding the place by listening in the Text tab (locate-by-listening tasks
// 6.2, 6.3, 6.11 and 6.12). It feeds the listening service with the text and the
// tab, says when the place is sure, and hands out what needs an answer, for the
// place under the text. Why no place was found is only in Settings, "Last
// attempts". It opens no dialog, never scrolls and never takes the focus.
//
// Golpo's own question (design D9g) comes when the text of a book is first
// shown on a device that can listen to it, and again only when a yes of before
// has no permission here (a phone restored from another one, or Android's "only
// this time"). As soon as it is shown the switch counts as off until the answer
// is yes; it stays under the text while the player is open and does not come
// back when it was left without an answer.

/// Keys of the parts, for tests.
const listeningBarKey = ValueKey('listening-bar');
const listeningQuestionKey = ValueKey('listening-question');
const listeningOfferYesKey = ValueKey('listening-offer-yes');
const listeningOfferNoKey = ValueKey('listening-offer-no');
const languageDataYesKey = ValueKey('listening-language-yes');
const languageDataNoKey = ValueKey('listening-language-no');
const chapterSuggestionKey = ValueKey('listening-suggestion');
const matchThisChapterKey = ValueKey('listening-match-chapter');
const suggestionNotNowKey = ValueKey('listening-not-now');

const double _minTarget = 48;

/// The languages whose missing data was asked about since the app was started:
/// a question that was left without an answer does not come back.
final _askedAboutDataProvider = Provider<Set<String>>((ref) => {});

/// A question under the text with its two answers; the second is "Not now".
typedef _Question = ({
  String text,
  String yes,
  Key yesKey,
  VoidCallback onYes,
  Key noKey,
  VoidCallback onNo,
});

/// Where Golpo's own question stands.
enum _Offer {
  /// Not asked here.
  none,

  /// The question is under the text.
  asking,

  /// The answer was yes: the explanation, the permission and the language data
  /// follow, as [listeningSwitchProvider] says.
  accepted,
}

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
    required this.focusAfterwards,
    required this.onPlaceSure,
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

  /// Where it says what goes by itself.
  final PassingMessage message;

  /// What gets the focus when the button that had it goes.
  final FocusNode focusAfterwards;

  /// The place is sure after play or pause; [changed] when it was found just
  /// now, so that a new estimate is on its way.
  final void Function({required bool changed}) onPlaceSure;

  /// Builds the Text tab around [under], null while there is nothing to
  /// answer. [works] is false while listening is switched off or not possible
  /// with this text or on this device. It is true while that is not known yet.
  final Widget Function(
    BuildContext context,
    Widget? under, {
    required bool works,
  })
  builder;

  @override
  ConsumerState<ListeningScope> createState() => _ListeningScopeState();
}

class _ListeningScopeState extends ConsumerState<ListeningScope> {
  final FocusNode _bar = FocusNode(
    debugLabel: 'Listening',
    canRequestFocus: false,
    skipTraversal: true,
  );

  late final ProviderSubscription<AsyncValue<ListeningService?>> _services;
  ProviderSubscription<PlaybackState?>? _playback;
  ListeningService? _service;
  StreamSubscription<ListeningState>? _states;
  ListeningState _state = const ListeningState();

  /// The system asks for its permission or loads the language data.
  bool _preparing = false;

  /// The question about language data was put here ...
  bool _dataAsked = false;

  /// ... or is not put, because it was left without an answer before.
  bool _dataLeft = false;

  _Offer _offer = _Offer.none;

  /// Read here, because `ref` is gone when the text is closed.
  late final ListeningSwitchController _switch = ref.read(
    listeningSwitchProvider.notifier,
  );

  /// The text the device is being asked about, or was and cannot listen to.
  (String textId, String language)? _supportAsked;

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
    if (a?.textId != b?.textId) _dataAsked = _dataLeft = false;
    if (a?.textId != b?.textId ||
        a?.language != b?.language ||
        a?.matches != b?.matches ||
        !identical(a?.index, b?.index)) {
      _service?.textChanged(b);
    }
  }

  @override
  void dispose() {
    if (_offer == _Offer.accepted) {
      // Not while the tree is taken down.
      unawaited(Future.microtask(_switch.leaveQuestion));
    }
    unawaited(_states?.cancel());
    _playback?.close();
    _services.close();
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
    _dataAsked = _dataLeft = false;
    if (next == null) return;
    _states = next.states.listen(_changed);
    _playback = ref.listenManual(
      listeningPlaybackProvider,
      (_, state) => _played(state),
      fireImmediately: true,
    );
    next
      ..textChanged(widget.text)
      ..textShown = widget.textShown;
  }

  void _played(PlaybackState? state) {
    // Undo of a match belongs to the chapter it was offered in.
    if (_edit == null || _edit!.audio == state?.chapterIndex) return;
    setState(() => _edit = null);
  }

  void _changed(ListeningState next) {
    if (!mounted) return;
    final before = _state;
    final asked = _question;
    final status = identical(next.status, before.status) ? null : next.status;
    final offered = identical(next.suggestion, before.suggestion)
        ? null
        : next.suggestion;
    final found = status is ListeningPlaceSure && status.changed;
    setState(() {
      _state = next;
      if (found || offered != null) _edit = null;
      _noteDataQuestion();
    });
    if (next.blocked == ListeningProblem.microphoneRisk &&
        before.blocked != ListeningProblem.microphoneRisk) {
      unawaited(_stopForGood());
    }
    if (!widget.textShown) return;
    // Nobody asked, so only what has changed or needs an answer is worth a
    // word.
    if (found) announceToScreenReader(context, placeFoundLabel);
    if (offered != null) {
      announceToScreenReader(
        context,
        soundsLike(widget.chapterLabel(offered.textChapter)),
      );
    }
    final question = _question;
    if (question != null && question != asked) {
      announceToScreenReader(context, _dataQuestion);
    }
    if (status is ListeningPlaceSure && status.pressed) {
      widget.onPlaceSure(changed: status.changed);
    }
  }

  /// Android only: a safeguard against the microphone ended listening on this
  /// device. The listener is told, and the switch goes off (design D6).
  Future<void> _stopForGood() async {
    _say(listeningProblemText(ListeningProblem.microphoneRisk));
    try {
      await ref.read(listeningSwitchProvider.notifier).stopForGood();
    } on Object catch (e) {
      logCompanionTextProblem('Listening was not switched off', e);
    }
  }

  bool get _onAndroid => ref.read(listeningOnAndroidProvider);

  /// Shows [text] for a while and says it.
  void _say(String text) {
    if (!widget.textShown) return;
    widget.message.show(context, text);
    announceToScreenReader(context, text);
  }

  // ------------------------------------------------- Golpo's question (D9g)

  /// Whether the question may be put now: the text is there and showing, the
  /// app is in front, and no dialog lies over it.
  bool _mayOffer(BuildContext context) =>
      widget.textShown &&
      widget.text != null &&
      widget.textSearchable &&
      _offer == _Offer.none &&
      ref.read(listeningSwitchShownProvider) &&
      ref.read(appLifecycleProvider) == AppLifecycleState.resumed &&
      (ModalRoute.isCurrentOf(context) ?? true);

  /// Puts Golpo's question when its time has come. Called after each build:
  /// everything it depends on is watched there.
  Future<void> _maybeOffer() async {
    if (!mounted || !_mayOffer(context)) return;
    final now = ref.read(listeningSwitchProvider).value;
    if (now == null || now.step != ListeningStep.idle) return;
    if (now.unasked) {
      final text = widget.text!;
      final about = (text.textId, text.language);
      if (_supportAsked == about) return;
      _supportAsked = about;
      final support = await ref
          .read(speechWindowRecogniserProvider)
          .support(text.language);
      if (!mounted || _supportAsked != about) return;
      switch (support) {
        case SpeechSupport.ready ||
            SpeechSupport.needsPermission ||
            SpeechSupport.needsDownload:
          break;
        case SpeechSupport.permissionRefused ||
            SpeechSupport.languageUnsupported ||
            SpeechSupport.deviceUnsupported ||
            SpeechSupport.microphoneRisk:
          return;
      }
      _supportAsked = null;
      if (!_mayOffer(context) ||
          !(ref.read(listeningSwitchProvider).value?.unasked ?? false)) {
        // Something came between: once more when it has gone.
        return setState(() {});
      }
    } else if (!now.on || _state.blocked != ListeningProblem.needsPermission) {
      return;
    }
    setState(() => _offer = _Offer.asking);
    announceToScreenReader(context, listeningOffer);
    await _switching(_switch.questionShown);
  }

  Future<void> _acceptOffer() => _answering(
    () => _switch.turnOnFor(
      widget.text?.language ?? ref.read(listeningLanguageProvider),
    ),
  );

  void _refuseOffer() {
    _keepFocus();
    setState(() => _offer = _Offer.none);
    _say(listeningStaysOff);
  }

  /// Carries out one answer, and says the question that follows, or how it
  /// ended.
  Future<void> _answering(Future<void> Function() answer) async {
    _keepFocus();
    setState(() => _offer = _Offer.accepted);
    await _switching(answer);
    if (!mounted) return;
    widget.message.hide(listeningLoading);
    final now = ref.read(listeningSwitchProvider).value;
    final question = now == null ? null : _offered(now)?.text;
    if (question != null) {
      if (widget.textShown) announceToScreenReader(context, question);
      return;
    }
    setState(() => _offer = _Offer.none);
    if (now?.on ?? false) return;
    _say(
      now?.problem == ListeningSwitchProblem.permissionRefused
          ? listeningProblemText(ListeningProblem.permissionRefused)
          : listeningStaysOff,
    );
  }

  Future<void> _switching(Future<void> Function() change) async {
    try {
      await change();
    } on Object catch (e) {
      logCompanionTextProblem('The listening switch was not changed', e);
    }
  }

  /// What of Golpo's question waits for an answer now.
  _Question? _offered(ListeningSwitchState? now) => switch (_offer) {
    _Offer.none => null,
    // Turned on in Settings meanwhile.
    _Offer.asking when now?.on ?? false => null,
    _Offer.asking => (
      text: listeningOffer,
      yes: listeningOfferYes,
      yesKey: listeningOfferYesKey,
      onYes: () => unawaited(_acceptOffer()),
      noKey: listeningOfferNoKey,
      onNo: _refuseOffer,
    ),
    _Offer.accepted => switch (now?.step) {
      ListeningStep.explaining => (
        text: listeningExplanation,
        yes: listeningExplanationYes,
        yesKey: listeningOfferYesKey,
        onYes: () {
          _say(listeningLoading);
          unawaited(_answering(() => _switch.answerExplanation(yes: true)));
        },
        noKey: listeningOfferNoKey,
        onNo: () =>
            unawaited(_answering(() => _switch.answerExplanation(yes: false))),
      ),
      ListeningStep.asking => (
        text: _dataQuestion,
        yes: listeningDownloadYes,
        yesKey: languageDataYesKey,
        onYes: () {
          _say(listeningLoading);
          unawaited(_answering(() => _switch.answerDownload(yes: true)));
        },
        noKey: languageDataNoKey,
        onNo: () =>
            unawaited(_answering(() => _switch.answerDownload(yes: false))),
      ),
      _ => null,
    },
  };

  // ------------------------------------------------ the data of a language

  /// The listener agreed that the system loads the data of the text's
  /// language; then the service looks for the place.
  Future<void> _prepare() async {
    final service = _service;
    if (service == null || _preparing) return;
    _keepFocus();
    setState(() => _preparing = true);
    _say(listeningLoading);
    ListeningProblem? problem = ListeningProblem.failed;
    try {
      problem = await service.prepareLanguage();
    } on Object catch (e) {
      logCompanionTextProblem('The language data was not loaded', e);
    }
    if (!mounted) return;
    setState(() => _preparing = false);
    widget.message.hide(listeningLoading);
    if (problem == null || !identical(service, _service)) return;
    if (problem == ListeningProblem.needsDownload) {
      // The question is back, so that it can be tried again. The service's own
      // state may arrive a moment later.
      if (widget.textShown) announceToScreenReader(context, _dataQuestion);
    } else {
      _say(listeningProblemText(problem));
    }
  }

  /// "Not now" to the language data. While Golpo's first question is being
  /// answered listening is off, and Settings says how to turn it on. When
  /// listening is on already, the no counts for this language only: the
  /// estimate serves there and listening goes on for the others (design D9g,
  /// LOC-613). Either way Golpo never asks again by itself.
  Future<void> _decline() async {
    _keepFocus();
    final language = widget.text?.language;
    final now = ref.read(listeningSwitchProvider).value;
    if (language != null && _offer == _Offer.none && (now?.on ?? false)) {
      await _switching(() => _switch.declineLanguage(language));
      if (!mounted) return;
      setState(() {});
      _say(
        listeningLanguageDeclined(
          SearchStrings.languageName(language) ?? language,
        ),
      );
      return;
    }
    ref.read(_askedAboutDataProvider).remove(language);
    await _switching(_switch.turnOff);
    if (mounted) _say(listeningStaysOff);
  }

  /// Notes that the question about the data is put, or that it was left
  /// without an answer since the app was started.
  void _noteDataQuestion() {
    final language = widget.text?.language;
    if (_state.blocked != ListeningProblem.needsDownload ||
        language == null ||
        _dataAsked ||
        _dataLeft) {
      return;
    }
    _dataAsked = ref.read(_askedAboutDataProvider).add(language);
    _dataLeft = !_dataAsked;
  }

  /// Keyboard focus does not get lost with the button that was just used.
  void _keepFocus() {
    if (_bar.hasFocus) widget.focusAfterwards.requestFocus();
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
    setState(() => _edit = edit);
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
    setState(() => _edit = null);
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

  /// The language data the listener has to answer about, or null.
  ListeningProblem? get _question =>
      _state.blocked == ListeningProblem.needsDownload &&
          !_dataLeft &&
          !_preparing &&
          !_declined
      ? ListeningProblem.needsDownload
      : null;

  /// The listener said no to the data of this text's language while listening
  /// was on.
  /// Not known yet counts as declined: the question waits for the answer.
  bool get _declined =>
      ref
          .read(listeningDeclinedProvider)
          .value
          ?.contains(widget.text?.language) ??
      true;

  String get _dataQuestion =>
      (_onAndroid
      ? listeningDownloadQuestionAndroid
      : listeningDownloadQuestion)(
        SearchStrings.languageName(widget.text?.language ?? ''),
      );

  /// Whether it can listen here; also true while that is not known yet.
  bool get _possible {
    final services = _services.read();
    return widget.textSearchable &&
        _state.blocked == null &&
        (services.isLoading || services.value != null);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(listeningDeclinedProvider);
    final now = ref.watch(listeningSwitchShownProvider)
        ? ref.watch(listeningSwitchProvider).value
        : null;
    if (now != null &&
        _offer == _Offer.none &&
        (now.unasked || _state.blocked == ListeningProblem.needsPermission)) {
      ref.watch(appLifecycleProvider);
      ModalRoute.isCurrentOf(context);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_maybeOffer()),
      );
    }
    final offered = _offered(now);
    return widget.builder(
      context,
      offered != null
          ? _frame([_questionPart(offered)])
          : widget.enabled && _service != null
          ? _under()
          : null,
      works: widget.enabled && _possible,
    );
  }

  Widget? _under() {
    final suggestion = _state.suggestion;
    final edit = _edit;
    final parts = [
      if (_question != null)
        _questionPart((
          text: _dataQuestion,
          yes: listeningDownloadYes,
          yesKey: languageDataYesKey,
          onYes: () => unawaited(_prepare()),
          noKey: languageDataNoKey,
          onNo: () => unawaited(_decline()),
        )),
      if (suggestion != null) _suggestion(suggestion),
      if (edit != null)
        MatchUndoBar(
          edit: edit,
          busy: _busy,
          onUndo: () => unawaited(_undoMatch(edit)),
          padding: const EdgeInsets.all(GolpoSpacing.sm),
        ),
    ];
    return parts.isEmpty ? null : _frame(parts);
  }

  Widget _frame(List<Widget> parts) => Focus(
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

  Widget _questionPart(_Question question) => _QuestionPart(
    key: listeningQuestionKey,
    text: question.text,
    answers: [
      _button(
        key: question.yesKey,
        label: question.yes,
        onPressed: question.onYes,
      ),
      _button(
        key: question.noKey,
        label: listeningDownloadNo,
        onPressed: question.onNo,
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

/// How much height there is under the text for a question.
class QuestionRoom extends InheritedWidget {
  const QuestionRoom({required this.height, required super.child, super.key});

  final double height;

  /// Without the line above the question; infinite when nobody said.
  static double _of(BuildContext context) {
    final room = context.dependOnInheritedWidgetOfExactType<QuestionRoom>();
    return (room?.height ?? double.infinity) - 1;
  }

  @override
  bool updateShouldNotify(QuestionRoom old) => old.height != height;
}

/// A question whose answers stay in view: a text that is too long scrolls
/// above them. Where there is no room for that, all of it scrolls with what is
/// around it.
class _QuestionPart extends StatefulWidget {
  const _QuestionPart({required this.text, required this.answers, super.key});

  final String text;
  final List<Widget> answers;

  @override
  State<_QuestionPart> createState() => _QuestionPartState();
}

class _QuestionPartState extends State<_QuestionPart> {
  final ScrollController _scroll = ScrollController();

  /// The text does not fit, so the keyboard needs a way to scroll it.
  bool _long = false;

  @override
  void didUpdateWidget(_QuestionPart old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text && _scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _measured(ScrollMetricsNotification now) {
    final long = now.metrics.maxScrollExtent > 0;
    if (long != _long) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _long = long);
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    // Two lines of text, and the answers, which large text puts in two rows.
    final least =
        scaler.scale(48) + (scaler.scale(1) > 1.3 ? 2 : 1) * _minTarget;
    final room = QuestionRoom._of(context);
    final pinned = room.isFinite && room >= least;
    final text = Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          GolpoSpacing.sm,
          GolpoSpacing.sm,
          GolpoSpacing.sm,
          0,
        ),
        child: Text(widget.text),
      ),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: pinned ? room : double.infinity),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (pinned)
            Flexible(
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: _measured,
                child: Scrollbar(
                  controller: _scroll,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _scroll,
                    primary: false,
                    child: Focus(
                      canRequestFocus: _long,
                      skipTraversal: !_long,
                      child: Builder(
                        builder: (context) => DecoratedBox(
                          position: DecorationPosition.foreground,
                          decoration: BoxDecoration(
                            border: Focus.of(context).hasPrimaryFocus
                                ? Border.all(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                    width: 2,
                                  )
                                : null,
                          ),
                          child: text,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            )
          else
            text,
          Wrap(spacing: GolpoSpacing.sm, children: widget.answers),
        ],
      ),
    );
  }
}

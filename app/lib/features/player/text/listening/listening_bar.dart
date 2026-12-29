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
import 'package:golpo/features/player/text/chrome/passing_message.dart';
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

// Finding the place by listening in the Text tab (locate-by-listening tasks
// 6.2, 6.3 and 6.11). It feeds the listening service with the text and the tab,
// says when the place is sure, and hands out what needs an answer, for the
// place under the text. Why no place was found is only in Settings, "Last
// attempts". It opens no dialog, never scrolls and never takes the focus.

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

  /// "Not now" was the answer to [_question]: it is not put again.
  bool _declined = false;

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
    if (a?.textId != b?.textId) _declined = false;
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
    _declined = false;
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
      announceToScreenReader(context, _questionFor(question));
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

  /// The listener agreed that the system loads the data of the text's
  /// language, or asks for its permission; then the service looks for the
  /// place.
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
    // The question is back, or it cannot be asked again. The service's own
    // state may arrive a moment later.
    if (_asks(problem)) {
      if (widget.textShown) {
        announceToScreenReader(context, _questionFor(problem));
      }
    } else {
      _say(listeningProblemText(problem));
    }
  }

  /// "Not now": the question is not put again while this reader is open.
  void _decline(ListeningProblem question) {
    _keepFocus();
    setState(() => _declined = true);
    announceToScreenReader(
      context,
      question == ListeningProblem.needsDownload
          ? languageDataNotLoaded
          : notAllowedNow,
    );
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

  /// What the listener has to answer first, or null.
  ListeningProblem? get _question => switch (_state.blocked) {
    final problem? when !_declined && !_preparing && _asks(problem) => problem,
    _ => null,
  };

  /// Whether [problem] is a question: language data or permission. On Android
  /// only the switch in Settings asks for the permission (design D6).
  bool _asks(ListeningProblem problem) =>
      problem == ListeningProblem.needsDownload ||
      problem == ListeningProblem.needsPermission && !_onAndroid;

  String _questionFor(ListeningProblem problem) =>
      problem == ListeningProblem.needsDownload
      ? (_onAndroid
            ? listeningDownloadQuestionAndroid
            : listeningDownloadQuestion)(
          SearchStrings.languageName(widget.text?.language ?? ''),
        )
      : listeningProblemText(problem);

  /// Whether it can listen here; also true while that is not known yet.
  bool get _possible {
    final services = _services.read();
    return widget.textSearchable &&
        _state.blocked == null &&
        (services.isLoading || services.value != null);
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    widget.enabled && _service != null ? _under() : null,
    works: widget.enabled && _possible,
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
          child: Text(_questionFor(question)),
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

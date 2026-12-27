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
import 'package:golpo/features/player/text/listening/listening_providers.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';
import 'package:golpo/features/settings/listening_text.dart'
    show
        listeningAllow,
        listeningDownloadNo,
        listeningDownloadQuestion,
        listeningDownloadYes,
        listeningLoading;
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// "Find my place" under the text (locate-by-listening tasks 6.2 and 6.3). It
// feeds the listening service with the text and the tab, shows the service's
// state, and tells the reader when a place that was asked for is there. It
// opens no dialog, never scrolls and never takes the focus.

/// Keys of the parts, for tests.
const listeningBarKey = ValueKey('listening-bar');
const findMyPlaceKey = ValueKey('find-my-place');
const listeningMessageKey = ValueKey('listening-message');
const placeUndoKey = ValueKey('listening-undo');
const languageDataYesKey = ValueKey('listening-language-yes');
const languageDataNoKey = ValueKey('listening-language-no');
const chapterSuggestionKey = ValueKey('listening-suggestion');
const matchThisChapterKey = ValueKey('listening-match-chapter');
const suggestionNotNowKey = ValueKey('listening-not-now');

const double _minTarget = 48;

/// See the library comment.
class ListeningBar extends ConsumerStatefulWidget {
  /// The bar of [bookId]'s reader.
  const ListeningBar({
    required this.bookId,
    required this.text,
    required this.textShown,
    required this.chapterLabel,
    required this.onAsked,
    required this.onFound,
    super.key = listeningBarKey,
  });

  final String bookId;

  /// What can be searched.
  final ListeningText text;

  /// Whether the Text tab is showing.
  final bool textShown;

  /// "Chapter 7, The Arrival" for text chapter 6.
  final String Function(int chapter) chapterLabel;

  /// "Find my place" was chosen.
  final VoidCallback onAsked;

  /// It found the place.
  final VoidCallback onFound;

  @override
  ConsumerState<ListeningBar> createState() => _ListeningBarState();
}

class _ListeningBarState extends ConsumerState<ListeningBar> {
  final FocusNode _find = FocusNode(debugLabel: 'Find my place');
  final FocusNode _bar = FocusNode(
    debugLabel: 'Listening',
    canRequestFocus: false,
    skipTraversal: true,
  );

  late final ProviderSubscription<AsyncValue<ListeningService?>> _services;
  ListeningService? _service;
  StreamSubscription<ListeningState>? _states;
  ListeningState _state = const ListeningState();
  bool _asking = false;

  /// The system asks for its permission or loads the language data.
  bool _preparing = false;

  /// "Not now" to the language data: the question is not put again until the
  /// listener chooses "Find my place" again.
  bool _declined = false;

  // "Match this chapter" and its Undo.
  bool _busy = false;
  MatchEdit? _edit;
  String? _problem;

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
  void didUpdateWidget(ListeningBar old) {
    super.didUpdateWidget(old);
    if (old.textShown != widget.textShown) {
      _service?.textShown = widget.textShown;
      if (!widget.textShown) {
        _edit = null;
        _problem = null;
      }
    }
    final (a, b) = (old.text, widget.text);
    if (a.textId != b.textId ||
        a.language != b.language ||
        a.matches != b.matches ||
        !identical(a.index, b.index)) {
      _service?.textChanged(b);
    }
  }

  @override
  void dispose() {
    unawaited(_states?.cancel());
    _services.close();
    _find.dispose();
    _bar.dispose();
    super.dispose();
  }

  void _attach(AsyncValue<ListeningService?> value) {
    final next = value.isLoading ? null : value.value;
    if (identical(next, _service)) return;
    unawaited(_states?.cancel());
    _states = null;
    _service = next;
    _state = next?.state ?? const ListeningState();
    if (next == null) return;
    _states = next.states.listen(_changed);
    next
      ..textChanged(widget.text)
      ..textShown = widget.textShown;
  }

  void _changed(ListeningState next) {
    if (!mounted) return;
    final before = _state.status;
    setState(() {
      _state = next;
      if (next.status is! ListeningIdle || next.suggestion != null) {
        _edit = null;
        _problem = null;
      }
    });
    // By itself only a changed place is worth a word; what was asked for is
    // said by [_ask].
    final status = next.status;
    if (status is ListeningPlaceFound &&
        !status.requested &&
        status.canUndo &&
        !identical(status, before)) {
      announceToScreenReader(context, placeFoundLabel);
    }
  }

  Future<void> _ask() async {
    final service = _service;
    if (service == null || _asking || _preparing) return;
    _asking = true;
    if (_declined) setState(() => _declined = false);
    final announce = announcerFor(context);
    widget.onAsked();
    try {
      await service.findMyPlace();
      if (!mounted || !identical(service, _service)) return;
      final now = service.state;
      if (now.status case ListeningPlaceFound(requested: true)) {
        widget.onFound();
      }
      final said = _messageOf(now) ?? _lineOf(now.suggestion);
      if (said != null && widget.textShown) announce(said);
    } on Object catch (e) {
      logCompanionTextProblem('Find my place failed', e);
    } finally {
      _asking = false;
    }
  }

  /// The listener agreed that the system loads the data of the text's
  /// language, or asks for its permission; then the place is looked for.
  Future<void> _prepare() async {
    final service = _service;
    if (service == null || _asking || _preparing) return;
    _keepFocus();
    setState(() => _preparing = true);
    try {
      await service.prepareLanguage();
    } on Object catch (e) {
      logCompanionTextProblem('The language data was not loaded', e);
    }
    if (!mounted) return;
    setState(() => _preparing = false);
    // Ready or not, this answers: with the place, or with what is missing.
    if (widget.textShown && identical(service, _service)) await _ask();
  }

  void _decline() {
    _keepFocus();
    setState(() => _declined = true);
    announceToScreenReader(context, languageDataNotLoaded);
  }

  /// Keyboard focus does not get lost with the button that was just used.
  void _keepFocus() {
    if (_bar.hasFocus) _find.requestFocus();
  }

  Future<void> _undo() async {
    final service = _service;
    if (service == null) return;
    final announce = announcerFor(context);
    _keepFocus();
    try {
      if (await service.undo()) announce(placeUndone);
    } on Object catch (e) {
      logCompanionTextProblem('The place was not taken back', e);
    }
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
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await edit();
    } on Object catch (e) {
      logCompanionTextProblem('A chapter match was not changed', e);
      if (!mounted) return;
      final expired = e is MatchEditException && _edit != null;
      final problem = expired ? ChapterReviewText.undoExpired : failed;
      setState(() {
        _problem = problem;
        if (expired) _edit = null;
      });
      announceToScreenReader(context, problem);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _messageOf(ListeningState state) => switch (state.status) {
    _ when _preparing => listeningLoading,
    ListeningIdle() => switch (state.blocked) {
      final blocked? => listeningProblemText(blocked),
      null => null,
    },
    ListeningNow() => listeningNowLabel,
    ListeningPlaceFound() => placeFoundLabel,
    ListeningNotSure() => placeNotSureLabel,
    ListeningNotAvailable(problem: ListeningProblem.needsDownload)
        when !_declined =>
      listeningDownloadQuestion(
        SearchStrings.languageName(widget.text.language),
      ),
    ListeningNotAvailable(:final problem) => listeningProblemText(problem),
  };

  String? _lineOf(ChapterSuggestion? offered) => offered == null
      ? null
      : soundsLike(widget.chapterLabel(offered.textChapter));

  /// The buttons that belong to the message.
  List<Widget> _answers() {
    if (_preparing) return const [];
    return switch (_state.status) {
      ListeningPlaceFound(canUndo: true) => [
        _button(
          key: placeUndoKey,
          label: placeUndoLabel,
          spoken: placeUndoSpoken,
          onPressed: () => unawaited(_undo()),
        ),
      ],
      ListeningNotAvailable(problem: ListeningProblem.needsDownload)
          when !_declined =>
        [
          _button(
            key: languageDataYesKey,
            label: listeningDownloadYes,
            onPressed: () => unawaited(_prepare()),
          ),
          _button(
            key: languageDataNoKey,
            label: listeningDownloadNo,
            onPressed: _decline,
          ),
        ],
      ListeningNotAvailable(problem: ListeningProblem.needsPermission) => [
        _button(
          key: languageDataYesKey,
          label: listeningAllow,
          onPressed: () => unawaited(_prepare()),
        ),
      ],
      _ => const [],
    };
  }

  @override
  Widget build(BuildContext context) {
    // Undo of a match belongs to the chapter it was offered in.
    ref.listen(listeningPlaybackProvider.select((p) => p?.chapterIndex), (
      _,
      chapter,
    ) {
      if (_edit != null && _edit!.audio != chapter) {
        setState(() => _edit = null);
      }
    });
    if (_service == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final message = _messageOf(_state);
    final suggestion = _state.suggestion;
    final edit = _edit;
    return Focus(
      focusNode: _bar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: GolpoSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Divider(height: 1),
            Wrap(
              spacing: GolpoSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _button(
                  key: findMyPlaceKey,
                  label: findMyPlaceLabel,
                  icon: Icons.hearing,
                  focusNode: _find,
                  value: _preparing || _state.status is ListeningNow
                      ? message
                      : null,
                  onPressed: _state.blocked == null
                      ? () => unawaited(_ask())
                      : null,
                ),
                if (message != null)
                  Semantics(
                    container: true,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: GolpoSpacing.sm,
                        vertical: GolpoSpacing.xs,
                      ),
                      child: Text(
                        message,
                        key: listeningMessageKey,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ),
                ..._answers(),
              ],
            ),
            if (suggestion != null) _suggestion(suggestion),
            if (edit != null)
              MatchUndoBar(
                edit: edit,
                busy: _busy,
                onUndo: () => unawaited(_undoMatch(edit)),
                padding: const EdgeInsets.all(GolpoSpacing.sm),
              ),
            if (_problem case final problem?)
              Padding(
                padding: const EdgeInsets.all(GolpoSpacing.sm),
                child: Text(problem, style: theme.textTheme.bodyMedium),
              ),
          ],
        ),
      ),
    );
  }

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
    String? value,
    IconData? icon,
    FocusNode? focusNode,
  }) => Semantics(
    container: true,
    button: true,
    enabled: onPressed != null,
    label: spoken ?? label,
    value: value,
    excludeSemantics: true,
    onTap: onPressed,
    child: TextButton(
      key: key,
      focusNode: focusNode,
      onPressed: onPressed,
      style: const ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(_minTarget, _minTarget)),
      ),
      child: icon == null
          ? Text(label)
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 20),
                const SizedBox(width: GolpoSpacing.sm),
                Flexible(child: Text(label)),
              ],
            ),
    ),
  );
}

/// The Review chapter matches screen (add-companion-texts task 3.9, spec
/// "Manual correction screen"): one row per AUDIO chapter with its matched
/// text chapter, "to check" and "Changed by you" markers, a picker per row
/// (no dragging anywhere) and "Reset to automatic" with a confirmation.
///
/// The summary sentence is the card's: [ChapterMatchSummary.fromSnapshot].
/// Edits go through the matcher (which serialises them); the row being saved
/// is disabled, the card's summary is refreshed and every change is announced
/// once, politely. Later chapters move with a corrected one (task 3.28): a bar
/// above the footer says how many and offers Undo. It has no time limit; it
/// stays until the next change, a reset or leaving the screen. A correction the
/// chapter lengths suggest stands under the summary (task 3.31). The screen only reads and edits stored matches: no timers,
/// no polling; a change underneath (re-match) loads again and keeps the
/// scroll position.
library;

import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/review/chapter_picker_sheet.dart';
import 'package:golpo/features/companion_text/review/match_undo_bar.dart';
import 'package:golpo/features/companion_text/review/review_port.dart';
import 'package:golpo/features/companion_text/review/review_strings.dart';
import 'package:golpo/features/companion_text/shift/shift_suggestion.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

export 'package:golpo/features/companion_text/review/match_undo_bar.dart'
    show chapterMatchesUndoBarKey, chapterMatchesUndoKey;

/// Keys for tests.
const chapterMatchesListKey = ValueKey('chapter-matches-list');
const chapterMatchesSummaryKey = ValueKey('chapter-matches-summary');
const chapterMatchesResetKey = ValueKey('chapter-matches-reset');
const chapterMatchesResetReasonKey = ValueKey('chapter-matches-reset-reason');
const chapterMatchesRetryKey = ValueKey('chapter-matches-retry');
const chapterMatchesErrorKey = ValueKey('chapter-matches-error');
const chapterMatchesResetDialogKey = ValueKey('chapter-matches-reset-dialog');
const chapterMatchesResetCancelKey = ValueKey('chapter-matches-reset-cancel');
const chapterMatchesResetConfirmKey = ValueKey('chapter-matches-reset-confirm');
const chapterMatchesNoticeKey = ValueKey('chapter-matches-notice');

/// Key of the row of audio chapter [index] (0-based).
ValueKey<String> chapterMatchRowKey(int index) =>
    ValueKey('chapter-match-row:$index');

const double _minTarget = 48;

class ChapterMatchesScreen extends ConsumerStatefulWidget {
  const ChapterMatchesScreen({required this.bookId, super.key});

  final String bookId;

  @override
  ConsumerState<ChapterMatchesScreen> createState() =>
      _ChapterMatchesScreenState();
}

class _ChapterMatchesScreenState extends ConsumerState<ChapterMatchesScreen> {
  MatchSnapshot? _snapshot;
  ChapterReviewHeader? _header;
  int _dropped = 0;
  bool _loading = true;
  bool _failed = false;
  bool _noText = false;
  final Set<int> _saving = {};
  bool _resetting = false;
  bool _undoing = false;
  bool _dismissing = false;

  /// The last edit, while it can be undone.
  MatchEdit? _lastEdit;
  StreamSubscription<void>? _changes;
  int _loadGeneration = 0;

  /// The summary: where focus goes after a reset, since the row the user
  /// was on is no longer the point.
  final FocusNode _summaryFocus = FocusNode(
    debugLabel: 'chapter-matches-summary',
    skipTraversal: true,
  );

  ChapterMatchReviewPort get _port => ref.read(chapterMatchReviewPortProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _changes = _port
        .changes(widget.bookId)
        .listen((_) => unawaited(_load(quiet: true)), onError: (Object _) {});
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    _summaryFocus.dispose();
    super.dispose();
  }

  void _say(String message) {
    if (mounted) announceToScreenReader(context, message);
  }

  /// Loads the matches. [quiet]: a refresh under a shown list (no spinner, an
  /// error keeps the list).
  Future<void> _load({bool quiet = false}) async {
    final generation = ++_loadGeneration;
    if (!quiet) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    try {
      final result = await _port.load(widget.bookId);
      final header = _header ?? await _headerOrBlank();
      if (!mounted || generation != _loadGeneration) return;
      final snapshot = result.snapshot;
      setState(() {
        _loading = false;
        _failed = false;
        _noText = snapshot == null;
        _snapshot = snapshot ?? _snapshot;
        _header = header;
        final edit = _lastEdit;
        if (edit != null &&
            (snapshot == null || !edit.undo.fits(snapshot.stored))) {
          _lastEdit = null;
        }
        if (result.droppedCount > 0) _dropped = result.droppedCount;
      });
      if (result.droppedCount > 0) _say(result.droppedNotice!);
    } on Object {
      if (!mounted || generation != _loadGeneration) return;
      if (quiet && _snapshot != null) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<ChapterReviewHeader> _headerOrBlank() async {
    try {
      return await _port.header(widget.bookId);
    } on Object {
      return const ChapterReviewHeader(bookTitle: '');
    }
  }

  /// The card behind this screen follows every change.
  void _refreshCard() => ref.invalidate(chapterMatchSummaryProvider);

  String _summaryLine(MatchSnapshot snapshot) =>
      ChapterMatchSummary.fromSnapshot(snapshot, droppedCount: _dropped).line;

  String? _textTitle(MatchSnapshot snapshot, int? text) {
    final titles = snapshot.stored.meta?.textTitles;
    if (text == null || titles == null || text >= titles.length) return null;
    return titles[text];
  }

  Future<void> _pick(MatchSnapshot snapshot, int audio) async {
    final titles = snapshot.stored.meta?.textTitles ?? const <String>[];
    final choice = await showChapterPicker(
      context,
      audio: audio,
      rows: snapshot.rows,
      textTitles: titles,
    );
    if (choice == null || !mounted) return;
    final current = snapshot.rows[audio].text;
    if (choice.text == current && snapshot.rows[audio].manual) return;
    await _edit(snapshot, audio, choice.text);
  }

  /// The suggested correction, unless the shown matches are newer.
  ShiftSuggestion? _suggestion(MatchSnapshot snapshot) {
    final s = ref.watch(shiftSuggestionProvider(widget.bookId)).value;
    return s != null && s.fits(snapshot.stored) ? s : null;
  }

  Future<void> _dismissShift() async {
    if (_dismissing) return;
    setState(() => _dismissing = true);
    try {
      await ref.read(shiftSuggestionPortProvider).dismiss(widget.bookId);
      if (!mounted) return;
      ref.invalidate(shiftSuggestionProvider(widget.bookId));
      _say(ShiftText.dismissed);
      _summaryFocus.requestFocus();
    } on Object {
      if (mounted) _showProblem(ShiftText.dismissFailed);
    } finally {
      if (mounted) setState(() => _dismissing = false);
    }
  }

  /// Saves one correction: the user's own, or [suggested].
  Future<void> _edit(
    MatchSnapshot before,
    int audio,
    int? text, {
    ShiftSuggestion? suggested,
  }) async {
    if (!_saving.add(audio)) return;
    setState(() {});
    try {
      final edit = suggested != null
          ? await ref
                .read(shiftSuggestionPortProvider)
                .apply(widget.bookId, suggested)
          : text == null
          ? await _port.setNoMatch(widget.bookId, audio)
          : await _port.setTextChapter(widget.bookId, audio, text);
      if (!mounted) return;
      setState(() {
        _snapshot = edit.snapshot;
        _noText = false;
        _lastEdit = edit;
      });
      _refreshCard();
      if (suggested != null) _summaryFocus.requestFocus();
      final lost = edit.lost;
      final parts = [
        ChapterReviewText.changedTo(audio + 1, _textTitle(edit.snapshot, text)),
        if (edit.movedLater > 0) ChapterReviewText.movedLater(edit.movedLater),
        if (lost.length == 1 && edit.undo.before[lost.single].text == text)
          ChapterReviewText.lostChapter(lost.single + 1)
        else if (lost.isNotEmpty)
          ChapterReviewText.lostCount(lost.length),
        _summaryLine(edit.snapshot),
        ChapterReviewText.undoWhere,
      ];
      _say(parts.join('. '));
    } on MatchEditException catch (e) {
      if (!mounted) return;
      final message = switch (e.problem) {
        MatchEditProblem.textChapterTaken => ChapterReviewText.taken(
          _manualHolder(before, text),
        ),
        MatchEditProblem.suggestionExpired => ShiftText.expired,
        _ => ChapterReviewText.saveFailed,
      };
      _showProblem(message);
      if (e.problem != MatchEditProblem.textChapterTaken) {
        unawaited(_load(quiet: true));
      }
    } on Object {
      if (!mounted) return;
      _showProblem(ChapterReviewText.saveFailed);
    } finally {
      _saving.remove(audio);
      if (mounted) setState(() {});
    }
  }

  Future<void> _undo() async {
    final edit = _lastEdit;
    if (edit == null || _undoing || _saving.isNotEmpty) return;
    setState(() => _undoing = true);
    try {
      final snapshot = await _port.undo(widget.bookId, edit.undo);
      if (!mounted) return;
      setState(() {
        _snapshot = snapshot;
        _lastEdit = null;
      });
      _refreshCard();
      _say(ChapterReviewText.undone(_summaryLine(snapshot)));
      _summaryFocus.requestFocus();
    } on MatchEditException {
      if (!mounted) return;
      setState(() => _lastEdit = null);
      _showProblem(ChapterReviewText.undoExpired);
      unawaited(_load(quiet: true));
    } on Object {
      if (mounted) _showProblem(ChapterReviewText.undoFailed);
    } finally {
      if (mounted) setState(() => _undoing = false);
    }
  }

  int? _manualHolder(MatchSnapshot snapshot, int? text) {
    if (text == null) return null;
    final holder = _snapshot?.rows ?? snapshot.rows;
    for (final r in holder) {
      if (r.text == text && r.manual) return r.audio + 1;
    }
    return null;
  }

  void _showProblem(String message) {
    _say(message);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: ExcludeSemantics(child: Text(message))));
  }

  Future<void> _reset(MatchSnapshot snapshot) async {
    final manual = snapshot.rows.where((r) => r.manual).length;
    if (manual == 0 || _resetting) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => _ResetDialog(manual: manual),
    );
    if (ok != true || !mounted) return;
    setState(() => _resetting = true);
    try {
      final result = await _port.reset(widget.bookId);
      if (!mounted) return;
      final fresh = result.snapshot;
      setState(() {
        _snapshot = fresh ?? _snapshot;
        _dropped = 0;
        _lastEdit = null;
      });
      if (fresh != null) {
        _refreshCard();
        _say(ChapterReviewText.resetDone(_summaryLine(fresh)));
        _summaryFocus.requestFocus();
      }
    } on Object {
      if (mounted) _showProblem(ChapterReviewText.resetFailed);
    } finally {
      if (mounted) setState(() => _resetting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    return Scaffold(
      appBar: AppBar(title: const Text(ChapterReviewText.title)),
      body: SafeArea(child: _body(context, snapshot)),
    );
  }

  Widget _body(BuildContext context, MatchSnapshot? snapshot) {
    if (snapshot == null) {
      if (_loading) {
        return const Center(child: CircularProgressIndicator());
      }
      return _Message(
        key: chapterMatchesErrorKey,
        text: _noText ? ChapterReviewText.noText : ChapterReviewText.loadFailed,
        onRetry: _noText ? null : () => unawaited(_load()),
      );
    }
    final rows = snapshot.rows;
    final manual = rows.where((r) => r.manual).length;
    final summary = ChapterMatchSummary.fromSnapshot(
      snapshot,
      droppedCount: _dropped,
    );
    return Column(
      children: [
        if (_failed)
          _Message(
            key: chapterMatchesErrorKey,
            text: ChapterReviewText.loadFailed,
            onRetry: () => unawaited(_load()),
          ),
        Expanded(
          child: CustomScrollView(
            key: chapterMatchesListKey,
            slivers: [
              SliverToBoxAdapter(
                child: _Header(
                  header: _header,
                  summary: summary,
                  snapshot: snapshot,
                  focus: _summaryFocus,
                ),
              ),
              if (_suggestion(snapshot) case final s?)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: ShiftSuggestionLine(
                      suggestion: s,
                      busy: _dismissing || _undoing || _saving.isNotEmpty,
                      onApply: () => unawaited(
                        _edit(snapshot, s.audio, s.text, suggested: s),
                      ),
                      onDismiss: () => unawaited(_dismissShift()),
                    ),
                  ),
                ),
              SliverList.builder(
                itemCount: snapshot.noChapters ? 0 : rows.length,
                itemBuilder: (context, i) {
                  final row = rows[i];
                  final audioTitles =
                      snapshot.stored.meta?.audioTitles ?? const <String>[];
                  return _Row(
                    key: chapterMatchRowKey(i),
                    number: i + 1,
                    audioTitle: i < audioTitles.length ? audioTitles[i] : '',
                    textTitle: _textTitle(snapshot, row.text),
                    uncertain: row.text != null && row.uncertain,
                    manual: row.manual,
                    saving: _saving.contains(i),
                    onTap: () => unawaited(_pick(snapshot, i)),
                    onUndo: _lastEdit?.audio == i
                        ? () => unawaited(_undo())
                        : null,
                  );
                },
              ),
            ],
          ),
        ),
        if (_lastEdit case final edit?)
          MatchUndoBar(
            edit: edit,
            busy: _undoing || _saving.isNotEmpty,
            onUndo: () => unawaited(_undo()),
          ),
        _Footer(
          manual: manual,
          busy: _resetting,
          onReset: () => unawaited(_reset(snapshot)),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.onRetry, super.key});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(text, textAlign: TextAlign.center),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            FilledButton(
              key: chapterMatchesRetryKey,
              onPressed: onRetry,
              style: const ButtonStyle(
                minimumSize: WidgetStatePropertyAll(
                  Size(_minTarget, _minTarget),
                ),
              ),
              child: const Text(ChapterReviewText.retry),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Book and text titles, the card's summary sentence and the state notes.
class _Header extends StatelessWidget {
  const _Header({
    required this.header,
    required this.summary,
    required this.snapshot,
    required this.focus,
  });

  final FocusNode focus;
  final ChapterReviewHeader? header;
  final ChapterMatchSummary summary;
  final MatchSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final noChapters = snapshot.noChapters;
    final explanations = [
      if (noChapters) ChapterReviewText.noChaptersExplained,
      if (!noChapters && snapshot.overLimit)
        ChapterReviewText.overLimit
      else if (!noChapters && snapshot.summary.orderOnly)
        ChapterReviewText.orderOnly,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            container: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (header?.bookTitle case final book? when book.isNotEmpty)
                  Text(
                    CompanionCardText.clip(book),
                    style: theme.textTheme.titleMedium,
                  ),
                if (header?.textTitle case final text?)
                  Text(CompanionCardText.clip(text)),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Focus(
            focusNode: focus,
            child: Semantics(
              key: chapterMatchesSummaryKey,
              container: true,
              liveRegion: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(summary.line, style: theme.textTheme.titleSmall),
                  for (final note in summary.notes) Text(note),
                  for (final note in explanations) Text(note),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.number,
    required this.audioTitle,
    required this.textTitle,
    required this.uncertain,
    required this.manual,
    required this.saving,
    required this.onTap,
    required this.onUndo,
    super.key,
  });

  final int number;
  final String audioTitle;
  final String? textTitle;
  final bool uncertain;
  final bool manual;
  final bool saving;
  final VoidCallback onTap;

  /// Undoes the change made on this row, when it is the last one.
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sentence = ChapterReviewText.rowSentence(
      number: number,
      audioTitle: audioTitle,
      textTitle: textTitle,
      uncertain: uncertain,
      manual: manual,
    );
    return Semantics(
      container: true,
      button: true,
      enabled: !saving,
      label: saving ? '$sentence, ${ChapterReviewText.saving}' : sentence,
      hint: ChapterReviewText.changeHint,
      excludeSemantics: true,
      onTap: saving ? null : onTap,
      customSemanticsActions: {
        const CustomSemanticsAction(label: ChapterReviewText.undoAction):
            ?onUndo,
      },
      child: Material(
        color: uncertain
            ? scheme.tertiaryContainer.withValues(alpha: 0.5)
            : Colors.transparent,
        child: InkWell(
          onTap: saving ? null : onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _minTarget + 8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$number. ${CompanionCardText.clip(audioTitle)}',
                          style: theme.textTheme.titleSmall,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          textTitle == null
                              ? ChapterReviewText.notMatched
                              : CompanionCardText.clip(textTitle!),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: textTitle == null
                              ? theme.textTheme.bodyMedium?.copyWith(
                                  fontStyle: FontStyle.italic,
                                )
                              : theme.textTheme.bodyMedium,
                        ),
                        if (uncertain || manual)
                          Wrap(
                            spacing: 12,
                            children: [
                              if (uncertain)
                                const _Marker(
                                  Icons.error_outline,
                                  ChapterReviewText.toCheck,
                                ),
                              if (manual)
                                const _Marker(
                                  Icons.edit_outlined,
                                  ChapterReviewText.changedByYou,
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  if (saving)
                    const Padding(
                      padding: EdgeInsets.only(left: 8, top: 4),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.only(left: 8, top: 4),
                      child: Icon(Icons.chevron_right),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Marker extends StatelessWidget {
  const _Marker(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurface;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 4),
        Text(text, style: theme.textTheme.labelMedium?.copyWith(color: color)),
      ],
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.manual,
    required this.busy,
    required this.onReset,
  });

  final int manual;
  final bool busy;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final enabled = manual > 0 && !busy;
    return Material(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              button: true,
              enabled: enabled,
              label: manual == 0
                  ? '${ChapterReviewText.reset}, ${ChapterReviewText.resetUnavailable}'
                  : ChapterReviewText.reset,
              excludeSemantics: true,
              onTap: enabled ? onReset : null,
              child: OutlinedButton(
                key: chapterMatchesResetKey,
                onPressed: enabled ? onReset : null,
                style: const ButtonStyle(
                  minimumSize: WidgetStatePropertyAll(
                    Size(_minTarget, _minTarget),
                  ),
                ),
                child: const Text(ChapterReviewText.reset),
              ),
            ),
            if (manual == 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: ExcludeSemantics(
                  child: Text(
                    ChapterReviewText.resetUnavailable,
                    key: chapterMatchesResetReasonKey,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// "Reset to automatic?" naming how many changes are discarded. Cancel has
/// the focus.
class _ResetDialog extends StatelessWidget {
  const _ResetDialog({required this.manual});

  final int manual;

  @override
  Widget build(BuildContext context) => AlertDialog(
    key: chapterMatchesResetDialogKey,
    title: const Text(ChapterReviewText.resetTitle),
    content: Text(ChapterReviewText.resetBody(manual)),
    actions: [
      TextButton(
        key: chapterMatchesResetCancelKey,
        autofocus: true,
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text(ChapterReviewText.cancel),
      ),
      FilledButton(
        key: chapterMatchesResetConfirmKey,
        onPressed: () => Navigator.of(context).pop(true),
        child: const Text(ChapterReviewText.confirmReset),
      ),
    ],
  );
}

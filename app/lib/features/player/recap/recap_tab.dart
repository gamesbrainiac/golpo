/// The Recap tab of the player (add-book-summaries design D13): the story so
/// far, the people and places Golpo found (D20), and the chapters heard, the
/// newest first. A summary opens inside the tab. It shows in the cover area, and the controls lie over
/// its lower end as they do over the text.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/book_detail/library_book_route.dart';
import 'package:golpo/features/companion_text/review/chapter_matches_route.dart';
import 'package:golpo/features/downloads/notifications_off_hint.dart'
    show systemSettingsOpenerProvider;
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/player/recap/recap_jobs.dart';
import 'package:golpo/features/player/recap/recap_providers.dart';
import 'package:golpo/features/player/recap/recap_reading.dart';
import 'package:golpo/features/player/recap/recap_text.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart'
    show aiServerLocation;
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Keys for tests.
const recapListKey = ValueKey('recap-list');
const recapPageKey = ValueKey('recap-page');
const recapPageTitleKey = ValueKey('recap-page-title');
const recapBackKey = ValueKey('recap-back');
const recapWriteKey = ValueKey('recap-write');
const recapReadAllKey = ValueKey('recap-read-all');
const recapReadAloudKey = ValueKey('recap-read-aloud');
const recapVoiceKey = ValueKey('recap-voice');
const recapUpdateKey = ValueKey('recap-update');
const recapAgainKey = ValueKey('recap-again');
const recapStopKey = ValueKey('recap-stop');
const recapNamesMessageKey = ValueKey('recap-names-message');
const recapNamesProgressKey = ValueKey('recap-names-progress');
const recapNamesStopKey = ValueKey('recap-names-stop');
const recapNamesLabelKey = ValueKey('recap-names-label');
const recapFindNamesKey = ValueKey('recap-find-names');
const recapAllNamesKey = ValueKey('recap-all-names');
const recapSomeoneMissingKey = ValueKey('recap-someone-missing');
const recapNameKey = ValueKey('recap-name');
const recapPersonKey = ValueKey('recap-person');
const recapPlaceKey = ValueKey('recap-place');
const recapHeardYesKey = ValueKey('recap-heard-yes');
const recapHeardNoKey = ValueKey('recap-heard-no');
const recapUnreadableKey = ValueKey('recap-unreadable');
const recapMessageKey = ValueKey('recap-message');
const recapTextKey = ValueKey('recap-text');
const recapLabelKey = ValueKey('recap-label');
const recapProgressKey = ValueKey('recap-progress');
Key recapStepKey(RecapStep step) => ValueKey('recap-step-${step.name}');
Key recapChapterKey(int textChapter) => ValueKey('recap-chapter-$textChapter');

/// By its place in the list: two people can have the same name.
Key recapHeardNameKey(int index) => ValueKey('recap-heard-name-$index');
Key recapNameChipKey(SummarySubject subject) =>
    ValueKey('recap-name-${subject.kind.name}-${subject.name}');

const _story = SummarySubject.storySoFar();

/// The widest the text gets in a wide window.
const double _maxWidth = 640;

/// Smallest target on Android (the stricter of 44 pt and 48 dp).
const _minTarget = Size(48, 48);

/// No name is longer; what is pasted beyond it is cut.
const _nameLimit = 80;

/// How many lines of the story the list shows.
const _excerptLines = 4;

/// How many people and places the list shows at first.
const _firstNames = 5;

/// See the library comment.
class RecapTab extends ConsumerStatefulWidget {
  const RecapTab({super.key, required this.bookId, this.shown = true});

  final String bookId;

  /// False while another tab shows; this one then stays mounted.
  final bool shown;

  @override
  ConsumerState<RecapTab> createState() => _RecapTabState();
}

class _RecapTabState extends ConsumerState<RecapTab> {
  final _name = TextEditingController();
  final _nameFocus = FocusNode();

  /// Whether "Someone missing?" is open.
  var _isAsking = false;
  var _showsAllNames = false;

  /// The summary that is open; null for the list.
  SummarySubject? _open;

  /// The title of an open person or place: the list may call it by another name
  /// than the summary that is there.
  String? _openName;

  String get _bookId => widget.bookId;
  RecapJobs get _jobs => ref.read(recapJobsProvider.notifier);
  late final RecapReader _reader = ref.read(recapReadingProvider.notifier);

  @override
  void initState() {
    super.initState();
    // Now, because `dispose` may not read a provider.
    _reader;
  }

  @override
  void didUpdateWidget(RecapTab old) {
    super.didUpdateWidget(old);
    // Listening went on, or the text was corrected, while it was away. Not
    // during the build: providers may not change then.
    if (widget.shown && !old.shown) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refresh();
      });
    }
  }

  @override
  void dispose() {
    // With the player goes the button that stops the voice. Later, because no
    // provider may change while the widgets are taken away.
    scheduleMicrotask(_reader.stop);
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  void _refresh() => ref.invalidate(recapProvider(_bookId));

  /// Asks for a summary, or without [subject] for the people and places.
  void _ask(SummarySubject? subject, {bool again = false}) {
    if (subject != null) _reader.stopFor((_bookId, subject));
    unawaited(
      _jobs.ask(
        context,
        _bookId,
        subject,
        isShown: () => mounted && widget.shown,
        again: again,
      ),
    );
  }

  /// Opens [subject], and asks for it when there is nothing to show yet. One
  /// that is only not up to date is shown: a new one is the user's choice.
  void _openPage(SummarySubject subject, String title, RecapView view) {
    FocusScope.of(context).unfocus();
    setState(() {
      _open = subject;
      _openName = subject.name == null ? null : title;
      _isAsking = false;
    });
    announceToScreenReader(context, title);
    final work = ref.read(recapJobsProvider)[(_bookId, subject)];
    if (work == null && view.summaryOf(subject) == null) _ask(subject);
  }

  void _closePage() {
    final open = _open;
    if (open == null) return;
    // Its message was read. A running one goes on.
    _jobs.dismiss((_bookId, open));
    // The list has a button to stop only for the story.
    if (open != _story) _reader.stop();
    setState(() => _open = null);
    announceToScreenReader(context, 'Recap');
  }

  void _askName(SummarySubject Function(String name) make, RecapView view) {
    final name = _name.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.isEmpty) return;
    _openPage(make(name), name, view);
    _name.clear();
  }

  void _toggleAsking() {
    setState(() => _isAsking = !_isAsking);
    if (_isAsking) {
      // Once the field is there.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isAsking) _nameFocus.requestFocus();
      });
    } else {
      _nameFocus.unfocus();
    }
  }

  Future<void> _step(RecapStep step, VoidCallback tryAgain) async {
    switch (step) {
      case RecapStep.tryAgain:
        tryAgain();
      case RecapStep.systemSettings:
        await ref.read(systemSettingsOpenerProvider).openAppSettings();
      case RecapStep.bookDetails:
        _leaveFor(libraryBookLocation(_bookId));
      case RecapStep.chapterMatches:
        _leaveFor(chapterMatchesLocation(_bookId));
      case RecapStep.aiSettings:
        _leaveFor(aiServerLocation);
    }
  }

  /// Closes the player, which lies over the tabs, and goes to [location].
  void _leaveFor(String location) {
    final router = GoRouter.of(context);
    if (router.canPop()) router.pop();
    router.go(location);
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(recapProvider(_bookId));
    final work = ref.watch(recapJobsProvider);
    return PopScope(
      // The system's Back leaves the open summary first, then the player.
      canPop: _open == null || !widget.shown,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closePage();
      },
      child: Material(
        type: MaterialType.transparency,
        child: switch (view) {
          // What was read before stays, under the message.
          AsyncValue(:final value?, :final hasError) => _content(
            value,
            work,
            isStale: hasError,
          ),
          AsyncError() => _Page(child: _unreadable()),
          _ => Center(
            child: Semantics(
              label: 'Opening the recap',
              child: const CircularProgressIndicator(),
            ),
          ),
        },
      ),
    );
  }

  Widget _unreadable() => _Message(
    key: recapUnreadableKey,
    message: (text: recapUnreadable, steps: const [RecapStep.tryAgain]),
    onStep: (step) => _step(step, _refresh),
  );

  Widget _content(
    RecapView view,
    Map<RecapKey, RecapWork> work, {
    required bool isStale,
  }) {
    switch (view.state) {
      case SummaryAsksHeardBefore(:final question):
        return _HeardQuestion(
          question: question,
          title: view.titles.audio == null ? null : question.chapter?.title,
          onAnswered: _refresh,
        );
      case final SummaryUnavailable why:
        return _Page(
          child: _Message(
            message: recapUnavailable(why, hasText: view.hasText),
            onStep: (step) => _step(step, _refresh),
          ),
        );
      case final RecapReady ready:
        final open = _open;
        return open == null
            ? _list(view, ready, work, isStale: isStale)
            : _page(open, view, work[(_bookId, open)], isStale: isStale);
    }
  }

  // ------------------------------------------------------------------ list

  Widget _list(
    RecapView view,
    RecapReady ready,
    Map<RecapKey, RecapWork> work, {
    required bool isStale,
  }) {
    final chapters = ready.chapters.reversed.toList();
    final missing = recapDoubtful(ready.leftOut);
    return LayoutBuilder(
      builder: (context, box) {
        final side = math.max(0.0, (box.maxWidth - _maxWidth) / 2);
        Widget inset(Widget sliver) => SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: side),
          sliver: sliver,
        );
        return CoveredScrollView(
          key: PageStorageKey('recap-list-$_bookId'),
          slivers: [
            inset(
              SliverToBoxAdapter(
                child: Column(
                  key: recapListKey,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: GolpoSpacing.xs),
                    if (isStale) ...[
                      _unreadable(),
                      const SizedBox(height: GolpoSpacing.xl),
                    ],
                    const _Heading(recapStoryTitle),
                    ..._storySection(view, work[(_bookId, _story)]),
                    const SizedBox(height: GolpoSpacing.huge),
                    const _Heading(recapNamesTitle),
                    ..._namesSection(view, work),
                    const SizedBox(height: GolpoSpacing.huge),
                    const _Heading(recapChaptersTitle),
                  ],
                ),
              ),
            ),
            inset(
              SliverList.builder(
                itemCount: chapters.length,
                itemBuilder: (context, i) {
                  final section = chapters[i];
                  final subject = SummarySubject.chapter(section.textChapter);
                  final title = view.titles.ofSection(section);
                  final detail = _chapterDetail(
                    section,
                    view.summaryOf(subject) != null,
                    work[(_bookId, subject)],
                  );
                  return _Row(
                    key: recapChapterKey(section.textChapter),
                    title: title,
                    details: [detail],
                    label: '$title, $detail',
                    onTap: () => _openPage(subject, title, view),
                  );
                },
              ),
            ),
            inset(
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: GolpoSpacing.xl,
                  ),
                  child: missing == 0
                      ? null
                      : _Message(
                          message: (
                            text: recapLeftOut(missing),
                            steps: const [RecapStep.chapterMatches],
                          ),
                          onStep: (step) => _step(step, _refresh),
                        ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  static String _chapterDetail(
    HeardSection section,
    bool isWritten,
    RecapWork? work,
  ) => switch (work) {
    RecapRunning() => recapChapterRunning,
    RecapEnded() => recapChapterEnded,
    null => [
      isWritten ? recapChapterWritten : recapChapterNone,
      if (!section.complete) recapChapterPart,
    ].join('. '),
  };

  List<Widget> _storySection(RecapView view, RecapWork? work) {
    final found = view.summaryOf(_story);
    return [
      ..._work(_story, view, work),
      if (found == null && work == null) ...[
        const Text(recapStoryNone),
        const SizedBox(height: GolpoSpacing.lg),
        FilledButton(
          key: recapWriteKey,
          style: FilledButton.styleFrom(minimumSize: _minTarget),
          onPressed: () => _ask(_story),
          child: const Text(recapWrite),
        ),
      ],
      if (found != null) ...[
        Text(
          found.summary.text.replaceAll(RegExp(r'\s+'), ' '),
          maxLines: _excerptLines,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        const SizedBox(height: GolpoSpacing.md),
        _label(view, found),
        const SizedBox(height: GolpoSpacing.lg),
        ..._voiceProblem(_story),
        Wrap(
          spacing: GolpoSpacing.md,
          runSpacing: GolpoSpacing.sm,
          children: [
            _readAloud(_story, found.summary),
            FilledButton(
              key: recapReadAllKey,
              style: FilledButton.styleFrom(minimumSize: _minTarget),
              onPressed: () => _openPage(_story, recapStoryTitle, view),
              child: const Text(recapReadAll),
            ),
            if (found.isEarlier && work is! RecapRunning) _update(_story),
          ],
        ),
      ],
    ];
  }

  List<Widget> _namesSection(RecapView view, Map<RecapKey, RecapWork> work) {
    final names = view.names;
    final entries = names.entries;
    final looking = switch (work[(_bookId, null)]) {
      // What was missing then is there now.
      RecapEnded() when names.isComplete => null,
      final work => work,
    };
    final asked = <SummarySubject>{
      for (final (book, subject) in work.keys)
        if (book == _bookId && subject?.name != null) subject!,
      ...view.askedNames,
    }.toList();
    final others = asked.where((s) => !view.isListed(s)).toList();
    // No button for a single one more.
    final isLong = entries.length > _firstNames + 1;
    final shown = isLong && !_showsAllNames
        ? entries.take(_firstNames)
        : entries;
    final canFind = looking == null && view.canFindNames;
    final note = canFind
        ? (names.missing.isEmpty ? recapNamesNotJoined : recapNamesMissing)
        : looking != null || entries.isNotEmpty
        ? null
        : !names.isComplete
        ? recapNamesNone
        : names.reaches == null
        ? recapNamesTooShort
        : recapNamesEmpty;
    final label = recapNamesLabel(names, view.titles.ofPlace);
    const gap = SizedBox(height: GolpoSpacing.lg);
    return [
      if (looking case RecapRunning(:final progress))
        _Progress(
          key: recapNamesProgressKey,
          stopKey: recapNamesStopKey,
          // A summary goes first.
          text:
              work.entries.any(
                (w) => w.key.$2 != null && w.value is RecapRunning,
              )
              ? recapNamesWaiting
              : recapProgressText(null, progress),
          fraction: progress?.fraction ?? 0,
          onStop: () => _jobs.stop((_bookId, null)),
        ),
      if (looking case final RecapEnded ended) ...[
        _Message(
          key: recapNamesMessageKey,
          message: recapNamesEndedMessage(ended, hasText: view.hasText),
          onStep: (step) => _step(step, () => _ask(null)),
        ),
        gap,
      ],
      for (final (i, entry) in shown.indexed)
        _nameRow(i, entry, view.subjectOf(entry, asked), view, work),
      if (isLong)
        TextButton(
          key: recapAllNamesKey,
          style: _textButton,
          onPressed: () => setState(() => _showsAllNames = !_showsAllNames),
          child: Text(
            _showsAllNames ? recapFewerNames : recapAllNames(entries.length),
          ),
        ),
      if (label != null) ...[
        const SizedBox(height: GolpoSpacing.md),
        Text(
          label,
          key: recapNamesLabelKey,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        gap,
      ],
      if (note != null) ...[Text(note), gap],
      if (canFind) ...[
        OutlinedButton(
          key: recapFindNamesKey,
          style: OutlinedButton.styleFrom(minimumSize: _minTarget),
          onPressed: () => _ask(null),
          child: Text(entries.isEmpty ? recapFindNames : recapUpdateNames),
        ),
        const SizedBox(height: GolpoSpacing.md),
      ],
      if (others.isNotEmpty) ...[
        const Text(recapAskedBefore),
        const SizedBox(height: GolpoSpacing.md),
        Padding(
          padding: const EdgeInsets.only(bottom: GolpoSpacing.md),
          child: Wrap(
            spacing: GolpoSpacing.md,
            runSpacing: GolpoSpacing.md,
            children: [
              for (final name in others)
                _NameChip(
                  key: recapNameChipKey(name),
                  subject: name,
                  onTap: () => _openPage(name, name.name!, view),
                ),
            ],
          ),
        ),
      ],
      MergeSemantics(
        child: Semantics(
          expanded: _isAsking,
          child: TextButton(
            key: recapSomeoneMissingKey,
            style: _textButton,
            onPressed: _toggleAsking,
            child: const Text(recapSomeoneMissing),
          ),
        ),
      ),
      if (_isAsking) ...[
        // A touch just above the field does not close it.
        const SizedBox(height: GolpoSpacing.md),
        _nameField(view),
      ],
    ];
  }

  Widget _nameRow(
    int index,
    HeardName name,
    SummarySubject subject,
    RecapView view,
    Map<RecapKey, RecapWork> work,
  ) {
    final title = name.names.first;
    final details = [
      ?name.line,
      ...switch (work[(_bookId, subject)]) {
        RecapRunning() => const [recapChapterRunning],
        RecapEnded() => const [recapChapterEnded],
        null => const <String>[],
      },
    ];
    return _Row(
      key: recapHeardNameKey(index),
      icon: _iconOf(name.kind),
      title: title,
      details: details,
      label: recapHeardNameLabel(name.kind, title, details),
      onTap: () => _openPage(subject, title, view),
    );
  }

  Widget _nameField(RecapView view) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextField(
        key: recapNameKey,
        controller: _name,
        focusNode: _nameFocus,
        textInputAction: TextInputAction.done,
        textCapitalization: TextCapitalization.words,
        autocorrect: false,
        // The name tells what the user reads.
        enableIMEPersonalizedLearning: false,
        inputFormatters: [LengthLimitingTextInputFormatter(_nameLimit)],
        decoration: const InputDecoration(labelText: recapNameField),
      ),
      const SizedBox(height: GolpoSpacing.md),
      ListenableBuilder(
        listenable: _name,
        builder: (context, _) {
          final isEmpty = _name.text.trim().isEmpty;
          Widget button(
            Key key,
            String label,
            SummarySubject Function(String name) make,
          ) => OutlinedButton(
            key: key,
            style: OutlinedButton.styleFrom(minimumSize: _minTarget),
            onPressed: isEmpty ? null : () => _askName(make, view),
            child: Text(label),
          );
          return Wrap(
            spacing: GolpoSpacing.md,
            runSpacing: GolpoSpacing.sm,
            children: [
              button(recapPersonKey, recapAskPerson, SummarySubject.character),
              button(recapPlaceKey, recapAskPlace, SummarySubject.place),
            ],
          );
        },
      ),
    ],
  );

  // ------------------------------------------------------------------ page

  Widget _page(
    SummarySubject subject,
    RecapView view,
    RecapWork? work, {
    required bool isStale,
  }) {
    final theme = Theme.of(context);
    final found = view.summaryOf(subject);
    return _Page(
      key: recapPageKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                key: recapBackKey,
                tooltip: recapBack,
                constraints: BoxConstraints.tight(_minTarget),
                icon: const Icon(Icons.arrow_back),
                onPressed: _closePage,
              ),
              const SizedBox(width: GolpoSpacing.xs),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    _titleOf(subject, view),
                    key: recapPageTitleKey,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
              ),
              if (found != null && !found.isEarlier && work is! RecapRunning)
                IconButton(
                  key: recapAgainKey,
                  tooltip: recapAgain,
                  constraints: BoxConstraints.tight(_minTarget),
                  icon: const Icon(Icons.refresh),
                  onPressed: () => _ask(subject, again: true),
                ),
            ],
          ),
          const SizedBox(height: GolpoSpacing.md),
          if (isStale) ...[
            _unreadable(),
            const SizedBox(height: GolpoSpacing.xl),
          ],
          ..._work(subject, view, work),
          if (found != null) ...[
            ..._voiceProblem(subject),
            _readAloud(subject, found.summary),
            const SizedBox(height: GolpoSpacing.lg),
            // Plain text on purpose: a model's Markdown and links mean nothing
            // here.
            Column(
              key: recapTextKey,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final paragraph in _paragraphsOf(found.summary.text))
                  Padding(
                    padding: const EdgeInsets.only(bottom: GolpoSpacing.lg),
                    child: Text(paragraph, style: theme.textTheme.bodyLarge),
                  ),
              ],
            ),
            _label(view, found),
            if (found.isEarlier && work is! RecapRunning) ...[
              const SizedBox(height: GolpoSpacing.lg),
              _update(subject),
            ],
          ] else if (work == null)
            FilledButton(
              key: recapWriteKey,
              style: FilledButton.styleFrom(minimumSize: _minTarget),
              onPressed: () => _ask(subject),
              child: const Text(recapWrite),
            ),
          const SizedBox(height: GolpoSpacing.xl),
        ],
      ),
    );
  }

  static Iterable<String> _paragraphsOf(String text) => text
      .split(RegExp(r'\n\s*\n'))
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty);

  String _titleOf(SummarySubject subject, RecapView view) {
    if (subject.name case final name?) return _openName ?? name;
    final chapter = subject.textChapter;
    if (chapter == null) return recapStoryTitle;
    final section = (view.state as RecapReady).chapters
        .where((s) => s.textChapter == chapter)
        .firstOrNull;
    return section == null
        ? recapChaptersTitle
        : view.titles.ofSection(section);
  }

  // ---------------------------------------------------------------- shared

  /// What the voice does with [subject]; null when it has nothing to do with
  /// it.
  RecapReading? _readingOf(SummarySubject subject) {
    final reading = ref.watch(recapReadingProvider);
    return reading?.key == (_bookId, subject) ? reading : null;
  }

  Widget _readAloud(SummarySubject subject, BookSummary summary) {
    final isReading = _readingOf(subject)?.isReading ?? false;
    return OutlinedButton.icon(
      key: recapReadAloudKey,
      style: OutlinedButton.styleFrom(minimumSize: _minTarget),
      onPressed: isReading
          ? _reader.stop
          : () => unawaited(_reader.read((_bookId, subject), summary.text)),
      icon: Icon(isReading ? Icons.stop : Icons.volume_up_outlined),
      label: Text(isReading ? recapReadAloudStop : recapReadAloud),
    );
  }

  List<Widget> _voiceProblem(SummarySubject subject) => [
    if (_readingOf(subject) case RecapReading(
      :final problem?,
      :final language,
    )) ...[
      Semantics(
        container: true,
        liveRegion: true,
        child: Text(recapVoiceText(problem, language), key: recapVoiceKey),
      ),
      const SizedBox(height: GolpoSpacing.lg),
    ],
  ];

  Widget _update(SummarySubject subject) => OutlinedButton(
    key: recapUpdateKey,
    style: OutlinedButton.styleFrom(minimumSize: _minTarget),
    onPressed: () => _ask(subject),
    child: const Text(recapUpdate),
  );

  Widget _label(
    RecapView view,
    ({BookSummary summary, bool isEarlier}) found,
  ) => Text(
    recapLabel(
      found.summary,
      view.titles.ofPlace(found.summary.reaches),
      isEarlier: found.isEarlier,
    ),
    key: recapLabelKey,
    style: Theme.of(context).textTheme.bodySmall,
  );

  /// How far a request is, or why it ended without a summary.
  List<Widget> _work(SummarySubject subject, RecapView view, RecapWork? work) =>
      [
        if (work case RecapRunning(:final progress))
          _Progress(
            key: recapProgressKey,
            stopKey: recapStopKey,
            text: recapProgressText(subject, progress),
            fraction: progress?.fraction ?? 0,
            onStop: () => _jobs.stop((_bookId, subject)),
          ),
        if (work case final RecapEnded ended)
          _Message(
            message: recapEndedMessage(subject, ended, hasText: view.hasText),
            onStep: (step) => _step(
              step,
              () => _ask(
                subject,
                // The one that is there stays when it was to be made anew.
                again: view.summaryOf(subject)?.isEarlier == false,
              ),
            ),
          ),
        if (work != null) const SizedBox(height: GolpoSpacing.xl),
      ];
}

/// [child] in a page that scrolls, centred in a wide window.
class _Page extends StatelessWidget {
  const _Page({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => CoveredScrollView.box(
    child: Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxWidth),
        child: SizedBox(width: double.infinity, child: child),
      ),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: GolpoSpacing.md),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleLarge),
    ),
  );
}

class _Progress extends StatelessWidget {
  const _Progress({
    super.key,
    required this.stopKey,
    required this.text,
    required this.fraction,
    required this.onStop,
  });

  final Key stopKey;
  final String text;
  final double fraction;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(container: true, liveRegion: true, child: Text(text)),
      const SizedBox(height: GolpoSpacing.md),
      // Nothing is known of a single request until it is over.
      ExcludeSemantics(
        child: LinearProgressIndicator(value: fraction > 0 ? fraction : null),
      ),
      const SizedBox(height: GolpoSpacing.md),
      Text(recapRunningHint, style: Theme.of(context).textTheme.bodySmall),
      TextButton(
        key: stopKey,
        style: _textButton,
        onPressed: onStop,
        child: const Text(recapStop),
      ),
    ],
  );
}

final _textButton = TextButton.styleFrom(
  minimumSize: _minTarget,
  padding: EdgeInsets.zero,
  alignment: AlignmentDirectional.centerStart,
);

class _Message extends StatelessWidget {
  const _Message({super.key, required this.message, required this.onStep});

  final RecapMessage message;
  final ValueChanged<RecapStep> onStep;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        container: true,
        liveRegion: true,
        child: Text(message.text, key: recapMessageKey),
      ),
      if (message.steps.isNotEmpty) ...[
        const SizedBox(height: GolpoSpacing.md),
        Wrap(
          spacing: GolpoSpacing.md,
          runSpacing: GolpoSpacing.sm,
          children: [
            for (final (i, step) in message.steps.indexed)
              if (i == 0)
                FilledButton(
                  key: recapStepKey(step),
                  style: FilledButton.styleFrom(minimumSize: _minTarget),
                  onPressed: () => onStep(step),
                  child: Text(step.label),
                )
              else
                OutlinedButton(
                  key: recapStepKey(step),
                  style: OutlinedButton.styleFrom(minimumSize: _minTarget),
                  onPressed: () => onStep(step),
                  child: Text(step.label),
                ),
          ],
        ),
      ],
    ],
  );
}

IconData _iconOf(SummaryKind kind) =>
    kind == SummaryKind.place ? Icons.place_outlined : Icons.person_outline;

/// A name asked before that is not in the list.
class _NameChip extends StatelessWidget {
  const _NameChip({super.key, required this.subject, required this.onTap});

  final SummarySubject subject;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Semantics(
      button: true,
      label: recapNameLabel(subject),
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: palette.raised,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: _minTarget.width,
              minHeight: _minTarget.height,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: GolpoSpacing.xxl,
                vertical: GolpoSpacing.md,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_iconOf(subject.kind), size: 20, color: palette.muted),
                  const SizedBox(width: GolpoSpacing.md),
                  Flexible(
                    child: Text(
                      subject.name!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge,
                    ),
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

/// A chapter, a person or a place.
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    this.icon,
    required this.title,
    required this.details,
    required this.label,
    required this.onTap,
  });

  final IconData? icon;
  final String title;
  final List<String> details;

  /// For a screen reader.
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Semantics(
      container: true,
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.md),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, color: palette.muted),
                  const SizedBox(width: GolpoSpacing.lg),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleMedium),
                      for (final detail in details)
                        Text(detail, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The question of D16, in place of everything else.
class _HeardQuestion extends ConsumerStatefulWidget {
  const _HeardQuestion({
    required this.question,
    required this.title,
    required this.onAnswered,
  });

  final HeardBeforeQuestion question;

  /// The chapter to name, or null.
  final String? title;
  final VoidCallback onAnswered;

  @override
  ConsumerState<_HeardQuestion> createState() => _HeardQuestionState();
}

class _HeardQuestionState extends ConsumerState<_HeardQuestion> {
  var _isSaving = false;
  var _hasFailed = false;

  Future<void> _answer({required bool heard}) async {
    setState(() {
      _isSaving = true;
      _hasFailed = false;
    });
    try {
      final store = await ref.read(heardBeforeProvider.future);
      await store.answer(widget.question, heard: heard);
      if (mounted) widget.onAnswered();
    } on Object {
      if (mounted) setState(() => _hasFailed = true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) => _Page(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: GolpoSpacing.xs),
        _Heading(recapHeardQuestion(widget.title)),
        const Text(recapHeardWhy),
        const SizedBox(height: GolpoSpacing.md),
        const Text(recapHeardAnswers),
        const SizedBox(height: GolpoSpacing.xl),
        Wrap(
          spacing: GolpoSpacing.md,
          runSpacing: GolpoSpacing.sm,
          children: [
            FilledButton(
              key: recapHeardYesKey,
              style: FilledButton.styleFrom(minimumSize: _minTarget),
              onPressed: _isSaving ? null : () => _answer(heard: true),
              child: const Text(recapHeardYes),
            ),
            OutlinedButton(
              key: recapHeardNoKey,
              style: OutlinedButton.styleFrom(minimumSize: _minTarget),
              onPressed: _isSaving ? null : () => _answer(heard: false),
              child: const Text(recapHeardNo),
            ),
          ],
        ),
        if (_hasFailed)
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.md),
            child: Semantics(
              container: true,
              liveRegion: true,
              child: const Text(recapHeardFailed),
            ),
          ),
      ],
    ),
  );
}

/// The Companion text card of the library book detail screen (task TXT-114 of
/// add-companion-texts). States: unlinked, converting, downloading, linked,
/// file missing, error. A view of [CompanionCardState] from
/// [companionTextCardPortProvider]; every action goes through the port.
///
/// Accessibility: one heading, the linked text read as one sentence, every
/// action a separate 48 pt target whose label names the text, progress as a
/// value (never announced per tick), state changes announced once, politely.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/features/companion_text/review/chapter_matches_route.dart';
import 'package:golpo/features/companion_text/text_download_card.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/platform/connectivity/connectivity_providers.dart';
import 'package:golpo_core/golpo_core.dart' show UnlinkChoice;
import 'package:material_ui/material_ui.dart';

export 'package:golpo/features/companion_text/companion_text_confirmations.dart'
    show
        companionUnlinkCancelKey,
        companionUnlinkDeleteKey,
        companionUnlinkDialogKey,
        companionUnlinkKeepKey;

const companionCardKey = ValueKey('companion-card');
const companionFindKey = ValueKey('companion-find');
const companionAddFileKey = ValueKey('companion-add-file');
const companionReadKey = ValueKey('companion-read');
const companionReviewKey = ValueKey('companion-review');
const companionChangeKey = ValueKey('companion-change');
const companionUnlinkKey = ValueKey('companion-unlink');
const companionFixKey = ValueKey('companion-fix');
const companionCancelKey = ValueKey('companion-cancel');
const companionDismissKey = ValueKey('companion-dismiss');
const companionProgressKey = ValueKey('companion-progress');
const companionRetryKey = ValueKey('companion-retry');
const companionCellularKey = ValueKey('companion-cellular');
const companionWholeBookKey = ValueKey('companion-whole-book');

const double _minTarget = 48;

/// The Companion text card of the library audiobook [bookId].
class CompanionTextCard extends ConsumerStatefulWidget {
  const CompanionTextCard({required this.bookId, super.key});

  final String bookId;

  @override
  ConsumerState<CompanionTextCard> createState() => _CompanionTextCardState();
}

class _CompanionTextCardState extends ConsumerState<CompanionTextCard> {
  /// An action is running: a second tap on any action is ignored.
  bool _busy = false;

  /// The Unlink and Change actions: focus returns to the one that opened a
  /// dialog when the dialog closes.
  final _unlinkFocus = FocusNode(debugLabel: 'companion-unlink');
  final _changeFocus = FocusNode(debugLabel: 'companion-change');

  /// "Find a text": where focus goes when the text has been unlinked.
  final _findFocus = FocusNode(debugLabel: 'companion-find');

  @override
  void dispose() {
    _unlinkFocus.dispose();
    _changeFocus.dispose();
    _findFocus.dispose();
    super.dispose();
  }

  CompanionTextCardPort get _port => ref.read(companionTextCardPortProvider);

  Future<void> _run(Future<CardActionResult> Function() action) async {
    if (_busy) return;
    _busy = true;
    try {
      final result = await action();
      if (!mounted) return;
      switch (result) {
        case CardActionResult.done || CardActionResult.cancelled:
          break;
        case CardActionResult.notAvailable:
          _say(CompanionCardText.notAvailable);
        case CardActionResult.sourceGone:
          _say(CompanionCardText.sourceGone);
        case CardActionResult.failed:
          _say(
            _offline()
                ? CompanionCardText.offlineAction
                : CompanionCardText.actionFailed,
          );
      }
    } on Object {
      if (mounted) _say(CompanionCardText.actionFailed);
    } finally {
      _busy = false;
    }
  }

  /// Whether the device has no network (never throws).
  bool _offline() {
    try {
      return !ref.read(platformConnectivityProvider).isOnline;
    } on Object {
      return false;
    }
  }

  void _say(String message) {
    announceToScreenReader(context, message);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 4)),
    );
  }

  Future<void> _unlink(LinkedTextView text) => _run(() async {
    final choice = await showUnlinkDialog(
      context,
      title: text.title,
      format: text.formatLabel,
      sizeLabel: text.sizeLabel,
    );
    if (choice == null) {
      // Cancelled: focus is back on the control that opened the dialog.
      if (mounted) _unlinkFocus.requestFocus();
      return CardActionResult.cancelled;
    }
    final result = await _port.unlink(widget.bookId, choice);
    if (result == CardActionResult.done && mounted) {
      announceToScreenReader(
        context,
        choice == UnlinkChoice.keepFile
            ? CompanionCardText.unlinkedKept
            : CompanionCardText.unlinkedDeleted,
      );
      // The Unlink control is gone: the next sensible one is "Find a text".
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _findFocus.requestFocus();
      });
    } else if (mounted) {
      _unlinkFocus.requestFocus();
    }
    return result;
  });

  void _read() {
    final onRead = ref.read(companionTextReadProvider);
    if (onRead == null) {
      _say(CompanionCardText.notAvailable);
    } else {
      unawaited(onRead(context, widget.bookId));
    }
  }

  /// Announced once when the card changes kind (not on the first state, not
  /// per progress tick).
  ///
  /// The start of a download is said by the screen that started it (Link a
  /// text); only a restart from this card (Retry, Download again) is said
  /// here. Failures are "Could not link: " and the reason.
  String? _announcement(
    CompanionCardState? before,
    CompanionCardState now,
    String? book,
  ) {
    if (before == null || before.runtimeType == now.runtimeType) return null;
    return switch (now) {
      CardConverting() => CompanionCardText.converting,
      CardDownloading()
          when before is CardDownloadFailed || before is CardFileMissing =>
        CompanionCardText.downloadingAgain,
      CardDownloadFailed(:final sentence) => CompanionCardText.couldNotLink(
        sentence,
      ),
      CardLinked(:final text) => CompanionCardText.linkedTo(
        book ?? CompanionCardText.clip(text.title),
      ),
      CardError(:final failure) => CompanionCardText.couldNotLink(
        failure.message,
      ),
      _ => null,
    };
  }

  /// Whether this card is what the user is looking at: not covered by
  /// another route (Link a text, a dialog) and not on a hidden tab. A
  /// covering screen says its own outcomes.
  bool get _visible =>
      TickerMode.valuesOf(context).enabled &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  Future<void> _announceChange(
    CompanionCardState? before,
    CompanionCardState now,
  ) async {
    if (before == null || before.runtimeType == now.runtimeType) return;
    if (!_visible) return;
    String? book;
    if (now is CardLinked) {
      try {
        book = await ref.read(
          companionCardBookTitleProvider(widget.bookId).future,
        );
      } on Object {
        book = null;
      }
      if (!mounted) return;
    }
    final text = _announcement(before, now, book);
    if (text != null) announceToScreenReader(context, text);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(companionCardStateProvider(widget.bookId), (previous, next) {
      final now = next.value;
      if (now == null) return;
      unawaited(_announceChange(previous?.value, now));
    });
    var state =
        ref.watch(companionCardStateProvider(widget.bookId)).value ??
        const CardUnlinked();
    // The match summary is read only while linked (task 3.8).
    if (state case CardLinked(:final text)) {
      final summary = ref
          .watch(chapterMatchSummaryProvider(widget.bookId))
          .value;
      state = CardLinked(text.withMatch(summary));
    }
    final theme = Theme.of(context);
    return Card(
      key: companionCardKey,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              container: true,
              header: true,
              child: Text(
                CompanionCardText.heading,
                style: theme.textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 8),
            _body(context, state),
          ],
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    CompanionCardState state,
  ) => switch (state) {
    CardUnlinked() => _column([
      _sentence(const Text(CompanionCardText.unlinkedExplanation)),
      _actions([
        _Action(
          key: companionFindKey,
          focusNode: _findFocus,
          label: CompanionCardText.findText,
          onPressed: () => _run(() => _port.findText(widget.bookId)),
        ),
        _Action(
          key: companionAddFileKey,
          label: CompanionCardText.addFile,
          filled: false,
          onPressed: () => _run(() => _port.addFile(widget.bookId)),
        ),
      ]),
    ]),
    CardConverting(:final fraction) => _progress(
      CompanionCardText.converting,
      fraction,
    ),
    CardDownloading() => _progress(
      state.label,
      state.fraction,
      download: state,
    ),
    CardDownloadFailed(:final entryId, :final sentence, :final canRetry) =>
      _column([
        _sentence(Text(sentence)),
        _actions([
          if (canRetry)
            _Action(
              key: companionRetryKey,
              label: CompanionCardText.retry,
              spoken: 'Retry the text download',
              onPressed: () =>
                  unawaited(ref.read(cardTextDownloadsProvider).retry(entryId)),
            ),
          _Action(
            key: companionCancelKey,
            label: CompanionCardText.cancel,
            spoken: 'Cancel the text download',
            filled: false,
            onPressed: () =>
                unawaited(ref.read(cardTextDownloadsProvider).cancel(entryId)),
          ),
        ]),
      ]),
    CardLinked(:final text) => _column([
      _Summary(text),
      if (text.noChapters) _wholeBookSwitch(),
      _actions([
        _Action(
          key: companionReadKey,
          label: CompanionCardText.read,
          spoken: CompanionCardText.spoken(
            CompanionCardText.read,
            CompanionCardText.clip(text.title),
          ),
          onPressed: _read,
        ),
        if (text.matchSummary != null)
          _Action(
            key: companionReviewKey,
            label: CompanionCardText.reviewMatches,
            spoken: text.matchToCheck > 0
                ? '${CompanionCardText.reviewMatches}, '
                      '${text.matchToCheck} to check'
                : CompanionCardText.reviewMatches,
            filled: text.matchNeedsReview,
            onPressed: () => unawaited(
              context.push<void>(chapterMatchesLocation(widget.bookId)),
            ),
          ),
        _Action(
          key: companionChangeKey,
          label: CompanionCardText.change,
          spoken: 'Change the text ${CompanionCardText.clip(text.title)}',
          filled: false,
          focusNode: _changeFocus,
          onPressed: () => _run(() async {
            final result = await _port.change(widget.bookId);
            if (mounted) _changeFocus.requestFocus();
            return result;
          }),
        ),
        _Action(
          key: companionUnlinkKey,
          label: CompanionCardText.unlink,
          spoken: CompanionCardText.spoken(
            CompanionCardText.unlink,
            CompanionCardText.clip(text.title),
          ),
          filled: false,
          focusNode: _unlinkFocus,
          onPressed: () => _unlink(text),
        ),
      ]),
    ]),
    CardFileMissing(:final text, :final actionLabel) => _column([
      Semantics(
        container: true,
        label:
            '${CompanionCardText.clip(text.title)}, '
            '${CompanionCardText.fileMissing}',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              CompanionCardText.clip(text.title),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            const Text(CompanionCardText.fileMissing),
          ],
        ),
      ),
      _actions([
        _Action(
          key: companionFixKey,
          label: actionLabel,
          spoken: '$actionLabel, ${CompanionCardText.clip(text.title)}',
          onPressed: () => _run(() => _port.fixMissingFile(widget.bookId)),
        ),
        _Action(
          key: companionUnlinkKey,
          label: CompanionCardText.unlink,
          spoken: CompanionCardText.spoken(
            CompanionCardText.unlink,
            CompanionCardText.clip(text.title),
          ),
          filled: false,
          focusNode: _unlinkFocus,
          onPressed: () => _unlink(text),
        ),
      ]),
    ]),
    CardError(:final failure) => _column([
      _sentence(Text(failure.message)),
      _actions([
        _Action(
          key: companionDismissKey,
          label: CompanionCardText.dismiss,
          spoken: CompanionCardText.dismissSpoken,
          onPressed: () => unawaited(_port.dismissError(widget.bookId)),
        ),
      ]),
    ]),
  };

  Widget _progress(
    String label,
    double? fraction, {
    CardDownloading? download,
  }) => _column([
    Semantics(
      container: true,
      label: label,
      value: fraction == null ? null : '${(fraction * 100).round()} percent',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              key: companionProgressKey,
              // Reduced motion: a still track; the state is in the words.
              value:
                  fraction ??
                  (MediaQuery.disableAnimationsOf(context) ? 0 : null),
            ),
          ],
        ),
      ),
    ),
    _actions([
      if (download?.canUseCellular ?? false)
        _Action(
          key: companionCellularKey,
          label: CompanionCardText.downloadNowOnCellular,
          spoken: CompanionCardText.cellularSpoken,
          onPressed: () => unawaited(
            ref
                .read(cardTextDownloadsProvider)
                .downloadNowOnCellular(download!.entryId!),
          ),
        ),
      _Action(
        key: companionCancelKey,
        label: CompanionCardText.cancel,
        spoken: download == null
            ? CompanionCardText.cancelConverting
            : CompanionCardText.cancelDownload,
        filled: false,
        onPressed: () {
          final entryId = download?.entryId;
          unawaited(
            entryId == null
                ? _port.cancel(widget.bookId)
                : ref.read(cardTextDownloadsProvider).cancel(entryId),
          );
        },
      ),
    ]),
  ]);

  /// A sentence of its own node, so it is read after the heading and before
  /// the actions (loose text would merge into the card and be read first).
  Widget _sentence(Widget text) => Semantics(container: true, child: text);

  Widget _column(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (i, c) in children.indexed) ...[
        if (i > 0) const SizedBox(height: 8),
        c,
      ],
    ],
  );

  /// The opt-in switch of a one-file audiobook without chapters.
  Widget _wholeBookSwitch() {
    final on =
        ref.watch(wholeBookEstimateProvider(widget.bookId)).value ?? false;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _minTarget),
      child: SwitchListTile(
        key: companionWholeBookKey,
        contentPadding: EdgeInsets.zero,
        title: const Text(CompanionCardText.wholeBookSwitch),
        value: on,
        onChanged: (value) {
          unawaited(
            ref
                .read(setWholeBookEstimateProvider)(widget.bookId, on: value)
                .catchError((Object _) {}),
          );
          announceToScreenReader(
            context,
            value
                ? CompanionCardText.wholeBookOn
                : CompanionCardText.wholeBookOff,
          );
        },
      ),
    );
  }

  Widget _actions(List<Widget> actions) =>
      Wrap(spacing: 8, runSpacing: 4, children: actions);
}

/// Title, source, size and match summary, read as one sentence.
class _Summary extends StatelessWidget {
  const _Summary(this.text);

  final LinkedTextView text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: text.sentence,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            CompanionCardText.clip(text.title),
            style: theme.textTheme.titleSmall,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            CompanionCardText.clip(text.sourceLabel),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          Text('${text.formatLabel} · ${text.sizeLabel}'),
          if (text.matchSummary case final summary?) Text(summary),
          for (final note in text.matchNotes) Text(note),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.label,
    required this.onPressed,
    this.spoken,
    this.filled = true,
    this.focusNode,
    super.key,
  });

  final FocusNode? focusNode;

  final String label;
  final String? spoken;
  final bool filled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    const style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(_minTarget, _minTarget)),
    );
    final button = filled
        ? FilledButton(
            focusNode: focusNode,
            onPressed: onPressed,
            style: style,
            child: Text(label),
          )
        : TextButton(
            focusNode: focusNode,
            onPressed: onPressed,
            style: style,
            child: Text(label),
          );
    return Semantics(
      container: true,
      button: true,
      enabled: true,
      label: spoken ?? label,
      excludeSemantics: true,
      onTap: onPressed,
      child: button,
    );
  }
}

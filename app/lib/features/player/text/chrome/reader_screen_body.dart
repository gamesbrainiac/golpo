import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart'
    show logCompanionTextProblem;
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/player/text/chrome/reader_chrome_providers.dart';
import 'package:golpo/features/player/text/chrome/reader_chrome_text.dart';
import 'package:golpo/features/player/text/chrome/reader_contents_sheet.dart';
import 'package:golpo/features/player/text/reader/reader_boundary.dart';
import 'package:golpo/features/player/text/reader/reader_host.dart';
import 'package:golpo/features/player/text/reader/reader_source.dart';
import 'package:golpo/features/player/text/reader/reader_states.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/features/player/text/reader_appearance_providers.dart';
import 'package:golpo/features/player/text/reader_appearance_sheet.dart';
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

/// Key of the chapter title in the chrome.
const readerChapterTitleKey = ValueKey('reader-chapter-title');

/// Key of the Contents button.
const readerContentsButtonKey = ValueKey('reader-contents-button');

/// Key of the Appearance button.
const readerAppearanceButtonKey = ValueKey('reader-appearance-button');

/// Key of the state shown when no text is linked.
const readerNoTextKey = ValueKey('reader-no-text');

/// The smallest touch target of the chrome buttons.
const double _minTarget = 48;

/// The reader of the text linked to [bookId].
class ReaderScreenBody extends ConsumerWidget {
  const ReaderScreenBody({super.key, required this.bookId});

  final String bookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ReaderErrorBoundary(
    onUnlink: () => unawaited(unlinkFromReader(context, ref, bookId)),
    child: _content(ref),
  );

  Widget _content(WidgetRef ref) {
    final link = ref.watch(readerLinkProvider(bookId));
    return link.when(
      loading: () => const _Opening(),
      error: (_, _) => const _NoText(),
      data: (link) => link == null
          ? const _NoText()
          : _LinkedReader(
              key: ValueKey('reader-${link.textId}'),
              bookId: bookId,
              link: link,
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
  const _LinkedReader({super.key, required this.bookId, required this.link});

  final String bookId;
  final ReaderLink link;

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

  /// Bumped to open the text again (after the missing file was fixed).
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _announce?.cancel();
    // The reader reported its last place when it was deactivated.
    _safely(() => _session?.close());
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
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
    if (outcome is ReaderOpened) _source = outcome.source;
    return outcome;
  }

  Future<TextLocation> _restore(ReaderTextSource source) async {
    final positions = await ref.read(readerPositionsProvider.future);
    final at = await positions.restore(
      widget.bookId,
      widget.link.textId,
      source,
    );
    _safely(() => _session?.close());
    _session = positions.session(widget.bookId, widget.link.textId, at);
    if (mounted) {
      setState(() {
        _chapter = at.chapterIndex;
        _spoken = at.chapterIndex;
      });
    }
    return at;
  }

  void _onLocation(TextLocation location) {
    try {
      _session?.update(location);
    } on Object catch (e) {
      logCompanionTextProblem('A position was not saved', e);
    }
  }

  void _onChapter(int chapter) {
    if (!mounted || chapter == _chapter) return;
    setState(() => _chapter = chapter);
    // Said once, for the chapter a scroll comes to rest in, never for each
    // chapter a fling passes.
    _announce?.cancel();
    _announce = Timer(readerChapterAnnounceDelay, _speakChapter);
  }

  void _speakChapter() {
    final chapter = _chapter;
    if (!mounted || chapter == null || chapter == _spoken) return;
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
        onPick: (target) => unawaited(_controller.jumpTo(target)),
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
    return Column(
      children: [
        _Chrome(
          title: _shownTitle,
          onContents: _source == null ? null : _openContents,
          onAppearance: () => unawaited(showReaderAppearanceSheet(context)),
        ),
        Expanded(
          child: ReaderHost(
            key: ValueKey('host-${widget.link.textId}-$_attempt'),
            open: _open,
            appearance: appearance,
            launcher: ref.watch(externalLinkLauncherProvider),
            controller: _controller,
            initialLocation: _restore,
            onLocationChanged: _onLocation,
            onChapterChanged: _onChapter,
            missingFileAction: fixLabel,
            onFixMissingFile: () => unawaited(_fixMissing()),
            onUnlink: () =>
                unawaited(unlinkFromReader(context, ref, widget.bookId)),
            external: _externalFor(card),
          ),
        ),
      ],
    );
  }
}

/// The row above the text: the chapter title and the two buttons.
class _Chrome extends StatelessWidget {
  const _Chrome({
    required this.title,
    required this.onContents,
    required this.onAppearance,
  });

  final String title;
  final VoidCallback? onContents;
  final VoidCallback onAppearance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: GolpoSpacing.screenPadding,
        end: GolpoSpacing.xs,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _minTarget),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  key: readerChapterTitleKey,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ),
            IconButton(
              key: readerContentsButtonKey,
              tooltip: readerContentsLabel,
              constraints: const BoxConstraints(
                minWidth: _minTarget,
                minHeight: _minTarget,
              ),
              onPressed: onContents,
              icon: const Icon(Icons.format_list_bulleted),
            ),
            IconButton(
              key: readerAppearanceButtonKey,
              tooltip: readerAppearanceLabel,
              constraints: const BoxConstraints(
                minWidth: _minTarget,
                minHeight: _minTarget,
              ),
              onPressed: onAppearance,
              icon: const Icon(Icons.text_fields),
            ),
          ],
        ),
      ),
    );
  }
}

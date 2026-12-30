/// The candidate sheet of "Review details" and "Find details online" (task
/// 8.10 of add-plugin-runtime; design W11).
///
/// The sheet lists the candidates best first. Each is one button with one
/// screen reader label and a target of at least 48 points; the list scrolls,
/// so it works at 200% text and in landscape. Nothing about the book changes
/// until the user chooses one; choosing applies the title, the author and the
/// cover through `BookEditor.edit` (the edit-metadata path, so the choice is a
/// user edit that later enrichment never overwrites), adds the candidate's
/// other details with its plugin as their source
/// ([DetailsLookupPort.applyDetails]) and closes the sheet.
/// Closing it any other way changes nothing. Plugin text is plain, truncated
/// text, and a cover thumbnail is fetched only through the host's cover
/// fetcher.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/edit/book_editor_provider.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/plugins/enrichment/details_lookup_port.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the sheet.
const candidateSheetKey = ValueKey('candidate-sheet');

/// Key of the Close (cancel) button.
const candidateCloseKey = ValueKey('candidate-close');

/// Key of the "Try again" button.
const candidateRetryKey = ValueKey('candidate-retry');

/// Key of the message shown instead of the list.
const candidateMessageKey = ValueKey('candidate-message');

/// Key of the progress shown while a lookup runs.
const candidateLoadingKey = ValueKey('candidate-loading');

/// Key of the candidate list.
const candidateListKey = ValueKey('candidate-list');

/// Key of the candidate with [key] (`pluginId/candidateId`).
ValueKey<String> candidateKey(String key) => ValueKey('candidate-$key');

/// What the sheet says when a lookup could not be made.
const lookupFailedText =
    "Couldn't look up details. Check your connection and try again.";

/// What the sheet says when the plugins found nothing.
const lookupEmptyText = 'No matching books were found.';

/// What the sheet says when a choice could not be saved.
const applyFailedText = 'Could not save these details. Nothing was changed.';

/// What the sheet says when only a part of a choice could be saved.
const applyPartlyFailedText =
    'Title, author and cover were saved, the other details were not. Choose '
    'again to try once more.';

/// The smallest target of a candidate, in points.
const candidateMinHeight = 56.0;

/// How the sheet gets its candidates.
enum CandidateSheetMode {
  /// "Review details": the candidates the import-time lookup kept.
  review,

  /// "Find details online": a fresh lookup first.
  find,
}

/// The title of the sheet for [mode].
String candidateSheetTitle(CandidateSheetMode mode) => switch (mode) {
  CandidateSheetMode.review => 'Review details',
  CandidateSheetMode.find => 'Find details online',
};

/// The one label a screen reader reads for [c].
String candidateSpoken(DetailCandidate c) {
  final author = c.authorLine;
  final year = c.year;
  final length = c.lengthSeconds;
  return [
    c.title,
    if (author != null) 'by $author',
    if (c.narrators.isNotEmpty) SearchScreenText.narratedBy(c.narrators),
    if (length != null) SearchScreenText.durationSpoken(length),
    if (year != null) '$year',
    'from ${c.pluginName}',
  ].join(', ');
}

/// Opens the sheet for book [bookId]. Resolves when it closes: true when the
/// user chose a candidate and it was applied.
Future<bool> showCandidateSheet(
  BuildContext context, {
  required String bookId,
  required CandidateSheetMode mode,
}) async {
  final applied = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => CandidateSheet(bookId: bookId, mode: mode),
  );
  return applied ?? false;
}

/// The sheet's content.
class CandidateSheet extends ConsumerStatefulWidget {
  const CandidateSheet({super.key, required this.bookId, required this.mode});

  final String bookId;
  final CandidateSheetMode mode;

  @override
  ConsumerState<CandidateSheet> createState() => _CandidateSheetState();
}

enum _Phase { loading, list, empty, failed }

class _CandidateSheetState extends ConsumerState<CandidateSheet> {
  var _phase = _Phase.loading;
  var _candidates = <DetailCandidate>[];
  final _covers = <String, Uint8List?>{};
  var _applying = false;
  String? _message;
  var _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _phase = _Phase.loading;
      _message = null;
    });
    final port = ref.read(detailsLookupPortProvider);
    final LookupResult result;
    try {
      result = widget.mode == CandidateSheetMode.review
          ? _fromKept(await port.kept(widget.bookId))
          : await port.lookUp(widget.bookId);
    } on Object {
      if (mounted && generation == _generation) {
        setState(() => _phase = _Phase.failed);
      }
      return;
    }
    if (!mounted || generation != _generation) return;
    switch (result) {
      case LookupFound(:final candidates):
        setState(() {
          _candidates = candidates;
          _phase = _Phase.list;
        });
        for (final c in candidates) {
          unawaited(_fetchCover(c, generation));
        }
      case LookupEmpty():
        setState(() => _phase = _Phase.empty);
      case LookupFailed():
        setState(() => _phase = _Phase.failed);
    }
  }

  LookupResult _fromKept(List<DetailCandidate> kept) =>
      kept.isEmpty ? const LookupEmpty() : LookupFound(kept);

  Future<void> _fetchCover(DetailCandidate c, int generation) async {
    if (!c.hasCover) return;
    final bytes = await ref
        .read(detailsLookupPortProvider)
        .downloadCover(widget.bookId, c);
    if (!mounted || generation != _generation) return;
    setState(() => _covers[c.key] = bytes);
  }

  Future<void> _choose(DetailCandidate c) async {
    if (_applying) return;
    setState(() {
      _applying = true;
      _message = null;
    });
    final port = ref.read(detailsLookupPortProvider);
    var cover = _covers[c.key];
    if (cover == null && c.hasCover && !_covers.containsKey(c.key)) {
      cover = await port.downloadCover(widget.bookId, c);
    }
    final author = c.authorLine;
    final edit = BookEdit(
      title: _cut(c.title, maxBookTitleLength),
      author: author == null
          ? null
          : FieldChange(_cut(author, maxAuthorLength)),
      cover: cover == null ? null : CoverChange.set(cover),
    );
    final BookEditResult result;
    try {
      final editor = await ref.read(bookEditorProvider.future);
      result = await editor.edit(widget.bookId, edit);
    } on Object {
      _failedToApply();
      return;
    }
    if (result is! BookEdited) {
      _failedToApply();
      return;
    }
    if (!await port.applyDetails(widget.bookId, c)) {
      _failedToApply(applyPartlyFailedText);
      return;
    }
    await port.markApplied(widget.bookId, c);
    if (!mounted) return;
    ref.invalidate(detailsActionsProvider(widget.bookId));
    Navigator.of(context).pop(true);
  }

  void _failedToApply([String message = applyFailedText]) {
    if (!mounted) return;
    setState(() {
      _applying = false;
      _message = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      label: candidateSheetTitle(widget.mode),
      child: SafeArea(
        key: candidateSheetKey,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            candidateSheetTitle(widget.mode),
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                      ),
                      TextButton(
                        key: candidateCloseKey,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Cancel'),
                      ),
                    ],
                  ),
                ),
                if (_message != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _message!,
                        key: candidateMessageKey,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                  ),
                Flexible(child: _body(theme)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(ThemeData theme) {
    switch (_phase) {
      case _Phase.loading:
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Semantics(
            liveRegion: true,
            label: 'Looking up details',
            child: const Center(
              child: CircularProgressIndicator(key: candidateLoadingKey),
            ),
          ),
        );
      case _Phase.empty:
      case _Phase.failed:
        final failed = _phase == _Phase.failed;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  failed ? lookupFailedText : lookupEmptyText,
                  key: candidateMessageKey,
                  style: theme.textTheme.bodyLarge,
                ),
              ),
              if (widget.mode == CandidateSheetMode.find) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  key: candidateRetryKey,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: () => unawaited(_load()),
                  child: const Text('Try again'),
                ),
              ],
            ],
          ),
        );
      case _Phase.list:
        return ListView(
          key: candidateListKey,
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 16),
          children: [for (final c in _candidates) _row(theme, c)],
        );
    }
  }

  Widget _row(ThemeData theme, DetailCandidate c) {
    final author = c.authorLine;
    final year = c.year;
    final length = c.lengthSeconds;
    final recording = [
      if (c.narrators.isNotEmpty) SearchScreenText.narratedBy(c.narrators),
      if (length != null) SearchScreenText.duration(length),
    ];
    return Semantics(
      button: true,
      enabled: !_applying,
      label: candidateSpoken(c),
      excludeSemantics: true,
      onTap: _applying ? null : () => unawaited(_choose(c)),
      child: InkWell(
        key: candidateKey(c.key),
        onTap: _applying ? null : () => unawaited(_choose(c)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: candidateMinHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                BookCover(title: c.title, imageBytes: _covers[c.key], size: 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      if (author != null)
                        Text(
                          author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium,
                        ),
                      if (recording.isNotEmpty)
                        Text(
                          recording.join(SearchScreenText.lineSeparator),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium,
                        ),
                      Text(
                        [if (year != null) '$year', c.pluginName].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _cut(String text, int maxRunes) {
  final runes = text.runes;
  return runes.length <= maxRunes
      ? text
      : String.fromCharCodes(runes.take(maxRunes));
}

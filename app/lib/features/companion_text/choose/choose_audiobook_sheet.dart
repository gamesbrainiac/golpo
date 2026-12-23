/// The "Choose an audiobook" sheet (add-companion-texts task 1.20): opened by
/// choosing a text result in the Search tab. It lists the library's
/// audiobooks ranked by title and author similarity to the text (core
/// `rankBooksForText`, computed once when the sheet opens, never in `build`),
/// each with the state of its text, and links the text to the chosen book
/// through the same Link a text port as the Link a text screen (so the same
/// answers and sentences). A book that has a text asks the replace
/// confirmation first, naming both texts.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_port.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_strings.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/features/companion_text/link/link_text_port.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Keys for tests.
const chooseAudiobookSheetKey = ValueKey('choose-audiobook-sheet');
const chooseAudiobookEmptyKey = ValueKey('choose-audiobook-empty');
const chooseAudiobookEmptyActionKey = ValueKey('choose-audiobook-empty-action');
const chooseAudiobookMessageKey = ValueKey('choose-audiobook-message');
const chooseAudiobookRetryKey = ValueKey('choose-audiobook-retry');

/// Key of the row of book [bookId].
ValueKey<String> chooseAudiobookRowKey(String bookId) =>
    ValueKey('choose-audiobook-row:$bookId');

/// Opens the sheet for [result] over the router whose root navigator is
/// [navigator]; nothing on screen does nothing.
void Function(SearchResultVm result) openChooseAudiobookOn(
  GlobalKey<NavigatorState> navigator,
) => (result) {
  final context = navigator.currentContext;
  if (context == null) return;
  unawaited(
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ChooseAudiobookSheet(result: result),
    ),
  );
};

/// One line of the list: a heading or a book.
sealed class ChooseEntry {
  const ChooseEntry();
}

final class ChooseHeading extends ChooseEntry {
  const ChooseHeading(this.text);
  final String text;
}

final class ChooseRow extends ChooseEntry {
  const ChooseRow({
    required this.book,
    this.stored,
    this.alreadyHere = false,
    this.current,
  });

  final ChooseBook book;

  /// The stored copy of this very text (same plugin item and format) when it
  /// is unlinked: choosing the book links it with no download.
  final TextOnDevice? stored;

  /// The stored copy of this text is linked to this very book.
  final bool alreadyHere;

  /// The text the book has now, or null.
  final CompanionTextLink? current;
}

/// The ranked list of [data] for [result], with its headings.
List<ChooseEntry> chooseEntriesFor(
  SearchResultVm result,
  ChooseAudiobookData data,
) {
  final ranked = rankBooksForText(
    title: result.title,
    authors: result.authors,
    books: [for (final b in data.books) b.rankable],
  );
  final byId = {for (final b in data.books) b.id: b};
  final offer = chooseTextOffer(result.formatOffers);
  final onDevice = offer == null
      ? null
      : TextOnDeviceIndex.of(data.texts)
            .find(result.source.pluginId, result.itemId, offer.format);
  final similarCount = ranked.where((r) => r.isSimilar).length;
  final out = <ChooseEntry>[];
  for (var i = 0; i < ranked.length; i++) {
    if (i == 0) {
      out.add(
        ChooseHeading(
          similarCount > 0
              ? ChooseAudiobookStrings.bestMatches
              : ChooseAudiobookStrings.yourBooks,
        ),
      );
    } else if (i == similarCount && similarCount > 0) {
      out.add(const ChooseHeading(ChooseAudiobookStrings.otherBooks));
    }
    final book = byId[ranked[i].id]!;
    out.add(
      ChooseRow(
        book: book,
        stored: onDevice != null && !onDevice.isLinked ? onDevice : null,
        alreadyHere: onDevice != null && onDevice.bookId == book.id,
        current: data.linkedTo(book.id),
      ),
    );
  }
  return out;
}

class ChooseAudiobookSheet extends ConsumerStatefulWidget {
  const ChooseAudiobookSheet({required this.result, super.key});

  final SearchResultVm result;

  @override
  ConsumerState<ChooseAudiobookSheet> createState() =>
      _ChooseAudiobookSheetState();
}

class _ChooseAudiobookSheetState extends ConsumerState<ChooseAudiobookSheet> {
  late Future<List<ChooseEntry>> _entries;
  var _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _entries = _load();
  }

  Future<List<ChooseEntry>> _load() async => chooseEntriesFor(
    widget.result,
    await ref.read(chooseAudiobookPortProvider).load(),
  );

  void _reload() => setState(() {
    _message = null;
    _entries = _load();
  });

  void _say(String message) {
    setState(() => _message = message);
    announceToScreenReader(context, message);
  }

  Future<void> _choose(ChooseRow row) async {
    if (_busy || row.alreadyHere) return;
    final result = widget.result;
    final offer = chooseTextOffer(result.formatOffers);
    if (offer == null) {
      _say(ChooseAudiobookStrings.noFormat);
      return;
    }
    _busy = true;
    try {
      final current = row.current;
      if (current != null) {
        final yes = await ref
            .read(companionTextConfirmationsProvider)
            .replace(
              current,
              PickedTextFile(
                name: result.title,
                sizeBytes: offer.sizeBytes ?? 0,
                path: '',
              ),
            );
        if (!yes || !mounted) return;
      }
      final link = ref.read(linkTextPortProvider);
      final stored = row.stored;
      final outcome = stored != null
          ? await link.linkStored(
              stored.textId,
              row.book.id,
              replace: current != null,
            )
          : await link.download(
              TextDownloadChoice(
                pluginId: result.source.pluginId,
                itemId: result.itemId,
                format: offer.format,
                offeredSizeBytes: offer.sizeBytes,
                bookId: row.book.id,
                bookTitle: row.book.title,
              ),
            );
      if (!mounted) return;
      switch (outcome) {
        case LinkTextDone(:final message):
          announceToScreenReader(context, message);
          ScaffoldMessenger.maybeOf(context)
              ?.showSnackBar(SnackBar(content: Text(message)));
          Navigator.of(context).pop();
        case LinkTextFailed(:final message):
          _say(CompanionCardText.couldNotLink(message));
      }
    } finally {
      _busy = false;
    }
  }

  void _goToLibrary() {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.go(AppRoutes.library);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final result = widget.result;
    final height = MediaQuery.sizeOf(context).height * 0.9;
    return SizedBox(
      key: chooseAudiobookSheetKey,
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    ChooseAudiobookStrings.title,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  result.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge,
                ),
                Text(
                  [
                    if (result.authors.isNotEmpty)
                      SearchStrings.people(result.authors),
                    if (result.formats.isNotEmpty)
                      SearchStrings.people(result.formats),
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          // Announced once by `_say`, not through a live region.
          if (_message != null)
            Semantics(
              container: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  _message!,
                  key: chooseAudiobookMessageKey,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            ),
          Expanded(
            child: FutureBuilder<List<ChooseEntry>>(
              future: _entries,
              builder: (context, snapshot) {
                if (snapshot.hasError) return _loadFailed();
                final entries = snapshot.data;
                if (entries == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (entries.isEmpty) return _empty();
                return ListView.builder(
                  itemCount: entries.length,
                  itemBuilder: (context, i) => switch (entries[i]) {
                    ChooseHeading(:final text) => Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Semantics(
                        header: true,
                        child: Text(text, style: theme.textTheme.titleSmall),
                      ),
                    ),
                    final ChooseRow row => ChooseBookRow(
                      row: row,
                      onChoose: () => unawaited(_choose(row)),
                    ),
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _loadFailed() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(ChooseAudiobookStrings.loadFailed),
        TextButton(
          key: chooseAudiobookRetryKey,
          onPressed: _reload,
          style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
          child: const Text(ChooseAudiobookStrings.retry),
        ),
      ],
    ),
  );

  Widget _empty() => Center(
    key: chooseAudiobookEmptyKey,
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Text(
              ChooseAudiobookStrings.emptyTitle,
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            ChooseAudiobookStrings.emptyBody,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: chooseAudiobookEmptyActionKey,
            onPressed: _goToLibrary,
            style: FilledButton.styleFrom(minimumSize: const Size(44, 44)),
            child: const Text(ChooseAudiobookStrings.emptyAction),
          ),
        ],
      ),
    ),
  );
}

/// One book of the list: one control that reads as one sentence.
class ChooseBookRow extends StatelessWidget {
  const ChooseBookRow({required this.row, required this.onChoose, super.key});

  final ChooseRow row;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final book = row.book;
    final state = switch (book.state) {
      ChooseBookTextState.none => ChooseAudiobookStrings.stateNone,
      ChooseBookTextState.hasText => ChooseAudiobookStrings.stateHasText,
      ChooseBookTextState.downloading =>
        ChooseAudiobookStrings.stateDownloading,
    };
    final author = book.author;
    final enabled = !row.alreadyHere;
    return Semantics(
      button: true,
      enabled: enabled,
      label: ChooseAudiobookStrings.rowLabel(book.title, author, state),
      hint: enabled
          ? ChooseAudiobookStrings.linkAction
          : ChooseAudiobookStrings.alreadyHere,
      excludeSemantics: true,
      onTap: enabled ? onChoose : null,
      child: InkWell(
        key: chooseAudiobookRowKey(book.id),
        onTap: enabled ? onChoose : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  book.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge,
                ),
                if (author != null && author.trim().isNotEmpty)
                  Text(
                    author,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                Text(state, style: theme.textTheme.bodySmall),
                if (enabled)
                  Text(
                    ChooseAudiobookStrings.linkAction,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  )
                else
                  Text(
                    ChooseAudiobookStrings.alreadyHere,
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

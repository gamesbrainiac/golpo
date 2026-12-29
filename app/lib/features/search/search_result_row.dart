import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/search/search_covers.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of a row's cover (the image or the placeholder); the value is source
/// id and item id.
ValueKey<String> searchResultCoverKey(String sourceId, String itemId) =>
    ValueKey('search-cover:$sourceId:$itemId');

/// Key of a row's badge.
ValueKey<String> searchResultBadgeKey(String sourceId, String itemId) =>
    ValueKey('search-badge:$sourceId:$itemId');

/// Key of the plugin's tag number [index] in a row.
ValueKey<String> searchResultTagKey(
  String sourceId,
  String itemId,
  int index,
) => ValueKey('search-tag:$sourceId:$itemId:$index');

/// Cover side of a row, in logical pixels.
const double searchRowCoverSize = 52;

/// One search result: cover or placeholder, title, authors and source,
/// optional narrators and duration (left out without a gap), the badge the
/// core computed, the duplicate hint and the plugin's own tags.
///
/// Every string of the plugin (title, authors, narrators, source name, tags) is a
/// plain [Text] with a line limit: never parsed, never linked, truncated with
/// an ellipsis.
class SearchResultRow extends ConsumerWidget {
  const SearchResultRow({
    required this.result,
    required this.onTap,
    required this.inkKey,
    super.key,
  });

  final SearchResultVm result;
  final VoidCallback onTap;
  final Key inkKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final source = result.source;
    final second = [
      if (result.authors.isNotEmpty) SearchStrings.people(result.authors),
      source.displayName,
    ].join(SearchScreenText.lineSeparator);
    final third = [
      if (result.narrators.isNotEmpty)
        SearchScreenText.narratedBy(result.narrators),
      if (result.durationSeconds != null)
        SearchScreenText.duration(result.durationSeconds!),
      // A text result shows the formats it is offered in, as plain text.
      if (result.formats.isNotEmpty) SearchStrings.people(result.formats),
    ].join(SearchScreenText.lineSeparator);
    // The core's spoken label has no narrator or length; the row adds them.
    final spoken = [
      result.spokenLabel,
      if (result.narrators.isNotEmpty)
        SearchScreenText.narratedBy(result.narrators),
      if (result.durationSeconds != null)
        SearchScreenText.durationSpoken(result.durationSeconds!),
    ].join(SearchStrings.spokenSeparator);
    final badge = result.badge;
    final hint = result.libraryHint;
    return Semantics(
      button: true,
      label: spoken,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        key: inkKey,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Cover(result: result),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        result.title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge,
                      ),
                      Text(
                        second,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                      if (third.isNotEmpty)
                        Text(
                          third,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      if (badge != null ||
                          hint != null ||
                          result.tags.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (badge != null)
                                _Badge(
                                  key: searchResultBadgeKey(
                                    source.id,
                                    result.itemId,
                                  ),
                                  label: badge.label,
                                ),
                              if (hint != null)
                                Text(hint, style: theme.textTheme.bodySmall),
                              // After everything the app says itself.
                              for (final (i, tag) in result.tags.indexed)
                                _PluginTag(
                                  key: searchResultTagKey(
                                    source.id,
                                    result.itemId,
                                    i,
                                  ),
                                  label: tag,
                                ),
                            ],
                          ),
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

/// A text badge: the words carry the meaning, the outline only frames them.
class _Badge extends StatelessWidget {
  const _Badge({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outline),
        borderRadius: BorderRadius.circular(GolpoRadii.sm),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(label, style: theme.textTheme.labelSmall),
      ),
    );
  }
}

/// A word of the plugin, such as "M4B". It must not pass for a [_Badge]: no
/// outline and no rounded corners, but a quiet filled box in the secondary text
/// colour.
class _PluginTag extends StatelessWidget {
  const _PluginTag({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// The cover: library covers come from the library's own files, plugin
/// covers only through [SearchCoverCache] (the host). The typographic
/// placeholder is what [BookCover] draws without bytes.
class _Cover extends ConsumerWidget {
  const _Cover({required this.result});

  final SearchResultVm result;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = searchResultCoverKey(result.source.id, result.itemId);
    Widget cover(Uint8List? bytes) => BookCover(
      key: key,
      title: result.title,
      imageBytes: bytes,
      size: searchRowCoverSize,
    );
    final path = result.coverPath;
    if (path != null) return cover(ref.watch(coverBytesProvider(path)).value);
    final url = result.coverUrl;
    if (url == null || result.source.kind == SearchSourceKind.library) {
      return cover(null);
    }
    return FutureBuilder<Uint8List?>(
      future: ref.read(searchCoverCacheProvider).cover(result.source.id, url),
      builder: (context, snapshot) => cover(snapshot.data),
    );
  }
}

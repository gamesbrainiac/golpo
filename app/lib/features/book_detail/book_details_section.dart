/// The details of a library book below its actions: narrators, series,
/// description, publisher, release date, language and ISBN, each only when it
/// has a value, and one quiet line saying where they came from
/// (complete-book-details task 3.3).
///
/// Everything is text: a description from a file or a plugin is never read as
/// markup. A long one is shortened with "Show more".
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/book_detail/book_details_text.dart';
import 'package:golpo/features/book_detail/library_book_providers.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const bookDetailsKey = ValueKey('book-details');
const bookDetailsSourceKey = ValueKey('book-details-source');
const bookDescriptionToggleKey = ValueKey('book-description-toggle');

const _descriptionLines = 5;

/// The words for where [source] came from. [pluginNames] maps plugin ids to
/// names, or is null while the installed plugins are not known.
String detailSourceText(DetailSource source, Map<String, String>? pluginNames) {
  switch (source.origin) {
    case DetailOrigin.user:
      return BookDetailsText.fromYou;
    case DetailOrigin.file:
      return BookDetailsText.fromFile;
    case DetailOrigin.plugin:
      if (pluginNames == null) return BookDetailsText.fromUnknownPlugin;
      final name = pluginNames[source.pluginId]?.trim();
      return name == null || name.isEmpty
          ? BookDetailsText.fromRemovedPlugin
          : 'From $name';
  }
}

/// The details block of [bookId]; nothing while there is nothing to show.
class BookDetailsSection extends ConsumerWidget {
  const BookDetailsSection({required this.bookId, super.key});

  final String bookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meta = ref.watch(libraryBookMetadataProvider(bookId)).value;
    if (meta == null) return const SizedBox.shrink();
    final names = ref
        .watch(installedPluginsProvider)
        .whenData((all) => {for (final p in all) p.pluginId: p.name})
        .value;

    final shown = <MissingDetail, String>{
      for (final field in _fields) field: ?_text(meta, field),
    };
    if (shown.isEmpty) return const SizedBox.shrink();

    final bySource = <String, List<MissingDetail>>{};
    for (final field in shown.keys) {
      final source = meta[field].source;
      if (source == null) continue;
      bySource
          .putIfAbsent(detailSourceText(source, names), () => [])
          .add(field);
    }
    final theme = Theme.of(context);
    return Padding(
      key: bookDetailsKey,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            container: true,
            child: Text(
              BookDetailsText.heading,
              style: theme.textTheme.titleMedium,
            ),
          ),
          for (final MapEntry(:key, :value) in shown.entries)
            key == MissingDetail.description
                ? _Description(text: value)
                : _Row(label: BookDetailsText.label(key), value: value),
          if (bySource.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                BookDetailsText.sources(bySource),
                key: bookDetailsSourceKey,
                style: theme.textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  static const _fields = [
    MissingDetail.narrators,
    MissingDetail.series,
    MissingDetail.description,
    MissingDetail.publisher,
    MissingDetail.releaseDate,
    MissingDetail.language,
    MissingDetail.isbn,
  ];

  static String? _text(BookMetadata meta, MissingDetail field) {
    final String? text = switch (field) {
      MissingDetail.narrators => meta.narrators.value?.join(', '),
      MissingDetail.series =>
        meta.series.value == null
            ? null
            : BookDetailsText.series(meta.series.value!),
      MissingDetail.language =>
        // Its name, such as "English"; the code where Golpo knows none.
        SearchStrings.languageName(meta.language.value) ?? meta.language.value,
      _ => meta[field].value as String?,
    };
    return text == null || text.trim().isEmpty ? null : text;
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: '$label: $value',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: theme.textTheme.labelMedium),
            Text(value, style: theme.textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

/// A description as plain text, cut after a few lines until "Show more".
class _Description extends StatefulWidget {
  const _Description({required this.text});

  final String text;

  @override
  State<_Description> createState() => _DescriptionState();
}

class _DescriptionState extends State<_Description> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium;
    final label = BookDetailsText.label(MissingDetail.description);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelMedium),
          LayoutBuilder(
            builder: (context, box) {
              final painter = TextPainter(
                text: TextSpan(text: widget.text, style: style),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                maxLines: _descriptionLines,
              )..layout(maxWidth: box.maxWidth);
              final long = painter.didExceedMaxLines;
              painter.dispose();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.text,
                    style: style,
                    maxLines: _open ? null : _descriptionLines,
                    overflow: _open ? null : TextOverflow.ellipsis,
                  ),
                  if (long)
                    TextButton(
                      key: bookDescriptionToggleKey,
                      style: const ButtonStyle(
                        minimumSize: WidgetStatePropertyAll(Size(48, 48)),
                      ),
                      onPressed: () => setState(() => _open = !_open),
                      child: Text(
                        _open
                            ? BookDetailsText.showLess
                            : BookDetailsText.showMore,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// One text row of the Link a text screen (add-companion-texts task 1.17):
/// title, author, format, size and source as plain text, read as one
/// sentence, with a 44 pt target. A row that cannot be chosen says why.
library;

import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/link/link_text_strings.dart';
import 'package:golpo_core/golpo_core.dart'
    show GolpoRadii, SearchStrings, formatStorageSize;
import 'package:material_ui/material_ui.dart';

/// Key of a plugin result row.
ValueKey<String> linkTextResultKey(String sourceId, String itemId) =>
    ValueKey('link-text-result:$sourceId:$itemId');

/// Key of an on-device row.
ValueKey<String> linkTextDeviceKey(String textId) =>
    ValueKey('link-text-device:$textId');

class LinkTextRow extends StatelessWidget {
  const LinkTextRow({
    required this.title,
    required this.author,
    required this.format,
    required this.sizeBytes,
    required this.source,
    required this.onTap,
    required this.inkKey,
    this.note,
    this.disabledReason,
    this.offers,
    this.badge,
    this.language,
    super.key,
  });

  final String title;
  final String author;

  /// "EPUB", "MOBI" or "TXT".
  final String format;
  final int? sizeBytes;

  /// The plugin's name, or where the text came from.
  final String source;

  /// A status the row carries besides its source ("on this device").
  final String? note;

  /// Every format the result is offered in with its size ("EPUB 1.1 MB"),
  /// read as one list; null for a text on the device (then [format] and
  /// [sizeBytes] speak).
  final List<String>? offers;

  /// The language's name ("English"), shown and read after the author; null
  /// leaves it out.
  final String? language;

  /// The badge words ("Free text"): shown as text and read last.
  final String? badge;

  /// Why the row cannot be chosen, or null when it can.
  final String? disabledReason;
  final VoidCallback onTap;
  final Key inkKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = disabledReason == null;
    final shownTitle = CompanionCardText.clip(title);
    final shownAuthor = CompanionCardText.clip(author);
    final offered = offers;
    final shownLanguage = language == null || language!.isEmpty
        ? null
        : language;
    final details = [
      if (shownAuthor.isNotEmpty) shownAuthor,
      ?shownLanguage,
      if (offered != null)
        SearchStrings.people(offered)
      else ...[
        format,
        if (sizeBytes != null) formatStorageSize(sizeBytes!),
      ],
      source,
    ].join(' · ');
    final extras = [?note, ?disabledReason, ?badge];
    final spoken = offered != null
        // A plugin result sits under its plugin's heading: the source is not
        // repeated.
        ? [
            shownTitle,
            if (shownAuthor.isNotEmpty) shownAuthor,
            ?shownLanguage,
            SearchStrings.people(offered),
            ...extras,
          ].join(', ')
        : LinkTextStrings.rowLabel(
            title: shownTitle,
            author: shownAuthor,
            format: format,
            sizeBytes: sizeBytes,
            source: source,
            note: extras.isEmpty ? null : extras.join(', '),
          );
    final muted = theme.colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      enabled: enabled,
      label: spoken,
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: InkWell(
        key: inkKey,
        onTap: enabled ? onTap : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  shownTitle,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: enabled ? null : muted,
                  ),
                ),
                Text(
                  details,
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
                if (note != null)
                  Text(note!, style: theme.textTheme.labelMedium),
                if (disabledReason != null)
                  Text(disabledReason!, style: theme.textTheme.labelMedium),
                if (badge != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: theme.colorScheme.outline),
                        borderRadius: BorderRadius.circular(GolpoRadii.sm),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Text(badge!, style: theme.textTheme.labelSmall),
                      ),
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

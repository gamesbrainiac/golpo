/// Text items and the `searchTexts` result (task 4.15; plugin-host-api spec,
/// "Text search contract").
///
/// ```text
/// searchTexts result  { items: [item], nextPage?: string }
/// item                { id, title, authors: [string], language?,
///                       formats: [{ format, sizeBytes?, label? }] }
/// format              "epub" | "mobi" | "txt"   (exact, lower case)
/// ```
///
/// Same shape rules as `search` (`validateSearchResult`): a result that is
/// not an object or has no `items` list is rejected, each item is validated
/// alone, a duplicate `id` drops the later item, at most
/// `ContractLimits.maxTextSearchItems` valid items are kept (the rest is one
/// `too-many` truncation) and an invalid `nextPage` ends paging.
///
/// Per-item dropping: `id`, `title` and `authors` are required. A text item
/// carries no availability, price or credit cost, so an item with a non-null
/// `availability` or `price` key (any value, `owned` and `free` included) is
/// dropped with `unsupported-availability`; null counts as absent. An item
/// whose `formats` is missing, not a list or left with no valid entry is
/// dropped too. An invalid `language` is dropped alone.
///
/// Per-format dropping: an entry that is not an object, or whose `format` is
/// not exactly one of [TextFormat.values] (case-sensitive), or repeats an
/// earlier entry's format, is removed with a `field-dropped` issue and the
/// item is kept. An invalid `sizeBytes` (negative, fractional, beyond 2^53-1,
/// not a number) is ignored (size unknown) and an invalid `label` is
/// dropped, each with an issue, the entry kept. Unknown fields are ignored.
library;

import 'book_item.dart';
import 'contract_equality.dart';
import 'contract_limits.dart';
import 'contract_reader.dart';
import 'contract_result.dart';
import 'contract_text.dart';

/// The closed set of text formats a plugin may offer (spec: `epub`, `mobi`,
/// `txt`).
enum TextFormat {
  epub('epub'),
  mobi('mobi'),
  txt('txt');

  const TextFormat(this.wireName);

  /// The `format` string a plugin sends.
  final String wireName;

  /// The format named exactly [wireName] (case-sensitive), or null.
  static TextFormat? fromWireName(String wireName) {
    for (final f in values) {
      if (f.wireName == wireName) return f;
    }
    return null;
  }
}

/// One format a text is offered in.
final class TextFormatOffer {
  const TextFormatOffer({required this.format, this.sizeBytes, this.label});

  final TextFormat format;

  /// Null when unknown.
  final int? sizeBytes;

  /// A short display label, null when absent.
  final String? label;

  @override
  bool operator ==(Object other) =>
      other is TextFormatOffer &&
      other.format == format &&
      other.sizeBytes == sizeBytes &&
      other.label == label;

  @override
  int get hashCode => Object.hash(format, sizeBytes, label);

  @override
  String toString() => 'TextFormatOffer(${format.wireName}, $sizeBytes)';
}

/// A validated text search item. It has no availability, price or cost.
final class TextItem {
  /// Copies [authors] and [formats] into unmodifiable lists.
  TextItem({
    required this.id,
    required this.title,
    required List<String> authors,
    required List<TextFormatOffer> formats,
    this.language,
  }) : authors = List.unmodifiable(authors),
       formats = List.unmodifiable(formats);

  final String id;
  final String title;
  final List<String> authors;

  /// Canonical BCP 47 tag, null when absent or invalid.
  final String? language;

  /// Never empty when validated, at most one entry per format, in plugin
  /// order.
  final List<TextFormatOffer> formats;

  /// The offer for [format], or null when the text lacks it.
  TextFormatOffer? offerFor(TextFormat format) {
    for (final o in formats) {
      if (o.format == format) return o;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is TextItem &&
      other.id == id &&
      other.title == title &&
      listsEqual(other.authors, authors) &&
      other.language == language &&
      listsEqual(other.formats, formats);

  @override
  int get hashCode => Object.hash(
    id,
    title,
    Object.hashAll(authors),
    language,
    Object.hashAll(formats),
  );

  @override
  String toString() => 'TextItem($id, $title)';
}

/// One page of text search results.
final class TextSearchPage {
  TextSearchPage({required List<TextItem> items, this.nextPage})
    : items = List.unmodifiable(items);

  final List<TextItem> items;

  /// Opaque token for the next page, null when there is none.
  final String? nextPage;

  @override
  bool operator ==(Object other) =>
      other is TextSearchPage &&
      listsEqual(other.items, items) &&
      other.nextPage == nextPage;

  @override
  int get hashCode => Object.hash(Object.hashAll(items), nextPage);

  @override
  String toString() => 'TextSearchPage(${items.length} items, $nextPage)';
}

/// Validates the result of `searchTexts`. Never throws.
ContractResult<TextSearchPage> validateTextSearchResult(
  Object? json,
  ContractContext context,
) {
  final root = ObjectReader.of(json, '');
  if (root == null) {
    return const ContractRejected(
      ContractRejection(ContractReason.notAnObject, ''),
    );
  }
  final rawItems = root.list('items', required: true);
  if (rawItems == null) {
    final fatal = root.fatal;
    return ContractRejected(
      ContractRejection(fatal?.reason ?? ContractReason.notAList, 'items'),
    );
  }
  final log = IssueLog();
  final nextPage = readPageToken(root.raw('nextPage'), log);
  final items = <TextItem>[];
  final seen = <String>{};
  for (var i = 0; i < rawItems.length; i++) {
    if (items.length >= ContractLimits.maxTextSearchItems) {
      log.add(
        ContractIssue(
          kind: ContractIssueKind.truncated,
          path: 'items',
          reason: ContractReason.tooMany,
          index: i,
        ),
      );
      break;
    }
    final item = readListedItem(
      rawItems[i],
      'items[$i]',
      i,
      context,
      log,
      seen,
      readTextItem,
      (item) => item.id,
    );
    if (item != null) items.add(item);
  }
  return log.accept(TextSearchPage(items: items, nextPage: nextPage));
}

/// Reads one text item from [r]; null (with `r.fatal` set) when a required
/// field is missing or invalid, or the item carries availability or price.
TextItem? readTextItem(ObjectReader r, ContractContext context) {
  final id = r.id('id');
  final title = r.text(
    'title',
    maxLength: ContractLimits.titleMaxLength,
    required: true,
  );
  final authors = readPeople(r, 'authors', required: true);
  final language = _language(r);
  for (final key in const ['availability', 'price']) {
    if (r.raw(key) != null) {
      r.failField(key, ContractReason.unsupportedAvailability);
    }
  }
  final formats = _formats(r);
  if (r.fatal != null ||
      id == null ||
      title == null ||
      authors == null ||
      formats == null) {
    return null;
  }
  return TextItem(
    id: id,
    title: title,
    authors: authors,
    language: language,
    formats: formats,
  );
}

String? _language(ObjectReader r) {
  final v = r.raw('language');
  if (v == null) return null;
  final tag = v is String ? canonicalLanguageTag(v) : null;
  if (tag == null) {
    r.dropField(
      'language',
      v is String ? ContractReason.invalidLanguage : ContractReason.wrongType,
    );
  }
  return tag;
}

/// The valid, distinct format entries; null after failing the item.
List<TextFormatOffer>? _formats(ObjectReader r) {
  final list = r.list('formats', required: true);
  if (list == null) return null;
  final out = <TextFormatOffer>[];
  final seen = <TextFormat>{};
  for (var j = 0; j < list.length; j++) {
    final path = '${r.fieldPath('formats')}[$j]';
    if (j >= ContractLimits.maxTextFormatEntries) {
      r.issues.add(
        ContractIssue(
          kind: ContractIssueKind.truncated,
          path: r.fieldPath('formats'),
          reason: ContractReason.tooMany,
          index: r.index,
        ),
      );
      break;
    }
    final entry = ObjectReader.of(list[j], path, index: r.index);
    ContractReason? problem;
    TextFormat? format;
    if (entry == null) {
      problem = ContractReason.notAnObject;
    } else {
      final raw = entry.raw('format');
      if (raw == null) {
        problem = ContractReason.missingField;
      } else if (raw is! String) {
        problem = ContractReason.wrongType;
      } else {
        format = TextFormat.fromWireName(raw);
        if (format == null) {
          problem = ContractReason.unknownValue;
        } else if (!seen.add(format)) {
          problem = ContractReason.duplicateId;
        }
      }
    }
    if (problem != null || entry == null || format == null) {
      r.issues.add(
        ContractIssue(
          kind: ContractIssueKind.fieldDropped,
          path: path,
          reason: problem ?? ContractReason.wrongType,
          index: r.index,
        ),
      );
      continue;
    }
    final size = entry.integer('sizeBytes');
    final label = entry.text(
      'label',
      maxLength: ContractLimits.textFormatLabelMaxLength,
    );
    r.issues.addAll(entry.issues);
    out.add(TextFormatOffer(format: format, sizeBytes: size, label: label));
  }
  if (out.isEmpty) {
    r.failField('formats', ContractReason.empty);
    return null;
  }
  return out;
}

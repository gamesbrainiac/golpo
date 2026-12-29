/// Search items, availability and the `search` result (task 4.2).
///
/// ```text
/// search result  { items: [item], nextPage?: string }
/// item           { id, title, authors: [string], narrators?: [string],
///                  durationSeconds?, coverUrl?, availability, tags? }
/// availability   "owned" | "free" | { credits: 1..1000 }
/// ```
///
/// Drop rules: a result that is not an object, or has no `items` list, is
/// rejected (`invalid-output`). Each item is validated alone and dropped on
/// the first failing required field (`id`, `title`, `authors`,
/// `availability`), a duplicate `id` (the later one goes), or a price
/// availability. An invalid optional field is dropped and the item kept. At
/// most `ContractLimits.maxSearchItems` valid items are kept; the rest are
/// reported as one `too-many` truncation. An invalid `nextPage` ends paging
/// and is reported.
library;

import 'contract_equality.dart';
import 'contract_limits.dart';
import 'contract_reader.dart';
import 'contract_result.dart';
import 'contract_text.dart';
import 'item_tags.dart';

/// How a title can be obtained. Prices are not supported by design.
sealed class PluginAvailability {
  const PluginAvailability();
}

/// Already in the user's account.
final class OwnedAvailability extends PluginAvailability {
  const OwnedAvailability();

  @override
  bool operator ==(Object other) => other is OwnedAvailability;

  @override
  int get hashCode => 1;

  @override
  String toString() => 'owned';
}

/// Free to download.
final class FreeAvailability extends PluginAvailability {
  const FreeAvailability();

  @override
  bool operator ==(Object other) => other is FreeAvailability;

  @override
  int get hashCode => 2;

  @override
  String toString() => 'free';
}

/// Obtainable for [credits] credits.
final class CreditAvailability extends PluginAvailability {
  const CreditAvailability(this.credits);

  final int credits;

  @override
  bool operator ==(Object other) =>
      other is CreditAvailability && other.credits == credits;

  @override
  int get hashCode => Object.hash(3, credits);

  @override
  String toString() => 'credits: $credits';
}

/// A validated search item (also the base fields of details).
final class PluginBookItem {
  const PluginBookItem({
    required this.id,
    required this.title,
    required this.authors,
    required this.availability,
    this.narrators = const [],
    this.durationSeconds,
    this.coverUrl,
    this.tags = const [],
  });

  final String id;
  final String title;
  final List<String> authors;
  final List<String> narrators;
  final int? durationSeconds;
  final Uri? coverUrl;
  final PluginAvailability availability;

  /// The plugin's own tags, such as "M4B": at most
  /// `ContractLimits.maxItemTags`, never a price or a badge of the app.
  final List<String> tags;

  @override
  bool operator ==(Object other) =>
      other is PluginBookItem &&
      other.id == id &&
      other.title == title &&
      listsEqual(other.authors, authors) &&
      listsEqual(other.narrators, narrators) &&
      other.durationSeconds == durationSeconds &&
      other.coverUrl == coverUrl &&
      other.availability == availability &&
      listsEqual(other.tags, tags);

  @override
  int get hashCode => Object.hash(
    id,
    title,
    Object.hashAll(authors),
    Object.hashAll(narrators),
    durationSeconds,
    coverUrl,
    availability,
    Object.hashAll(tags),
  );

  @override
  String toString() => 'PluginBookItem($id, $title)';
}

/// One page of search results.
final class PluginSearchPage {
  const PluginSearchPage({required this.items, this.nextPage});

  final List<PluginBookItem> items;

  /// Opaque token for the next page, null when there is none.
  final String? nextPage;

  @override
  bool operator ==(Object other) =>
      other is PluginSearchPage &&
      listsEqual(other.items, items) &&
      other.nextPage == nextPage;

  @override
  int get hashCode => Object.hash(Object.hashAll(items), nextPage);

  @override
  String toString() => 'PluginSearchPage(${items.length} items, $nextPage)';
}

/// Validates the result of `search`.
ContractResult<PluginSearchPage> validateSearchResult(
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
  final items = <PluginBookItem>[];
  final seen = <String>{};
  for (var i = 0; i < rawItems.length; i++) {
    if (items.length >= ContractLimits.maxSearchItems) {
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
      readBookItem,
      (item) => item.id,
    );
    if (item != null) items.add(item);
  }
  return log.accept(
    PluginSearchPage(items: List.unmodifiable(items), nextPage: nextPage),
  );
}

/// Reads an optional opaque page token; an invalid one is dropped with an issue.
String? readPageToken(Object? raw, IssueLog log) {
  if (raw == null) return null;
  if (raw is String &&
      isValidOpaqueId(raw, maxLength: ContractLimits.pageTokenMaxLength)) {
    return raw;
  }
  log.add(
    ContractIssue(
      kind: ContractIssueKind.fieldDropped,
      path: 'nextPage',
      reason: raw is String
          ? ContractReason.invalidId
          : ContractReason.wrongType,
    ),
  );
  return null;
}

/// Validates one element of a result list with [read], applying the shared
/// per-item drop rules: not an object, a failed required field and a repeated
/// id (from [idOf], tracked in [seen]) drop the item with an issue in [log].
/// Returns the item, or null when it was dropped.
T? readListedItem<T>(
  Object? element,
  String path,
  int index,
  ContractContext context,
  IssueLog log,
  Set<String> seen,
  T? Function(ObjectReader reader, ContractContext context) read,
  String Function(T value) idOf,
) {
  final reader = ObjectReader.of(element, path, index: index);
  if (reader == null) {
    log.add(
      ContractIssue(
        kind: ContractIssueKind.itemDropped,
        path: path,
        reason: ContractReason.notAnObject,
        index: index,
      ),
    );
    return null;
  }
  final value = read(reader, context);
  final fatal = reader.fatal;
  if (value == null || fatal != null) {
    log.add(
      fatal ??
          ContractIssue(
            kind: ContractIssueKind.itemDropped,
            path: path,
            reason: ContractReason.wrongType,
            index: index,
          ),
    );
    return null;
  }
  if (!seen.add(idOf(value))) {
    log.add(
      ContractIssue(
        kind: ContractIssueKind.itemDropped,
        path: path,
        reason: ContractReason.duplicateId,
        index: index,
      ),
    );
    return null;
  }
  log.addAll(reader.issues);
  return value;
}

/// Reads the search item fields from [r]; null (with `r.fatal` set) when a
/// required field is missing or invalid.
PluginBookItem? readBookItem(ObjectReader r, ContractContext context) {
  final id = r.id('id');
  final title = r.text(
    'title',
    maxLength: ContractLimits.titleMaxLength,
    required: true,
  );
  final authors = readPeople(r, 'authors', required: true);
  final narrators = readPeople(r, 'narrators', required: false);
  final duration = r.integer(
    'durationSeconds',
    max: ContractLimits.maxDurationSeconds,
  );
  final cover = r.url(
    'coverUrl',
    allowlist: context.coverUrlsMustBeAllowlisted ? context.allowlist : null,
  );
  final availability = _availability(r);
  final tags = readItemTags(r, allowed: context.itemTagsAllowed);
  if (r.fatal != null ||
      id == null ||
      title == null ||
      authors == null ||
      availability == null) {
    return null;
  }
  return PluginBookItem(
    id: id,
    title: title,
    authors: List.unmodifiable(authors),
    narrators: List.unmodifiable(narrators ?? const <String>[]),
    durationSeconds: duration,
    coverUrl: cover,
    availability: availability,
    tags: tags,
  );
}

/// Reads a list of display names under [key]; bad entries are dropped with an
/// issue and at most `ContractLimits.maxPeople` are kept.
List<String>? readPeople(ObjectReader r, String key, {required bool required}) {
  final list = r.list(key, required: required);
  if (list == null) return null;
  final out = <String>[];
  for (var i = 0; i < list.length; i++) {
    final v = list[i];
    ContractReason? problem;
    if (v is! String) {
      problem = ContractReason.wrongType;
    } else {
      final t = readDisplayText(
        v,
        maxLength: ContractLimits.personNameMaxLength,
      );
      if (t.text != null) {
        if (out.length >= ContractLimits.maxPeople) {
          r.issues.add(
            ContractIssue(
              kind: ContractIssueKind.truncated,
              path: '${r.path.isEmpty ? '' : '${r.path}.'}$key',
              reason: ContractReason.tooMany,
              index: r.index,
            ),
          );
          break;
        }
        out.add(t.text!);
        continue;
      }
      problem = t.tooLong ? ContractReason.tooLong : ContractReason.empty;
    }
    r.issues.add(
      ContractIssue(
        kind: ContractIssueKind.fieldDropped,
        path: '${r.path.isEmpty ? '' : '${r.path}.'}$key[$i]',
        reason: problem,
        index: r.index,
      ),
    );
  }
  return out;
}

PluginAvailability? _availability(ObjectReader r) {
  final v = r.raw('availability');
  if (v == null) {
    r.failField('availability', ContractReason.missingField);
    return null;
  }
  if (v is String) {
    if (v == 'owned') return const OwnedAvailability();
    if (v == 'free') return const FreeAvailability();
    r.failField('availability', ContractReason.unknownValue);
    return null;
  }
  final map = asJsonObject(v);
  if (map == null) {
    r.failField('availability', ContractReason.wrongType);
    return null;
  }
  if (map.containsKey('price')) {
    r.failField('availability', ContractReason.unsupportedAvailability);
    return null;
  }
  if (!map.containsKey('credits')) {
    r.failField('availability', ContractReason.unknownValue);
    return null;
  }
  final raw = map['credits'];
  final credits = asExactInteger(raw);
  if (raw is! num) {
    r.failField('availability', ContractReason.wrongType);
  } else if (credits == null ||
      credits < 1 ||
      credits > ContractLimits.maxCredits) {
    r.failField('availability', ContractReason.outOfRange);
  } else {
    return CreditAvailability(credits);
  }
  return null;
}

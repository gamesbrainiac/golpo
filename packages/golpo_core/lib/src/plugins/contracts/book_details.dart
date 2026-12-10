/// Book details and metadata candidates (task 4.2).
///
/// ```text
/// details    item fields + { description?, publisher?, releaseDate?,
///            language?, series?: { name, position? },
///            chapters?: [{ title, durationSeconds? }],
///            sampleUrl?, sizeBytes?, acquireMethods?: ["free" | "credit"] }
/// candidate  details + { confidence: 0..1 }
/// ```
///
/// `getDetails` resolving to a non-object, or to an object failing a
/// required item field (or carrying another `id` than the one requested), is
/// rejected as a whole. Every extra field is optional and dropped alone when
/// invalid: `sampleUrl` not HTTPS or off the allowlist, `sizeBytes` negative
/// or not an integer, `releaseDate` not `YYYY[-MM[-DD]]`, `language` not
/// BCP 47, `series` without a name. `chapters` is order-sensitive, so one bad
/// chapter drops the whole list. Unknown acquire methods are ignored.
/// `lookupMetadata` must resolve to a list; candidates failing validation,
/// lacking `confidence` or repeating an id are dropped one by one, at most 10
/// are kept (in plugin order) and then ordered by confidence, highest first.
library;

import 'book_item.dart';
import 'contract_equality.dart';
import 'contract_limits.dart';
import 'contract_reader.dart';
import 'contract_result.dart';
import 'contract_text.dart';

/// Ways a title can be acquired through a plugin. Anything else is ignored.
enum AcquireMethod {
  free('free'),
  credit('credit');

  const AcquireMethod(this.wireName);

  final String wireName;
}

/// Series membership.
final class PluginSeries {
  const PluginSeries({required this.name, this.position});

  final String name;

  /// Position in the series (may be fractional, such as 1.5).
  final double? position;

  @override
  bool operator ==(Object other) =>
      other is PluginSeries && other.name == name && other.position == position;

  @override
  int get hashCode => Object.hash(name, position);

  @override
  String toString() => 'PluginSeries($name, $position)';
}

/// One chapter listed by a plugin.
final class PluginChapter {
  const PluginChapter({required this.title, this.durationSeconds});

  final String title;
  final int? durationSeconds;

  @override
  bool operator ==(Object other) =>
      other is PluginChapter &&
      other.title == title &&
      other.durationSeconds == durationSeconds;

  @override
  int get hashCode => Object.hash(title, durationSeconds);

  @override
  String toString() => 'PluginChapter($title, $durationSeconds)';
}

/// Validated `getDetails` result.
final class PluginBookDetails {
  const PluginBookDetails({
    required this.item,
    this.description,
    this.publisher,
    this.releaseDate,
    this.language,
    this.series,
    this.chapters = const [],
    this.sampleUrl,
    this.sizeBytes,
    this.acquireMethods = const [],
  });

  /// The search item fields.
  final PluginBookItem item;
  final String? description;
  final String? publisher;
  final PluginReleaseDate? releaseDate;

  /// Canonical BCP 47 tag.
  final String? language;
  final PluginSeries? series;
  final List<PluginChapter> chapters;

  /// HTTPS URL on the plugin's allowlist.
  final Uri? sampleUrl;

  /// Total download size in bytes.
  final int? sizeBytes;
  final List<AcquireMethod> acquireMethods;

  String get id => item.id;

  @override
  bool operator ==(Object other) =>
      other is PluginBookDetails &&
      other.item == item &&
      other.description == description &&
      other.publisher == publisher &&
      other.releaseDate == releaseDate &&
      other.language == language &&
      other.series == series &&
      listsEqual(other.chapters, chapters) &&
      other.sampleUrl == sampleUrl &&
      other.sizeBytes == sizeBytes &&
      listsEqual(other.acquireMethods, acquireMethods);

  @override
  int get hashCode => Object.hash(
    item,
    description,
    publisher,
    releaseDate,
    language,
    series,
    Object.hashAll(chapters),
    sampleUrl,
    sizeBytes,
    Object.hashAll(acquireMethods),
  );

  @override
  String toString() => 'PluginBookDetails(${item.id})';
}

/// A metadata lookup candidate.
final class PluginMetadataCandidate {
  const PluginMetadataCandidate({
    required this.details,
    required this.confidence,
  });

  final PluginBookDetails details;

  /// 0..1.
  final double confidence;

  String get id => details.id;

  @override
  bool operator ==(Object other) =>
      other is PluginMetadataCandidate &&
      other.details == details &&
      other.confidence == confidence;

  @override
  int get hashCode => Object.hash(details, confidence);

  @override
  String toString() => 'PluginMetadataCandidate($id, $confidence)';
}

/// Validates the result of `getDetails`. When [expectedId] is given, details
/// for another id are rejected (`id-mismatch`).
ContractResult<PluginBookDetails> validateDetails(
  Object? json,
  ContractContext context, {
  String? expectedId,
}) {
  final reader = ObjectReader.of(json, '');
  if (reader == null) {
    return const ContractRejected(
      ContractRejection(ContractReason.notAnObject, ''),
    );
  }
  final details = readBookDetails(reader, context);
  final fatal = reader.fatal;
  if (details == null || fatal != null) {
    return ContractRejected(
      ContractRejection(
        fatal?.reason ?? ContractReason.wrongType,
        fatal?.path ?? '',
      ),
    );
  }
  if (expectedId != null && details.id != expectedId) {
    return const ContractRejected(
      ContractRejection(ContractReason.idMismatch, 'id'),
    );
  }
  final log = IssueLog()..addAll(reader.issues);
  return log.accept(details);
}

/// Validates the result of `lookupMetadata`: a list of candidates.
ContractResult<List<PluginMetadataCandidate>> validateMetadataResult(
  Object? json,
  ContractContext context,
) {
  if (json is! List) {
    return ContractRejected(
      ContractRejection(
        json == null ? ContractReason.missingField : ContractReason.notAList,
        '',
      ),
    );
  }
  final log = IssueLog();
  final seen = <String>{};
  final kept = <PluginMetadataCandidate>[];
  for (var i = 0; i < json.length; i++) {
    if (kept.length >= ContractLimits.maxMetadataCandidates) {
      log.add(
        ContractIssue(
          kind: ContractIssueKind.truncated,
          path: '',
          reason: ContractReason.tooMany,
          index: i,
        ),
      );
      break;
    }
    final candidate = readListedItem(
      json[i],
      '[$i]',
      i,
      context,
      log,
      seen,
      _readCandidate,
      (c) => c.id,
    );
    if (candidate != null) kept.add(candidate);
  }
  final order = [for (var i = 0; i < kept.length; i++) i]
    ..sort((a, b) {
      final c = kept[b].confidence.compareTo(kept[a].confidence);
      return c != 0 ? c : a.compareTo(b);
    });
  return log.accept(
    List<PluginMetadataCandidate>.unmodifiable([
      for (final i in order) kept[i],
    ]),
  );
}

PluginMetadataCandidate? _readCandidate(
  ObjectReader r,
  ContractContext context,
) {
  final details = readBookDetails(r, context);
  final confidence = r.number('confidence', min: 0, max: 1, required: true);
  if (details == null || confidence == null || r.fatal != null) return null;
  return PluginMetadataCandidate(details: details, confidence: confidence);
}

/// Reads details fields from [r]; null with `r.fatal` set when a required
/// item field is invalid.
PluginBookDetails? readBookDetails(ObjectReader r, ContractContext context) {
  final item = readBookItem(r, context);
  if (item == null) return null;
  final description = r.text(
    'description',
    maxLength: ContractLimits.descriptionMaxLength,
    shape: TextShape.multiLine,
    truncate: true,
  );
  final publisher = r.text(
    'publisher',
    maxLength: ContractLimits.publisherMaxLength,
  );
  return PluginBookDetails(
    item: item,
    description: description,
    publisher: publisher,
    releaseDate: _releaseDate(r),
    language: _language(r),
    series: _series(r),
    chapters: readChapters(r),
    sampleUrl: r.url('sampleUrl', allowlist: context.allowlist),
    sizeBytes: r.integer('sizeBytes'),
    acquireMethods: _acquireMethods(r),
  );
}

PluginReleaseDate? _releaseDate(ObjectReader r) {
  final v = r.raw('releaseDate');
  if (v == null) return null;
  final date = v is String ? PluginReleaseDate.tryParse(v) : null;
  if (date == null) {
    r.dropField(
      'releaseDate',
      v is String ? ContractReason.invalidDate : ContractReason.wrongType,
    );
  }
  return date;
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

PluginSeries? _series(ObjectReader r) {
  final v = r.raw('series');
  if (v == null) return null;
  final s = ObjectReader.of(v, r.fieldPath('series'), index: r.index);
  if (s == null) {
    r.dropField('series', ContractReason.wrongType);
    return null;
  }
  final name = s.text(
    'name',
    maxLength: ContractLimits.seriesNameMaxLength,
    required: true,
  );
  final position = s.number(
    'position',
    min: 0,
    max: ContractLimits.maxSeriesPosition.toDouble(),
  );
  if (name == null || s.fatal != null) {
    r.dropField('series', s.fatal?.reason ?? ContractReason.missingField);
    return null;
  }
  r.issues.addAll(s.issues);
  return PluginSeries(name: name, position: position);
}

/// Reads the optional `chapters` list of [r]: `[{ title, durationSeconds? }]`
/// in order. The list is order-sensitive, so one bad chapter drops the whole
/// field (with an issue); shared with download descriptors.
List<PluginChapter> readChapters(ObjectReader r) {
  final list = r.list('chapters');
  if (list == null) return const [];
  if (list.length > ContractLimits.maxChapters) {
    r.dropField('chapters', ContractReason.tooMany);
    return const [];
  }
  final out = <PluginChapter>[];
  final extra = <ContractIssue>[];
  for (var i = 0; i < list.length; i++) {
    final c = ObjectReader.of(
      list[i],
      r.fieldPath('chapters[$i]'),
      index: r.index,
    );
    if (c == null) {
      r.dropField('chapters', ContractReason.notAnObject);
      return const [];
    }
    final title = c.text(
      'title',
      maxLength: ContractLimits.chapterTitleMaxLength,
      required: true,
    );
    final duration = c.integer(
      'durationSeconds',
      max: ContractLimits.maxDurationSeconds,
    );
    if (title == null || c.fatal != null) {
      r.dropField('chapters', c.fatal?.reason ?? ContractReason.missingField);
      return const [];
    }
    extra.addAll(c.issues);
    out.add(PluginChapter(title: title, durationSeconds: duration));
  }
  r.issues.addAll(extra);
  return List.unmodifiable(out);
}

List<AcquireMethod> _acquireMethods(ObjectReader r) {
  final list = r.list('acquireMethods');
  if (list == null) return const [];
  final out = <AcquireMethod>[];
  final limit = list.length < ContractLimits.maxAcquireMethods
      ? list.length
      : ContractLimits.maxAcquireMethods;
  for (var i = 0; i < limit; i++) {
    final v = list[i];
    final method = switch (v) {
      'free' => AcquireMethod.free,
      'credit' => AcquireMethod.credit,
      _ => null,
    };
    if (method == null) {
      r.dropField('acquireMethods[$i]', ContractReason.unknownValue);
    } else if (!out.contains(method)) {
      out.add(method);
    }
  }
  return List.unmodifiable(out);
}

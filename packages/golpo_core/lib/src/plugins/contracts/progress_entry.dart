/// Progress-sync entries (task 4.2).
///
/// ```text
/// pullProgress result  [{ bookId, positionSeconds, finished, updatedAt }]
/// pushProgress result  { accepted: int in 0..pushed }
/// ```
///
/// `updatedAt` is an RFC 3339 timestamp with `Z` or an offset (see
/// `parseContractTimestamp`); the entry keeps it as UTC. `positionSeconds`
/// is a finite number in 0..one year (fractions allowed). `pullProgress`
/// must resolve to a list (else rejected). Every entry is validated alone:
/// any invalid or missing field, an `updatedAt` more than a day ahead of the
/// host clock (when the context has one), or a repeated `bookId` (the later
/// entry goes) drops the entry. At most
/// `ContractLimits.maxProgressEntries` valid entries are kept. A push result
/// that is not an object, lacks an integer `accepted`, or claims more than
/// was pushed is rejected.
library;

import 'book_item.dart';
import 'contract_limits.dart';
import 'contract_reader.dart';
import 'contract_result.dart';
import 'contract_text.dart';

/// One book's progress as a plugin reports it.
final class PluginProgressEntry {
  const PluginProgressEntry({
    required this.bookId,
    required this.positionSeconds,
    required this.finished,
    required this.updatedAt,
  });

  final String bookId;
  final double positionSeconds;
  final bool finished;

  /// UTC.
  final DateTime updatedAt;

  @override
  bool operator ==(Object other) =>
      other is PluginProgressEntry &&
      other.bookId == bookId &&
      other.positionSeconds == positionSeconds &&
      other.finished == finished &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(bookId, positionSeconds, finished, updatedAt);

  @override
  String toString() => 'PluginProgressEntry($bookId)';
}

/// Validated `pushProgress` result.
final class PluginPushResult {
  const PluginPushResult(this.accepted);

  /// How many of the pushed entries the plugin accepted.
  final int accepted;

  @override
  bool operator ==(Object other) =>
      other is PluginPushResult && other.accepted == accepted;

  @override
  int get hashCode => accepted.hashCode;

  @override
  String toString() => 'PluginPushResult($accepted)';
}

/// Validates the result of `pullProgress`.
ContractResult<List<PluginProgressEntry>> validateProgressPull(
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
  final kept = <PluginProgressEntry>[];
  for (var i = 0; i < json.length; i++) {
    if (kept.length >= ContractLimits.maxProgressEntries) {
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
    final entry = readListedItem(
      json[i],
      '[$i]',
      i,
      context,
      log,
      seen,
      _readEntry,
      (e) => e.bookId,
    );
    if (entry != null) kept.add(entry);
  }
  return log.accept(List<PluginProgressEntry>.unmodifiable(kept));
}

PluginProgressEntry? _readEntry(ObjectReader r, ContractContext context) {
  final bookId = r.id('bookId');
  final position = r.number(
    'positionSeconds',
    min: 0,
    max: ContractLimits.maxDurationSeconds.toDouble(),
    required: true,
  );
  final finished = r.boolean('finished', required: true);
  final updatedAt = _timestampField(r, 'updatedAt', context);
  if (r.fatal != null ||
      bookId == null ||
      position == null ||
      finished == null ||
      updatedAt == null) {
    return null;
  }
  return PluginProgressEntry(
    bookId: bookId,
    positionSeconds: position,
    finished: finished,
    updatedAt: updatedAt,
  );
}

DateTime? _timestampField(ObjectReader r, String key, ContractContext context) {
  final v = r.raw(key);
  if (v == null) {
    r.failField(key, ContractReason.missingField);
    return null;
  }
  if (v is! String) {
    r.failField(key, ContractReason.wrongType);
    return null;
  }
  final t = parseContractTimestamp(v);
  if (t == null) {
    r.failField(key, ContractReason.invalidDate);
    return null;
  }
  final now = context.now;
  if (now != null && t.isAfter(now.toUtc().add(ContractLimits.maxClockSkew))) {
    r.failField(key, ContractReason.futureTimestamp);
    return null;
  }
  return t;
}

/// Validates the result of `pushProgress`, given how many entries
/// ([pushedCount]) the host pushed.
ContractResult<PluginPushResult> validatePushResult(
  Object? json, {
  required int pushedCount,
}) {
  final r = ObjectReader.of(json, '');
  if (r == null) {
    return const ContractRejected(
      ContractRejection(ContractReason.notAnObject, ''),
    );
  }
  final accepted = r.integer('accepted', max: pushedCount, required: true);
  if (accepted == null) {
    return ContractRejected(
      ContractRejection(
        r.fatal?.reason ?? ContractReason.wrongType,
        'accepted',
      ),
    );
  }
  return ContractAccepted(PluginPushResult(accepted));
}

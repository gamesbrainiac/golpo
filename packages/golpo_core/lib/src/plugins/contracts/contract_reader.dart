/// Typed, never-throwing field readers over decoded plugin JSON (task 4.2).
///
/// Everything here treats the input as hostile: only the keys a contract
/// names are ever read, extra keys are ignored, and every read checks the
/// type. `null` counts as absent.
library;

import '../domain_allowlist.dart';
import 'contract_limits.dart';
import 'contract_result.dart';
import 'contract_text.dart';
import 'contract_url.dart';

/// What the validators need besides the JSON.
final class ContractContext {
  const ContractContext({
    required this.allowlist,
    this.now,
    this.coverUrlsMustBeAllowlisted = false,
    this.itemTagsAllowed = false,
  });

  /// The plugin's network allowlist (sample and file URLs must match it).
  final DomainAllowlist allowlist;

  /// The host clock, for the future-timestamp check of progress entries.
  /// Without it that check is skipped.
  final DateTime? now;

  /// The spec asks only for an HTTPS cover URL; set this to also require the
  /// allowlist.
  final bool coverUrlsMustBeAllowlisted;

  /// Whether the plugin declares a host API that has item tags
  /// (`itemTagsAllowedFor`). Without it the `tags` of an item are dropped.
  final bool itemTagsAllowed;
}

/// Collects issues for one result, capped at
/// `ContractLimits.maxReportedIssues`.
final class IssueLog {
  final List<ContractIssue> _issues = [];
  int _omitted = 0;

  List<ContractIssue> get issues => List.unmodifiable(_issues);
  int get omitted => _omitted;

  void add(ContractIssue issue) {
    if (_issues.length < ContractLimits.maxReportedIssues) {
      _issues.add(issue);
    } else {
      _omitted++;
    }
  }

  void addAll(Iterable<ContractIssue> issues) => issues.forEach(add);

  ContractAccepted<T> accept<T>(T value) =>
      ContractAccepted(value, issues: issues, omittedIssues: _omitted);
}

/// A decoded JSON object as a map, or null when it is not one (every key a
/// string).
Map<Object?, Object?>? asJsonObject(Object? json) {
  if (json is! Map) return null;
  for (final key in json.keys) {
    if (key is! String) return null;
  }
  return json;
}

/// Reads fields of one JSON object.
///
/// Optional reads that find something invalid record a field issue in
/// [issues] and return null. Required reads record the first failure in
/// [fatal] and return null; the caller then drops the item (or rejects the
/// result) and discards [issues].
final class ObjectReader {
  ObjectReader._(this._map, this.path, this.index);

  /// Reader for [json] at [path], or null when it is not an object.
  static ObjectReader? of(Object? json, String path, {int? index}) {
    final map = asJsonObject(json);
    return map == null ? null : ObjectReader._(map, path, index);
  }

  final Map<Object?, Object?> _map;

  /// Path prefix of this object, such as `items[2]`.
  final String path;
  final int? index;

  final List<ContractIssue> issues = [];

  /// The first required-field failure, as an issue of kind item-dropped.
  ContractIssue? fatal;

  String fieldPath(String key) => path.isEmpty ? key : '$path.$key';

  Object? raw(String key) => _map[key];

  void _optionalIssue(String key, ContractReason reason) => issues.add(
    ContractIssue(
      kind: ContractIssueKind.fieldDropped,
      path: fieldPath(key),
      reason: reason,
      index: index,
    ),
  );

  void _fail(String key, ContractReason reason) {
    fatal ??= ContractIssue(
      kind: ContractIssueKind.itemDropped,
      path: fieldPath(key),
      reason: reason,
      index: index,
    );
  }

  /// Records a field issue under [key] (for callers doing their own checks).
  void dropField(String key, ContractReason reason) =>
      _optionalIssue(key, reason);

  /// Marks the item unusable because of [key].
  void failField(String key, ContractReason reason) => _fail(key, reason);

  /// A required or optional display string.
  String? text(
    String key, {
    required int maxLength,
    bool required = false,
    TextShape shape = TextShape.singleLine,
    bool truncate = false,
  }) {
    final v = _map[key];
    if (v == null) {
      if (required) _fail(key, ContractReason.missingField);
      return null;
    }
    ContractReason? problem;
    if (v is! String) {
      problem = ContractReason.wrongType;
    } else {
      final out = readDisplayText(
        v,
        maxLength: maxLength,
        shape: shape,
        truncate: truncate,
      );
      if (out.text != null) {
        if (out.truncated) {
          issues.add(
            ContractIssue(
              kind: ContractIssueKind.truncated,
              path: fieldPath(key),
              reason: ContractReason.truncated,
              index: index,
            ),
          );
        }
        return out.text;
      }
      problem = out.tooLong ? ContractReason.tooLong : ContractReason.empty;
    }
    if (required) {
      _fail(key, problem);
    } else {
      _optionalIssue(key, problem);
    }
    return null;
  }

  /// An opaque id: unchanged by sanitising, bounded.
  String? id(String key, {bool required = true}) {
    final v = _map[key];
    if (v == null) {
      if (required) _fail(key, ContractReason.missingField);
      return null;
    }
    if (v is String && isValidOpaqueId(v)) return v;
    final reason = v is String
        ? ContractReason.invalidId
        : ContractReason.wrongType;
    if (required) {
      _fail(key, reason);
    } else {
      _optionalIssue(key, reason);
    }
    return null;
  }

  /// A JSON number as an exact integer in [min]..[max]. Integral doubles
  /// (`3600.0`) are accepted because JavaScript has one number type;
  /// NaN, infinities, fractions and anything beyond 2^53 - 1 are not.
  int? integer(
    String key, {
    int min = 0,
    int max = ContractLimits.maxSafeInteger,
    bool required = false,
  }) {
    final v = _map[key];
    if (v == null) {
      if (required) _fail(key, ContractReason.missingField);
      return null;
    }
    final n = asExactInteger(v);
    ContractReason? problem;
    if (v is! num) {
      problem = ContractReason.wrongType;
    } else if (n == null || n < min || n > max) {
      problem = ContractReason.outOfRange;
    }
    if (problem == null) return n;
    if (required) {
      _fail(key, problem);
    } else {
      _optionalIssue(key, problem);
    }
    return null;
  }

  /// A finite JSON number in [min]..[max].
  double? number(
    String key, {
    required double min,
    required double max,
    bool required = false,
  }) {
    final v = _map[key];
    if (v == null) {
      if (required) _fail(key, ContractReason.missingField);
      return null;
    }
    ContractReason? problem;
    if (v is! num) {
      problem = ContractReason.wrongType;
    } else if (!v.isFinite || v < min || v > max) {
      problem = ContractReason.outOfRange;
    }
    if (problem == null) return (v as num).toDouble();
    if (required) {
      _fail(key, problem);
    } else {
      _optionalIssue(key, problem);
    }
    return null;
  }

  bool? boolean(String key, {bool required = false}) {
    final v = _map[key];
    if (v is bool) return v;
    if (v == null) {
      if (required) _fail(key, ContractReason.missingField);
      return null;
    }
    if (required) {
      _fail(key, ContractReason.wrongType);
    } else {
      _optionalIssue(key, ContractReason.wrongType);
    }
    return null;
  }

  /// A URL per [checkContractUrl]; [allowlist] null means the cover rule.
  Uri? url(String key, {DomainAllowlist? allowlist, bool required = false}) {
    final v = _map[key];
    if (v == null) {
      if (required) _fail(key, ContractReason.missingField);
      return null;
    }
    ContractReason? problem;
    if (v is! String) {
      problem = ContractReason.wrongType;
    } else {
      final out = checkContractUrl(v, allowlist: allowlist);
      if (out.uri != null) return out.uri;
      problem = out.reason;
    }
    problem ??= ContractReason.invalidUrl;
    if (required) {
      _fail(key, problem);
    } else {
      _optionalIssue(key, problem);
    }
    return null;
  }

  /// A list value, or null when absent or not a list (a field issue is
  /// recorded for the latter, or [fatal] when [required]).
  List<Object?>? list(String key, {bool required = false}) {
    final v = _map[key];
    if (v is List) return v;
    if (v == null) {
      if (required) _fail(key, ContractReason.missingField);
      return null;
    }
    if (required) {
      _fail(key, ContractReason.notAList);
    } else {
      _optionalIssue(key, ContractReason.notAList);
    }
    return null;
  }
}

/// [value] as an integer when it is a finite number with no fraction within
/// +-(2^53 - 1), otherwise null.
int? asExactInteger(Object? value) {
  if (value is int) {
    return value.abs() <= ContractLimits.maxSafeInteger ? value : null;
  }
  if (value is double) {
    if (!value.isFinite || value != value.truncateToDouble()) return null;
    if (value.abs() > ContractLimits.maxSafeInteger) return null;
    return value.toInt();
  }
  return null;
}

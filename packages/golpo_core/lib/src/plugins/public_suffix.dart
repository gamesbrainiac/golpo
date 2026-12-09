/// Public suffix and registrable domain (eTLD+1) lookups against the pinned
/// Public Suffix List snapshot in `psl/public_suffix_list.g.dart`.
///
/// The snapshot is compiled into the app; nothing is fetched at run time. It
/// is refreshed by hand with `tools/psl/update-psl.sh`. Both the ICANN and the
/// PRIVATE sections apply, so `github.io` and `blogspot.com` count as public
/// suffixes. Lookups follow the list's algorithm
/// (https://github.com/publicsuffix/list/wiki/Format): exception rules
/// prevail, otherwise the matching rule with the most labels, otherwise the
/// default rule `*` (the last label).
library;

import 'host_name.dart';
import 'psl/public_suffix_list.g.dart';

/// The snapshot's provenance, for diagnostics and the licence screen.
abstract final class PublicSuffixSnapshot {
  static const source = pslSnapshotSource;
  static const date = pslSnapshotDate;
  static const sha256 = pslSnapshotSha256;
}

final class _Rules {
  _Rules() {
    _load(pslIcannRules);
    _load(pslPrivateRules);
  }

  /// Plain rules (`co.uk`).
  final exact = <String>{};

  /// Parents of wildcard rules: `ck` for `*.ck`.
  final wildcardParents = <String>{};

  /// Exception rules without the `!`: `www.ck` for `!www.ck`.
  final exceptions = <String>{};

  void _load(String data) {
    String? tld;
    for (final line in data.split('\n')) {
      if (line.isEmpty) continue;
      if (line.startsWith('.')) {
        tld = line.substring(1);
        continue;
      }
      if (tld == null) {
        throw StateError('Public Suffix List data has a rule before its group');
      }
      if (line == '@') {
        exact.add(tld);
      } else if (line == '*') {
        wildcardParents.add(tld);
      } else if (line.startsWith('*.')) {
        wildcardParents.add('${line.substring(2)}.$tld');
      } else if (line.startsWith('!')) {
        exceptions.add('${line.substring(1)}.$tld');
      } else {
        exact.add('$line.$tld');
      }
    }
  }
}

final _rules = _Rules();

/// The public suffix of the already normalised [labels].
String _suffixOf(List<String> labels) {
  final n = labels.length;
  for (var i = 0; i < n; i++) {
    if (_rules.exceptions.contains(labels.sublist(i).join('.'))) {
      return labels.sublist(i + 1).join('.');
    }
  }
  for (var i = 0; i < n; i++) {
    final candidate = labels.sublist(i).join('.');
    if (_rules.exact.contains(candidate)) return candidate;
    if (i + 1 < n &&
        _rules.wildcardParents.contains(labels.sublist(i + 1).join('.'))) {
      return candidate;
    }
  }
  return labels.last;
}

/// The public suffix of [host] in normalised form (lowercase, A-labels), or
/// null when [host] is not a host name [normalizeHostName] accepts.
String? publicSuffix(String host) {
  final normalized = normalizeHostName(host);
  if (normalized == null) return null;
  return _suffixOf(normalized.split('.'));
}

/// Whether [host] is itself a public suffix (`com`, `co.uk`, `github.io`, any
/// unlisted top-level label). False for names that cannot be normalised.
bool isPublicSuffix(String host) {
  final normalized = normalizeHostName(host);
  if (normalized == null) return false;
  return _suffixOf(normalized.split('.')) == normalized;
}

/// The registrable domain (public suffix plus one label, "eTLD+1") of [host]
/// in normalised form, or null when [host] is a public suffix or not a host
/// name [normalizeHostName] accepts.
///
/// The result uses A-labels (`xn--85x722f.xn--fiqs8s`, not `食狮.中国`):
/// screens that show it should not decode it without a homograph policy.
String? registrableDomain(String host) {
  final normalized = normalizeHostName(host);
  if (normalized == null) return null;
  final labels = normalized.split('.');
  final suffixLabels = _suffixOf(labels).split('.').length;
  if (labels.length <= suffixLabels) return null;
  return labels.sublist(labels.length - suffixLabels - 1).join('.');
}

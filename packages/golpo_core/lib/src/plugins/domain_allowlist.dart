/// The plugin network allowlist (task 1.4): the single gate for plugin
/// fetches, redirect hops, sign-in domains and download descriptor URLs
/// (design D5).
///
/// ## Pattern grammar
///
/// A pattern is a bare host name, or the single character `*`:
/// - an exact host, `librivox.org` or `api.example.co.uk`, which matches only
///   that host;
/// - a single-level wildcard, `*.archive.org`, which matches exactly one
///   further label (`ia800.archive.org`) but neither the apex
///   (`archive.org`, declare it separately) nor deeper names
///   (`a.b.archive.org`);
/// - any website, `*` alone, which matches every host name that looks public
///   (below). Only a plugin manifest with `apiVersion` 1.3 or later may use
///   it: every other caller of [DomainAllowlist.parse] gets it refused.
///
/// Patterns are normalised with [normalizeHostName] (lowercase, one trailing
/// dot removed, Unicode labels to A-labels), and so is every host checked
/// against them, so `bücher.example` and `xn--bcher-kva.example` are the same
/// pattern. Rejected: schemes, ports, paths, queries, fragments, userinfo,
/// escapes and whitespace; IP literals in every form a URL parser accepts;
/// `localhost` and special-use or local-only names (see [specialUseNames]);
/// single-label names; public suffixes themselves (`com`, `co.uk`,
/// `github.io`); wildcards directly on a public suffix (`*.com`,
/// `*.co.uk`, `*.github.io`); `*` in any other place (`**`, `*.*`, `*x`);
/// duplicates; and more than [DomainAllowlist.maxPatterns] entries. An empty list is valid and
/// allows nothing (spec: "An empty list means no network access").
///
/// ## Matching
///
/// [DomainAllowlist.allowsUri] accepts only `https` URIs with an authority,
/// no userinfo and the default port (443), whose host is allowed by
/// [DomainAllowlist.allowsHost]. Everything that cannot be parsed or
/// normalised is refused. Callers that go on to connect must use the host
/// from [DomainAllowlist.checkedUri], the exact name that was checked, so no
/// second parser can read the URL differently.
///
/// A named entry can never be a local name, because the entry itself is
/// refused, so a list of names keeps such hosts out by itself. `*` does not,
/// so it checks the host: at least two labels ([isPublicLookingHost]), and
/// not under `test`, which only a plugin that names the host may reach. IP
/// literals never get this far ([normalizeHostName] refuses them). What the
/// name resolves to is checked by whoever connects, as for every entry.
library;

import 'host_name.dart';
import 'manifest_parser.dart';
import 'package_error.dart';
import 'plugin_manifest.dart';
import 'public_suffix.dart';
import 'versions.dart';

/// Top-level labels that never name a public Internet host: the special-use
/// names of RFC 6761 and RFC 6762 (`localhost`, `invalid`, `local`), RFC 7686
/// (`onion`), RFC 9476 (`alt`), the infrastructure domain `arpa`
/// (`home.arpa`, reverse DNS), the private-use `internal` (ICANN 2024), and
/// names in common use on private networks (`localdomain`, `lan`, `home`,
/// `corp`, `intranet`). `test` (RFC 6761) is deliberately allowed: the mock
/// store used by the reference plugins lives under it, and it resolves
/// nowhere publicly (a private address it might resolve to is refused by the
/// fetch layer after DNS resolution).
const specialUseNames = <String>{
  'alt',
  'arpa',
  'corp',
  'home',
  'internal',
  'intranet',
  'invalid',
  'lan',
  'local',
  'localdomain',
  'localhost',
  'onion',
};

/// The network permission that means any public website.
const anyHostPermission = '*';

/// Whether a manifest that declares [version] may use [anyHostPermission]:
/// it arrived with plugin API 1.3.
bool anyHostSupported(ApiVersion version) =>
    version.major > 1 || (version.major == 1 && version.minor >= 3);

/// Whether [normalizedHost] (from [normalizeHostName]) has the shape of a
/// public host name: at least two labels, the last one not a special-use or
/// local-only name.
bool isPublicLookingHost(String normalizedHost) {
  final labels = normalizedHost.split('.');
  return labels.length >= 2 && !specialUseNames.contains(labels.last);
}

/// Why a network permission entry was rejected.
enum DomainPatternProblem {
  empty('is empty'),
  notHostName(
    'must be a host name only, without scheme, port, path, query, '
    'userinfo, escapes or spaces',
  ),
  ipLiteral('is an IP address; declare a host name'),
  localName('is a local or special-use name, not a public host'),
  singleLabel('is a single-label name, not a public host'),
  publicSuffix(
    'is a public suffix shared by many owners; declare a host under it',
  ),
  wildcardOnPublicSuffix(
    'is a wildcard on a public suffix, which would cover hosts of many '
    'owners',
  ),
  badWildcard(
    'may use * only as a whole leading label, as in *.example.org, or alone '
    'for any public website',
  ),
  anyHostNeedsNewerApi('(any public website) needs apiVersion 1.3 or later'),
  invalidHostName('is not a valid host name'),
  duplicate('is declared more than once');

  const DomainPatternProblem(this.description);

  /// Technical explanation for authors and logs.
  final String description;
}

/// A rejected network permission entry.
class DomainPatternException implements Exception {
  const DomainPatternException(this.pattern, this.problem);

  final String pattern;
  final DomainPatternProblem problem;

  @override
  String toString() =>
      'DomainPatternException: "$pattern" ${problem.description}';
}

/// One validated allowlist entry.
final class DomainPattern {
  const DomainPattern._(this.host, {required this.isWildcard});

  /// Parses [text], throwing [DomainPatternException] when it is not
  /// acceptable. [anyHostPermission] is acceptable only with [allowAnyHost],
  /// which is for the network permissions of a plugin manifest.
  factory DomainPattern.parse(String text, {bool allowAnyHost = false}) {
    DomainPatternException fail(DomainPatternProblem p) =>
        DomainPatternException(text, p);

    if (text.isEmpty) throw fail(DomainPatternProblem.empty);
    if (text == anyHostPermission) {
      if (allowAnyHost) return anyHost;
      throw fail(DomainPatternProblem.badWildcard);
    }
    final isWildcard = text.startsWith('*.');
    final rest = isWildcard ? text.substring(2) : text;
    if (looksLikeIpLiteral(rest)) throw fail(DomainPatternProblem.ipLiteral);
    if (_notHostName.hasMatch(rest)) {
      throw fail(DomainPatternProblem.notHostName);
    }
    if (rest.contains('*')) throw fail(DomainPatternProblem.badWildcard);
    final host = normalizeHostName(rest);
    if (host == null) throw fail(DomainPatternProblem.invalidHostName);
    final labels = host.split('.');
    if (specialUseNames.contains(labels.last)) {
      throw fail(DomainPatternProblem.localName);
    }
    if (isPublicSuffix(host)) {
      throw fail(
        isWildcard
            ? DomainPatternProblem.wildcardOnPublicSuffix
            : labels.length == 1
            ? DomainPatternProblem.singleLabel
            : DomainPatternProblem.publicSuffix,
      );
    }
    return DomainPattern._(host, isWildcard: isWildcard);
  }

  /// The entry [anyHostPermission].
  static const anyHost = DomainPattern._(anyHostPermission, isWildcard: false);

  /// The normalised host: the whole pattern for an exact entry, the part
  /// after `*.` for a wildcard, [anyHostPermission] for [anyHost].
  final String host;

  /// Whether this is [anyHost], which names no host.
  bool get isAnyHost => host == anyHostPermission;

  /// Whether this is a single-level wildcard (`*.host`).
  final bool isWildcard;

  /// Whether the already normalised [normalizedHost] is covered.
  bool matches(String normalizedHost) {
    if (isAnyHost) {
      return isPublicLookingHost(normalizedHost) &&
          !normalizedHost.endsWith('.test');
    }
    if (!isWildcard) return normalizedHost == host;
    final suffix = '.$host';
    if (!normalizedHost.endsWith(suffix)) return false;
    final label = normalizedHost.substring(
      0,
      normalizedHost.length - suffix.length,
    );
    return label.isNotEmpty && !label.contains('.');
  }

  @override
  bool operator ==(Object other) =>
      other is DomainPattern &&
      other.host == host &&
      other.isWildcard == isWildcard;

  @override
  int get hashCode => Object.hash(host, isWildcard);

  /// The normalised pattern as it is recorded and shown.
  @override
  String toString() => isWildcard ? '*.$host' : host;
}

/// Anything that belongs to another URL part, or escapes and whitespace.
final _notHostName = RegExp(r'[\s/\\:@?#%\[\]]');

String _clip(String s) {
  final runes = s.runes.toList();
  return runes.length <= 60 ? s : '${String.fromCharCodes(runes.take(60))}...';
}

/// The hosts a plugin may reach.
final class DomainAllowlist {
  DomainAllowlist._(List<DomainPattern> patterns)
    : _patterns = List.unmodifiable(patterns);

  /// Builds the allowlist from manifest entries, throwing
  /// [DomainPatternException] for the first bad entry and [ArgumentError]
  /// for too many. Use [validate] to collect every problem.
  ///
  /// [anyHostPermission] is refused unless [allowAnyHost] is set. The app's
  /// own requests (updates, packages, repositories) never set it; a plugin's
  /// list comes from [DomainAllowlist.fromManifest].
  factory DomainAllowlist.parse(
    List<String> patterns, {
    bool allowAnyHost = false,
  }) {
    if (patterns.length > maxPatterns) {
      throw ArgumentError.value(
        patterns.length,
        'patterns',
        'at most $maxPatterns network permissions are allowed',
      );
    }
    final parsed = <DomainPattern>[];
    for (final text in patterns) {
      final p = DomainPattern.parse(text, allowAnyHost: allowAnyHost);
      if (parsed.contains(p)) {
        throw DomainPatternException(text, DomainPatternProblem.duplicate);
      }
      parsed.add(p);
    }
    return DomainAllowlist._(parsed);
  }

  /// The list a validated [manifest] declares (see [DomainAllowlist.parse]).
  ///
  /// It does not know the user's choice (allow-any-host design D12). Whatever
  /// checks an installed plugin's address takes `InstalledPlugin.allowlist` of
  /// the plugin host instead, the one place that applies the choice.
  factory DomainAllowlist.fromManifest(PluginManifest manifest) =>
      DomainAllowlist.parse(
        manifest.permissions.network,
        allowAnyHost: anyHostSupported(manifest.apiVersion),
      );

  /// An allowlist that allows nothing.
  static final none = DomainAllowlist._(const []);

  /// Most entries a manifest may declare. The spec sets no number; this
  /// bound keeps consent screens readable and matching cheap, and is far
  /// above what a catalogue plugin needs.
  static const maxPatterns = 64;

  final List<DomainPattern> _patterns;

  /// The normalised entries, in declaration order.
  List<String> get patterns => [for (final p in _patterns) '$p'];

  /// Whether no host is allowed.
  bool get isEmpty => _patterns.isEmpty;

  /// Whether the list holds [anyHostPermission].
  bool get allowsAnyHost => _patterns.any((p) => p.isAnyHost);

  /// This list with [anyHostPermission] added, for a plugin that the user
  /// allowed any website (allow-any-host design D12). A list that has it
  /// already, or that allows no host at all, stays as it is.
  ///
  /// The result never holds more than [maxPatterns] entries, because every
  /// engine refuses a longer list as a whole. A full list gives up its last
  /// entry that [anyHostPermission] covers anyway.
  DomainAllowlist withAnyHost() {
    if (isEmpty || allowsAnyHost) return this;
    final kept = [..._patterns];
    if (kept.length >= maxPatterns) {
      final spare = kept.lastIndexWhere(
        (p) => DomainPattern.anyHost.matches(p.host),
      );
      if (spare < 0) return this;
      kept.removeAt(spare);
    }
    return DomainAllowlist._([...kept, DomainPattern.anyHost]);
  }

  /// Whether an entry that names a host (exact or wildcard) covers [host].
  /// False for a host that only [anyHostPermission] lets through. The
  /// development-host exemption applies only to named hosts.
  bool namesHost(String host) {
    final normalized = normalizeHostName(host);
    return normalized != null &&
        _patterns.any((p) => !p.isAnyHost && p.matches(normalized));
  }

  /// The allowlist of a file whose URL carries a plugin secret
  /// (add-librivox-debrid design D11): only those of these patterns that
  /// lie under [url]'s own registrable domain (eTLD+1, pinned Public Suffix
  /// List snapshot), in their order. A kept entry is the same object (an exact
  /// entry stays exact, a wildcard keeps its one-label rule).
  ///
  /// [anyHostPermission] is never kept: the address itself is the key, so it
  /// must not follow a redirect to just any host. When that entry covers
  /// [url]'s host, it is replaced by names inside the same domain: the
  /// domain, and a one-label wildcard for each level between it and the host
  /// (allow-any-host design D6). So nothing the plugin could not reach
  /// before is ever added.
  ///
  /// An entry lies under the domain when the registrable domain of its host
  /// (the part after `*.` for a wildcard) equals [url]'s. Every host such an
  /// entry matches is then inside that domain, because a wildcard on a
  /// public suffix is refused by [DomainPattern.parse].
  ///
  /// A URL host with no registrable domain (an IP literal, `localhost`, a
  /// public suffix itself, a name that does not normalise) keeps only an
  /// exact entry equal to that host, never a wildcard. The result may be
  /// empty ([isEmpty]): the caller then refuses the transfer before any
  /// request.
  DomainAllowlist narrowedToDomainOf(Uri url) {
    final String host;
    try {
      host = Uri.decodeComponent(url.host);
    } on FormatException {
      return none;
    }
    final normalized = normalizeHostName(host);
    if (normalized == null) return none;
    final domain = registrableDomain(normalized);
    final kept = [
      for (final p in _patterns)
        if (domain == null
            ? !p.isWildcard && p.host == normalized
            : !p.isAnyHost && registrableDomain(p.host) == domain)
          p,
    ];
    if (allowsAnyHost) {
      if (DomainPattern.anyHost.matches(normalized)) {
        for (final p in _domainPatterns(normalized, domain)) {
          if (kept.length == maxPatterns) break;
          if (!kept.contains(p)) kept.add(p);
        }
      }
      return DomainAllowlist._(kept);
    }
    return kept.length == _patterns.length ? this : DomainAllowlist._(kept);
  }

  /// The entries that stand in for [anyHostPermission] in
  /// [narrowedToDomainOf], the one that covers [host] first.
  static List<DomainPattern> _domainPatterns(String host, String? domain) {
    if (domain == null) return [DomainPattern._(host, isWildcard: false)];
    final levels = <String>[];
    for (var h = host; h != domain;) {
      h = h.substring(h.indexOf('.') + 1);
      levels.add(h);
    }
    return [
      for (final level in levels) DomainPattern._(level, isWildcard: true),
      DomainPattern._(domain, isWildcard: false),
      DomainPattern._(domain, isWildcard: true),
    ];
  }

  /// Every problem with [patterns] as `manifest.invalid-permission` errors,
  /// named by field path `[field][i]` and the entry as written.
  ///
  /// [apiVersion] is the manifest's: from 1.3 on [anyHostPermission] is an
  /// acceptable entry. Without it that entry is a bad wildcard.
  static List<PackageError> validate(
    List<String> patterns, {
    String field = 'permissions.network',
    ApiVersion? apiVersion,
  }) {
    final allowAnyHost = apiVersion != null && anyHostSupported(apiVersion);
    final errors = <PackageError>[];
    if (patterns.length > maxPatterns) {
      errors.add(
        PackageError(
          PackageErrorCode.manifestInvalidPermission,
          field: field,
          detail: 'at most $maxPatterns network permissions are allowed',
        ),
      );
    }
    final seen = <DomainPattern>{};
    for (var i = 0; i < patterns.length; i++) {
      final text = patterns[i];
      DomainPatternProblem? problem;
      try {
        final pattern = DomainPattern.parse(text, allowAnyHost: allowAnyHost);
        if (!seen.add(pattern)) {
          problem = DomainPatternProblem.duplicate;
        }
      } on DomainPatternException catch (e) {
        problem = apiVersion != null && text == anyHostPermission
            ? DomainPatternProblem.anyHostNeedsNewerApi
            : e.problem;
      }
      if (problem != null) {
        errors.add(
          PackageError(
            PackageErrorCode.manifestInvalidPermission,
            field: '$field[$i]',
            value: _clip(text),
            detail: '"${_clip(text)}" ${problem.description}',
          ),
        );
      }
    }
    return errors;
  }

  /// Whether [host] (any case, Unicode or A-labels, one optional trailing
  /// dot) is allowed. False for anything [normalizeHostName] rejects.
  bool allowsHost(String host) {
    final normalized = normalizeHostName(host);
    return normalized != null && _patterns.any((p) => p.matches(normalized));
  }

  /// Whether [uri] may be fetched: `https`, an authority without userinfo,
  /// the default port and an allowed host.
  bool allowsUri(Uri uri) => checkedUri(uri) != null;

  /// [allowsUri] for URL text. Unparseable text is refused, and so is text
  /// containing a backslash, whitespace or a control character, which URL
  /// parsers disagree about.
  bool allowsUrl(String url) {
    if (_ambiguousUrlText.hasMatch(url)) return false;
    final uri = Uri.tryParse(url);
    return uri != null && allowsUri(uri);
  }

  /// [uri] with its host replaced by the normalised name that was checked,
  /// or null when [uri] is not allowed. Connect to this, not to [uri].
  ///
  /// The host is percent-decoded once first (Dart keeps a non-ASCII host
  /// percent-encoded); a decoded host containing `%` or any delimiter is then
  /// refused by [normalizeHostName].
  Uri? checkedUri(Uri uri) {
    if (uri.scheme != 'https' || !uri.hasAuthority) return null;
    if (uri.userInfo.isNotEmpty) return null;
    if (uri.hasPort && uri.port != 443) return null;
    final String host;
    try {
      host = Uri.decodeComponent(uri.host);
    } on FormatException {
      return null;
    }
    final normalized = normalizeHostName(host);
    if (normalized == null) return null;
    if (!_patterns.any((p) => p.matches(normalized))) return null;
    return uri.replace(host: normalized);
  }
}

final _ambiguousUrlText = RegExp(r'[\\\s\x00-\x1F\x7F]');

/// `permissions.network` entries follow the [DomainAllowlist] grammar; every
/// bad entry is reported in one pass.
class NetworkPermissionValidator implements ManifestValidator {
  const NetworkPermissionValidator();

  @override
  List<PackageError> validate(PluginManifest manifest) =>
      DomainAllowlist.validate(
        manifest.permissions.network,
        apiVersion: manifest.apiVersion,
      );
}

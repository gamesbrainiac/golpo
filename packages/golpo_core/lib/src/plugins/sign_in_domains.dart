/// Declared sign-in domains (task 1.18 of add-plugin-runtime): where a user's
/// store password may be typed.
///
/// ## Manifest rules ([SignInPermissionValidator])
///
/// - A manifest declaring the `account` capability must declare
///   `permissions.signIn` as a non-empty list; absent (or JSON `null`, which
///   the parser treats as absent) or empty yields
///   `manifest.inconsistent-permissions` for field `permissions.signIn`.
/// - A manifest without `account` must not declare the key at all; any
///   declaration, an empty list included, yields
///   `manifest.inconsistent-permissions` for field `permissions.signIn`.
/// - Every entry must be an exact host name under the network permission
///   grammar of [DomainPattern] without its wildcard form: no `*` anywhere,
///   no scheme, port, path, query, fragment, userinfo, escapes or
///   whitespace, no IP literal in any spelling, no special-use or local name,
///   no single label and no public suffix. Like network entries, an entry is
///   accepted and normalised by [normalizeHostName] (ASCII lowercased, one
///   trailing dot removed, Unicode labels to A-labels), and the canonical
///   form is what is recorded and enforced.
/// - Every entry must be matched by a valid `permissions.network` entry, with
///   the allowlist's own semantics: an exact entry, or a single-level
///   wildcard covering exactly one more label. `*.example.com` covers
///   `login.example.com` but neither the apex `example.com` nor
///   `a.login.example.com`. The network entry `*` (any public website)
///   covers every public host name; as a sign-in entry it is refused like
///   every `*`. Invalid network entries match nothing.
/// - Entries that are equal after normalisation are refused as duplicates,
///   and at most [DomainAllowlist.maxPatterns] entries are allowed (the
///   network limit, reused: every sign-in host is also a network host).
///
/// Entry errors are `manifest.invalid-permission` for field
/// `permissions.signIn[i]`, with the entry as written (clipped to 60
/// characters) as the value, exactly like network entry errors.
///
/// ## Enforcement ([SignInDomains])
///
/// The sign-in service (tasks 4.8 and 4.21, PLG-408 and PLG-421) builds
/// [SignInDomains.fromManifest] and asks [SignInDomains.allowsUrl] (or
/// [SignInDomains.checkedUri]) for the sign-in URL and every navigation the
/// sheet makes; cookie capture uses [SignInDomains.allowsHost]. These reuse
/// the network allowlist's URL checks: `https` only, an authority without
/// userinfo, the default port 443, the host percent-decoded once and
/// normalised, then compared exactly.
library;

import 'domain_allowlist.dart';
import 'manifest_parser.dart';
import 'package_error.dart';
import 'plugin_manifest.dart';

const _field = 'permissions.signIn';

String _clip(String s) {
  final runes = s.runes.toList();
  return runes.length <= 60 ? s : '${String.fromCharCodes(runes.take(60))}...';
}

/// `permissions.signIn` is required and non-empty with `account`, forbidden
/// without it, and lists distinct exact hosts the network permissions allow.
class SignInPermissionValidator implements ManifestValidator {
  const SignInPermissionValidator();

  @override
  List<PackageError> validate(PluginManifest manifest) {
    final signIn = manifest.permissions.signIn;
    if (!manifest.capabilities.contains(PluginCapability.account)) {
      if (signIn == null) return const [];
      return const [
        PackageError(
          PackageErrorCode.manifestInconsistentPermissions,
          field: _field,
          detail:
              'only a plugin with the account capability may declare '
              'sign-in domains',
        ),
      ];
    }
    if (signIn == null || signIn.isEmpty) {
      return const [
        PackageError(
          PackageErrorCode.manifestInconsistentPermissions,
          field: _field,
          detail:
              'the account capability requires a non-empty list of sign-in '
              'domains',
        ),
      ];
    }

    final errors = <PackageError>[];
    if (signIn.length > DomainAllowlist.maxPatterns) {
      errors.add(
        const PackageError(
          PackageErrorCode.manifestInvalidPermission,
          field: _field,
          detail:
              'at most ${DomainAllowlist.maxPatterns} sign-in domains are '
              'allowed',
        ),
      );
    }
    final network = _validNetworkPatterns(manifest.permissions.network);
    final seen = <String>{};
    for (var i = 0; i < signIn.length; i++) {
      final text = signIn[i];
      final problem = _problem(text, network, seen);
      if (problem != null) {
        errors.add(
          PackageError(
            PackageErrorCode.manifestInvalidPermission,
            field: '$_field[$i]',
            value: _clip(text),
            detail: '"${_clip(text)}" $problem',
          ),
        );
      }
    }
    return errors;
  }

  /// Why [text] is not acceptable, or null when it is (then its canonical
  /// host is added to [seen]).
  static String? _problem(
    String text,
    List<DomainPattern> network,
    Set<String> seen,
  ) {
    if (text.contains('*')) {
      return 'is a wildcard; a sign-in domain must be one exact host name';
    }
    final DomainPattern pattern;
    try {
      pattern = DomainPattern.parse(text);
    } on DomainPatternException catch (e) {
      return e.problem.description;
    }
    // A pattern without `*` is exact; checked again so a future grammar
    // change cannot turn a sign-in entry into a wildcard silently.
    if (pattern.isWildcard) {
      return 'is a wildcard; a sign-in domain must be one exact host name';
    }
    final host = pattern.host;
    if (!network.any((p) => p.matches(host))) {
      return 'is not matched by any network permission';
    }
    if (!seen.add(host)) return DomainPatternProblem.duplicate.description;
    return null;
  }

  /// The acceptable network entries; bad ones are reported by
  /// [NetworkPermissionValidator] and match nothing here.
  static List<DomainPattern> _validNetworkPatterns(List<String> network) => [
    for (final text in network) ?_tryParse(text),
  ];

  static DomainPattern? _tryParse(String text) {
    try {
      // Whether the manifest's API version permits `*` is the network
      // rule's to report.
      return DomainPattern.parse(text, allowAnyHost: true);
    } on DomainPatternException {
      return null;
    }
  }
}

/// The hosts a plugin's sign-in sheet may open and capture cookies from.
///
/// Built only from a manifest that passes [SignInPermissionValidator] and
/// the network rules, so every host is exact, canonical and network-allowed.
final class SignInDomains {
  SignInDomains._(List<String> hosts)
    : hosts = List.unmodifiable(hosts),
      _exact = DomainAllowlist.parse(hosts);

  /// The sign-in domains of [manifest]. Throws [ArgumentError] when its
  /// sign-in or network permissions do not validate, so an unvalidated
  /// manifest can never open a sheet. A manifest without `account` (and so
  /// without sign-in domains) yields [none].
  factory SignInDomains.fromManifest(PluginManifest manifest) {
    final errors = [
      ...const NetworkPermissionValidator().validate(manifest),
      ...const SignInPermissionValidator().validate(manifest),
    ];
    if (errors.isNotEmpty) {
      throw ArgumentError.value(
        manifest.id,
        'manifest',
        'sign-in permissions do not validate: ${errors.join('; ')}',
      );
    }
    final hosts = manifest.permissions.signInDomains;
    return hosts.isEmpty ? none : SignInDomains._(hosts);
  }

  /// Sign-in domains that allow nothing.
  static final none = SignInDomains._(const []);

  /// The canonical hosts in declared order, as the consent screen lists
  /// them.
  final List<String> hosts;

  /// Exact-host patterns only: the allowlist's URL checks with no wildcard.
  final DomainAllowlist _exact;

  /// Whether [host] (any ASCII case, Unicode or A-labels, one optional
  /// trailing dot) is exactly one of [hosts].
  bool allowsHost(String host) => _exact.allowsHost(host);

  /// Whether the sheet may load [uri]: `https`, an authority without
  /// userinfo, port 443 and a host exactly equal to one of [hosts] after
  /// normalisation.
  bool allowsUri(Uri uri) => _exact.allowsUri(uri);

  /// [allowsUri] for URL text, refusing unparseable text and text with a
  /// backslash, whitespace or control character (which URL parsers read
  /// differently). Use this for navigation requests the web view reports.
  bool allowsUrl(String url) => _exact.allowsUrl(url);

  /// [uri] with its host replaced by the canonical host that was checked,
  /// or null when not allowed. Load this, not [uri].
  Uri? checkedUri(Uri uri) => _exact.checkedUri(uri);
}

/// Development hosts for the secure HTTP clients under `host.fetch` and
/// the package fetcher (add-reference-plugins design D9, points 1 "Trust"
/// and 2 "Address class"; tasks 4.14 and 4.18). DEVELOPMENT ONLY.
///
/// Everything here is reached only through [DevHostPolicy.forBuild], which
/// returns null at once unless the compile-time constant [golpoDevHosts] is
/// true. In every build without `--dart-define=GOLPO_DEV_HOSTS=true` (all
/// store, release and open release targets) that branch is dead code, so the
/// name list, the development CA, the address exemption and
/// [devHostsMarker] are tree-shaken out. The release guardrail (task 4.15)
/// checks a release artefact for the absence of [devHostsMarker].
///
/// With the define on, these things hold, each only for a name on the fixed
/// list ([devHostNames]):
///
/// - **Trust**: the connection is verified against the development CA only
///   ([golpoDevCaPem]), never the platform roots; no other host ever trusts
///   that CA. A missing or unreadable CA means a context that trusts
///   nothing, so the handshake fails (fail closed).
/// - **Address class**: a resolved address that is not public passes only
///   if it is exactly the address configured at build time
///   ([golpoDevHostAddress]; loopback or private literals only). Any other
///   non-public address of a listed name is refused as before.
/// - Both hold only for a host the plugin's allowlist names. The entry `*`
///   (any public website) does not name one, so it never reaches the
///   development server.
/// - Nothing else changes: HTTPS only, port 443 only, the plugin's
///   allowlist, header rules, limits and per-hop redirect checks all apply.
///
/// The list is fixed in code: no plugin, manifest, setting or server
/// response can add a name.
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/net_io.dart';

import '../policy.dart';

/// A string present only in builds with [golpoDevHosts]; the release
/// guardrail (task 4.15) fails a release artefact that contains it. It is
/// used in the development code's diagnostics so that it is kept wherever
/// that code is.
const String devHostsMarker = 'golpo-dev-hosts-enabled-d9-4f2c81';

/// The mock store's name (add-reference-plugins D9, mock-store spec).
const String devMockStoreHost = 'mock-store.golpo.test';

/// The names added in fixtures mode ([golpoDevFixtures]): the hosts the
/// recorded LibriVox fixtures (`plugins/org.golpo.librivox/fixtures/`) use
/// that D9 names. Exact names only, no wildcard: `*.us.archive.org` has no
/// recorded host yet and `*.ca.archive.org` has one
/// (`dn720001.ca.archive.org`).
const List<String> devFixtureHosts = [
  'librivox.org',
  'archive.org',
  'dn720001.ca.archive.org',
];

/// The development names for the build's (or a test's) fixtures setting.
Set<String> devHostNames({required bool fixtures}) => {
  devMockStoreHost,
  if (fixtures) ...devFixtureHosts,
};

/// Settings a test puts in place of the build defines (the build defines
/// are fixed per compilation). Ignored, like the whole development path,
/// when [golpoDevHosts] is false. Production code never passes one.
final class DevHostOverrides {
  const DevHostOverrides({
    this.address = '',
    this.caPem = '',
    this.fixtures = false,
  });

  /// In place of [golpoDevHostAddress].
  final String address;

  /// In place of [golpoDevCaPem].
  final String caPem;

  /// In place of [golpoDevFixtures].
  final bool fixtures;
}

/// The development rules one client applies (see the library comment).
final class DevHostPolicy {
  DevHostPolicy._(this.names, this.address, this.context);

  /// The policy of this build, or null when [golpoDevHosts] is false (then
  /// nothing below is reachable). [overrides] replaces the build defines
  /// for tests.
  static DevHostPolicy? forBuild([DevHostOverrides? overrides]) {
    if (!golpoDevHosts) return null;
    final o =
        overrides ??
        const DevHostOverrides(
          address: golpoDevHostAddress,
          caPem: golpoDevCaPem,
          fixtures: golpoDevFixtures,
        );
    return DevHostPolicy._(
      Set.unmodifiable(devHostNames(fixtures: o.fixtures)),
      parseDevHostAddress(o.address),
      devCaContext(o.caPem),
    );
  }

  /// The listed names.
  final Set<String> names;

  /// The configured address, or null when none (valid) was configured.
  final InternetAddress? address;

  /// Trusts the development CA and nothing else.
  final SecurityContext context;

  /// Whether [host] (already checked and normalised) is a listed name.
  bool lists(String host) => names.contains(host);

  /// Whether [resolved], an address of [host] that is not public, may be
  /// used: only for a listed name and only if it is exactly the configured
  /// address (same family, same bytes).
  bool exempts(String host, InternetAddress resolved) {
    final configured = address;
    if (configured == null || !lists(host)) return false;
    return configured.type == resolved.type &&
        _sameBytes(configured.rawAddress, resolved.rawAddress);
  }

  /// Host-side diagnostic for a refused address of a listed name.
  String refusal(String host, AddressCategory category) =>
      '$devHostsMarker: $host resolved to a ${category.name} address that '
      'is not the configured development address';
}

/// What the app's native download engines receive in a development build
/// (design D9 point 2; task 4.19): the listed names, sorted, and the
/// configured address in its plain textual form.
typedef DevHostsForPlatform = ({List<String> names, String address});

/// The development names and address for a native engine's platform
/// channel, or null: always null when [golpoDevHosts] is false (the branch
/// is then dead code and tree-shaken), and null when no valid address was
/// configured (no exemption at all, so nothing is worth sending). The
/// address is the one [parseDevHostAddress] accepts. [overrides] replaces
/// the build defines for tests, as in [DevHostPolicy.forBuild].
DevHostsForPlatform? devHostsForPlatform([DevHostOverrides? overrides]) {
  if (!golpoDevHosts) return null;
  final o =
      overrides ??
      const DevHostOverrides(
        address: golpoDevHostAddress,
        fixtures: golpoDevFixtures,
      );
  final address = parseDevHostAddress(o.address);
  if (address == null) return null;
  return (
    names: devHostNames(fixtures: o.fixtures).toList()..sort(),
    address: address.address,
  );
}

/// [text] as the configured development address: an IPv4 or IPv6 literal
/// whose category is loopback or private; otherwise null (no exemption).
InternetAddress? parseDevHostAddress(String text) {
  final address = InternetAddress.tryParse(text.trim());
  if (address == null) return null;
  final category = classifyAddress(address);
  if (category != AddressCategory.loopback &&
      category != AddressCategory.private) {
    return null;
  }
  // An IPv4 address written in an IPv6 form would compare unequal to the
  // plain IPv4 answer of a resolver; refuse it rather than guess.
  if (address.type == InternetAddressType.IPv6) {
    final raw = address.rawAddress;
    final zeros = raw.take(10).every((b) => b == 0);
    final mapped = zeros && raw[10] == 0xFF && raw[11] == 0xFF;
    final compatible =
        zeros &&
        raw[10] == 0 &&
        raw[11] == 0 &&
        address != InternetAddress.loopbackIPv6;
    if (mapped || compatible) return null;
  }
  return address;
}

/// The certificates of [pem] in standard PEM form (each base64 body
/// re-wrapped at 64 columns), or '' when it holds none. A build define
/// cannot carry line breaks (the flutter tool and the Dart compiler then
/// read the argument as a file), so `make build-android-dev` passes the CA
/// on ONE line, its line breaks turned into spaces; the Android build's
/// Gradle step re-wraps it the same way. Anything but certificate blocks
/// (a private key above all) is dropped.
String normalizeDevCaPem(String pem) {
  final block = RegExp(
    r'-----BEGIN CERTIFICATE-----([A-Za-z0-9+/=\s]+?)-----END CERTIFICATE-----',
  );
  final out = StringBuffer();
  for (final m in block.allMatches(pem)) {
    final body = m.group(1)!.replaceAll(RegExp(r'\s'), '');
    if (body.isEmpty) continue;
    out.writeln('-----BEGIN CERTIFICATE-----');
    for (var i = 0; i < body.length; i += 64) {
      out.writeln(
        body.substring(i, i + 64 > body.length ? body.length : i + 64),
      );
    }
    out.writeln('-----END CERTIFICATE-----');
  }
  return out.toString();
}

/// A context trusting only the certificate(s) in [pem]; one that trusts
/// nothing when [pem] is empty or unreadable. Never the platform roots.
SecurityContext devCaContext(String pem) {
  final context = SecurityContext(withTrustedRoots: false)
    ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2;
  final certificates = normalizeDevCaPem(pem);
  if (certificates.isEmpty) return context;
  try {
    context.setTrustedCertificatesBytes(utf8.encode(certificates));
  } on Object {
    return SecurityContext(withTrustedRoots: false)
      ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2;
  }
  return context;
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

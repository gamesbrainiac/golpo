/// The host API surface (task 3.2 of add-plugin-runtime; plugin-host-api
/// spec, "Host API surface and versioning"): the single source of truth for
/// which members the frozen `host` object has, in which API version each
/// appeared, and which manifest capability or permission grants it.
///
/// A plugin sees a member only when the member exists in the API minor the
/// plugin declared (its negotiated version: the host never shows a plugin a
/// member of a newer minor than it declared) and the plugin's manifest
/// grants it. A member that is not granted does not exist on `host` at all
/// (reading it gives `undefined`); it is never a function that throws.
///
/// [HostApiSurface.grant] computes the granted members from an installed
/// plugin's verified facts; `PluginRuntime` calls it for its bundle, so no
/// caller hands the runtime a member list of its own.
library;

import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';

/// How a member exists in the sandbox.
enum HostMemberKind {
  /// A read-only string: `host.apiVersion` (installed by the shim itself)
  /// or a namespaced value the runtime computes per plugin ([HostValue],
  /// `host.auth.callbackUrl`).
  value,

  /// The `host.PluginError` constructor, installed by the shim.
  constructor,

  /// A function returning a promise the host settles (`host.fetch`).
  async,

  /// A fire-and-forget function (`host.log.*`), always the four log levels
  /// at fixed indices in the worker.
  notify,
}

/// What a plugin's manifest must declare for a member to be granted.
enum HostGrant {
  /// Every plugin.
  always,

  /// At least one network domain (`permissions.network`): without one no
  /// URL could ever be allowed, so `host.fetch` does not exist.
  networkPermission,

  /// `permissions.secureStorage: true` (spec: `secureStorage` "only with
  /// that permission").
  secureStoragePermission,

  /// The `account` capability (spec: `auth` "only with the account
  /// capability").
  accountCapability;

  /// Whether a plugin with these facts is granted the member.
  bool allows({
    required Set<PluginCapability> capabilities,
    required List<String> networkDomains,
    required bool secureStorage,
  }) => switch (this) {
    always => true,
    networkPermission => networkDomains.isNotEmpty,
    secureStoragePermission => secureStorage,
    accountCapability => capabilities.contains(PluginCapability.account),
  };
}

/// Where the runtime takes a namespaced [HostMemberKind.value] member's
/// string from.
enum HostValue {
  /// `host.auth.callbackUrl`: the plugin's sign-in callback address in this
  /// build's flavour (`SignInCallbackAddress`).
  signInCallbackUrl,
}

/// One member of the host API: [name] as seen from plugin code under
/// `host` (`fetch`, `storage.get`), the [since] API version that added it
/// (a minor version only adds optional members; a removal needs a new
/// major, which is a different table), its [kind] and its [grant].
final class HostApiMember {
  const HostApiMember(
    this.name, {
    required this.kind,
    required this.since,
    this.grant = HostGrant.always,
    this.value,
  });

  final String name;
  final HostMemberKind kind;
  final ApiVersion since;
  final HostGrant grant;

  /// For a namespaced value member, what its string is; null otherwise.
  final HostValue? value;

  /// Whether a plugin negotiated at [version] can see this member (grants
  /// aside): same major, and a minor at least [since]'s.
  bool existsIn(ApiVersion version) =>
      version.major == since.major && version.minor >= since.minor;

  @override
  String toString() =>
      'HostApiMember($name, ${kind.name}, since $since, '
      '${grant.name})';
}

const _v1_0 = ApiVersion(1, 0);
const _v1_1 = ApiVersion(1, 1);

/// The host API of this app, every version. Add a member of a later minor
/// with its `since`; plugins that declared an older minor never see it.
///
/// `host.auth.callbackUrl` is a read-only string under `auth` (shim API
/// version 7 installs namespaced values); like `openSignIn` it exists only
/// for plugins declaring `account`.
const List<HostApiMember> hostApiMembers = [
  HostApiMember('apiVersion', kind: HostMemberKind.value, since: _v1_0),
  HostApiMember('PluginError', kind: HostMemberKind.constructor, since: _v1_0),
  HostApiMember('log.debug', kind: HostMemberKind.notify, since: _v1_0),
  HostApiMember('log.info', kind: HostMemberKind.notify, since: _v1_0),
  HostApiMember('log.warn', kind: HostMemberKind.notify, since: _v1_0),
  HostApiMember('log.error', kind: HostMemberKind.notify, since: _v1_0),
  HostApiMember(
    'fetch',
    kind: HostMemberKind.async,
    since: _v1_0,
    grant: HostGrant.networkPermission,
  ),
  HostApiMember('storage.get', kind: HostMemberKind.async, since: _v1_0),
  HostApiMember('storage.set', kind: HostMemberKind.async, since: _v1_0),
  HostApiMember('storage.remove', kind: HostMemberKind.async, since: _v1_0),
  HostApiMember('storage.keys', kind: HostMemberKind.async, since: _v1_0),
  HostApiMember(
    'secureStorage.get',
    kind: HostMemberKind.async,
    since: _v1_0,
    grant: HostGrant.secureStoragePermission,
  ),
  HostApiMember(
    'secureStorage.set',
    kind: HostMemberKind.async,
    since: _v1_0,
    grant: HostGrant.secureStoragePermission,
  ),
  HostApiMember(
    'secureStorage.remove',
    kind: HostMemberKind.async,
    since: _v1_0,
    grant: HostGrant.secureStoragePermission,
  ),
  HostApiMember(
    'auth.openSignIn',
    kind: HostMemberKind.async,
    since: _v1_0,
    grant: HostGrant.accountCapability,
  ),
  HostApiMember(
    'auth.callbackUrl',
    kind: HostMemberKind.value,
    since: _v1_0,
    grant: HostGrant.accountCapability,
    value: HostValue.signInCallbackUrl,
  ),
  HostApiMember('settings.get', kind: HostMemberKind.async, since: _v1_0),
  HostApiMember('settings.all', kind: HostMemberKind.async, since: _v1_0),
  // Host API 1.1 (add-librivox-debrid D1): a 1.0 plugin never sees it.
  HostApiMember('settings.secret', kind: HostMemberKind.async, since: _v1_1),
  // Every plugin, no permission (owner decision of 2026-12-15; PLG-314).
  HostApiMember('crypto.randomBytes', kind: HostMemberKind.async, since: _v1_0),
  HostApiMember('crypto.sha256', kind: HostMemberKind.async, since: _v1_0),
];

/// The notify members the worker always installs first, in this order
/// (`plugin_worker.dart`); the table must list exactly these.
const List<String> hostLogMembers = [
  'log.debug',
  'log.info',
  'log.warn',
  'log.error',
];

/// What one plugin is granted.
final class HostApiGrant {
  const HostApiGrant({required this.apiVersion, required this.members});

  /// The negotiated version, shown to the plugin as `host.apiVersion`.
  final ApiVersion apiVersion;

  /// Every granted member, in table order.
  final List<HostApiMember> members;

  /// The granted names (`apiVersion`, `fetch`, `storage.get`, ...).
  List<String> get names => [for (final m in members) m.name];

  /// The granted async members, in table order: the `hostMembers` the
  /// worker defines after the log members.
  List<String> get asyncMembers => [
    for (final m in members)
      if (m.kind == HostMemberKind.async) m.name,
  ];

  /// The granted namespaced value members (`auth.callbackUrl`), in table
  /// order; `apiVersion` is not one of them (the shim installs it).
  List<HostApiMember> get valueMembers => [
    for (final m in members)
      if (m.value != null) m,
  ];
}

/// A host API table together with the API versions the host supports.
/// [HostApiSurface.current] is the app's; tests build others (a later minor
/// with an extra member) to prove version gating.
final class HostApiSurface {
  const HostApiSurface({
    this.members = hostApiMembers,
    this.supported = hostSupportedApi,
  });

  /// The app's host API.
  static const current = HostApiSurface();

  final List<HostApiMember> members;
  final HostApiSupport supported;

  /// The members granted to a plugin that declared [declared] (its
  /// negotiated version), with [capabilities], [networkDomains]
  /// (`permissions.network`) and [secureStorage]
  /// (`permissions.secureStorage`). Throws [ArgumentError] when [declared]
  /// is not compatible with [supported] (installation and launch refuse
  /// such plugins first, `checkApiCompatibility`), and [StateError] when the
  /// table itself is inconsistent ([problems]).
  HostApiGrant grant({
    required ApiVersion declared,
    required Set<PluginCapability> capabilities,
    required List<String> networkDomains,
    required bool secureStorage,
  }) {
    final compatible = checkApiCompatibility(declared, host: supported);
    if (compatible is! ApiCompatible) {
      throw ArgumentError.value(
        '$declared',
        'declared',
        'not supported by this host (API ${supported.major}.'
            '${supported.minor})',
      );
    }
    final issues = problems();
    if (issues.isNotEmpty) {
      throw StateError('inconsistent host API table: ${issues.join('; ')}');
    }
    final version = compatible.version;
    return HostApiGrant(
      apiVersion: version,
      members: List.unmodifiable([
        for (final m in members)
          if (m.existsIn(version) &&
              m.grant.allows(
                capabilities: capabilities,
                networkDomains: networkDomains,
                secureStorage: secureStorage,
              ))
            m,
      ]),
    );
  }

  /// What is wrong with the table, or nothing: a member newer than the
  /// supported version or of another major, a duplicate or malformed name,
  /// a name that is both a member and a namespace, log members that are
  /// not exactly [hostLogMembers] (always granted, since the first minor),
  /// `apiVersion` or `PluginError` missing from the first minor or gated.
  List<String> problems() {
    final out = <String>[];
    final seen = <String>{};
    final heads = <String, bool>{}; // head -> is a namespace
    final first = ApiVersion(supported.major, 0);
    final name = RegExp(r'^[A-Za-z][A-Za-z0-9]*(\.[A-Za-z][A-Za-z0-9]*)?$');
    for (final m in members) {
      if (!name.hasMatch(m.name) || m.name.length > maxHostMemberChars) {
        out.add('${m.name}: malformed name');
      }
      if (!seen.add(m.name)) out.add('${m.name}: listed twice');
      final parts = m.name.split('.');
      final spaced = parts.length > 1;
      final before = heads[parts.first];
      if (before != null && before != spaced) {
        out.add('${parts.first}: both a member and a namespace');
      }
      heads[parts.first] = spaced;
      if (m.since.major != supported.major || m.since.minor > supported.minor) {
        out.add('${m.name}: since ${m.since} is outside the supported API');
      }
      final computed = m.kind == HostMemberKind.value && spaced;
      if (computed != (m.value != null)) {
        out.add(
          '${m.name}: a value member inside a namespace needs a HostValue, '
          'and only such a member may have one',
        );
      }
      final fixed =
          (m.kind == HostMemberKind.value && !spaced) ||
          m.kind == HostMemberKind.constructor ||
          m.kind == HostMemberKind.notify;
      if (fixed && (m.since != first || m.grant != HostGrant.always)) {
        out.add(
          '${m.name}: installed by the shim or worker for every '
          'plugin, so it must exist since $first for everyone',
        );
      }
    }
    final logs = [
      for (final m in members)
        if (m.kind == HostMemberKind.notify) m.name,
    ];
    if (logs.join(',') != hostLogMembers.join(',')) {
      out.add('the notify members must be exactly $hostLogMembers');
    }
    final shimOwned = {
      for (final m in members)
        if ((m.kind == HostMemberKind.value && m.value == null) ||
            m.kind == HostMemberKind.constructor)
          m.name,
    };
    if (shimOwned.length != 2 ||
        !shimOwned.containsAll(const ['apiVersion', 'PluginError'])) {
      out.add('the shim installs exactly apiVersion and PluginError');
    }
    final asyncCount = members
        .where((m) => m.kind == HostMemberKind.async || m.value != null)
        .length;
    if (asyncCount + hostLogMembers.length > maxHostMembers) {
      out.add('more members than the shim allows ($maxHostMembers)');
    }
    return out;
  }
}

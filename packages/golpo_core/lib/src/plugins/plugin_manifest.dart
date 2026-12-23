/// The plugin manifest model.
///
/// Instances are immutable and compare by value. Building one from JSON is
/// done by [PluginManifest.fromJson] (see `manifest_parser.dart`); the model
/// itself enforces no semantic rules (id format, length limits, permission
/// consistency), which belong to `ManifestValidator`s.
library;

import 'host_name.dart';
import 'manifest_parser.dart';
import 'versions.dart';

/// A host capability a plugin may declare.
enum PluginCapability {
  search('search'),
  source('source'),
  account('account'),
  metadata('metadata'),
  progressSync('progress-sync'),
  texts('texts');

  const PluginCapability(this.wireName);

  /// The name used in `manifest.json`.
  final String wireName;

  /// The capability named [name], or null when unknown.
  static PluginCapability? fromWireName(String name) {
    for (final value in values) {
      if (value.wireName == name) return value;
    }
    return null;
  }
}

/// Type of a plugin setting.
enum SettingType {
  string('string'),
  boolean('boolean'),
  enumeration('enum'),
  integer('integer'),

  /// A key the user types, such as a provider API key (plugin API 1.1). Its
  /// default is always `""`; the value is never kept with ordinary settings.
  secret('secret');

  const SettingType(this.wireName);

  /// The name used in `manifest.json`.
  final String wireName;

  /// The type named [name], or null when unknown (including `password`, which stays refused).
  static SettingType? fromWireName(String name) {
    for (final value in values) {
      if (value.wireName == name) return value;
    }
    return null;
  }
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// JSON deep equality for the preserved unknown fields.
bool _jsonEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_jsonEquals(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

int _jsonHash(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => '$k').toList()..sort();
    return Object.hashAll([
      for (final k in keys) Object.hash(k, _jsonHash(v[k])),
    ]);
  }
  if (v is List) return Object.hashAll(v.map(_jsonHash));
  return v.hashCode;
}

/// The plugin's author.
class ManifestAuthor {
  const ManifestAuthor({required this.name, this.url});

  final String name;
  final String? url;

  Map<String, Object?> toJson() => {'name': name, if (url != null) 'url': url};

  @override
  bool operator ==(Object other) =>
      other is ManifestAuthor && other.name == name && other.url == url;

  @override
  int get hashCode => Object.hash(name, url);
}

/// The `permissions` section.
class ManifestPermissions {
  ManifestPermissions({
    required List<String> network,
    List<String>? signIn,
    required this.secureStorage,
  }) : network = List.unmodifiable(network),
       signIn = signIn == null ? null : List.unmodifiable(signIn),
       signInDomains = List.unmodifiable([
         for (final entry in signIn ?? const <String>[])
           ?normalizeHostName(entry),
       ]);

  /// Allowed network hosts (exact or `*.example.com`). Empty means none.
  final List<String> network;

  /// Hosts the sign-in sheet may open, as written; null when not declared.
  final List<String>? signIn;

  /// The canonical sign-in hosts (task 1.18): each [signIn] entry normalised
  /// by [normalizeHostName] (lowercase ASCII, A-labels, no trailing dot), in
  /// declared order. This is what the consent screen lists and the sign-in
  /// service confines the sheet to.
  ///
  /// Derived from [signIn], so not part of equality or [toJson]. It is only
  /// meaningful on a manifest that passed `SignInPermissionValidator` (which
  /// guarantees every entry is an exact, distinct, network-allowed host);
  /// entries that do not normalise (a wildcard, a URL, an IP literal) are
  /// left out here so an unvalidated model can never widen it. The sign-in service
  /// builds `SignInDomains.fromManifest`, which re-runs the validation.
  final List<String> signInDomains;

  /// Whether the plugin may use secure storage.
  final bool secureStorage;

  Map<String, Object?> toJson() => {
    'network': network,
    if (signIn != null) 'signIn': signIn,
    'secureStorage': secureStorage,
  };

  @override
  bool operator ==(Object other) =>
      other is ManifestPermissions &&
      _listEquals(other.network, network) &&
      (other.signIn == null
          ? signIn == null
          : signIn != null && _listEquals(other.signIn!, signIn!)) &&
      other.secureStorage == secureStorage;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(network),
    Object.hashAll(signIn ?? []),
    signIn == null,
    secureStorage,
  );
}

/// One option of an `enum` setting.
class SettingOption {
  const SettingOption({required this.value, required this.label});

  final String value;
  final String label;

  Map<String, Object?> toJson() => {'value': value, 'label': label};

  @override
  bool operator ==(Object other) =>
      other is SettingOption && other.value == value && other.label == label;

  @override
  int get hashCode => Object.hash(value, label);
}

/// One entry of the `settings` schema.
class SettingField {
  SettingField({
    required this.key,
    required this.label,
    required this.type,
    required this.defaultValue,
    List<SettingOption> options = const [],
  }) : options = List.unmodifiable(options);

  final String key;
  final String label;
  final SettingType type;

  /// The default as written in the manifest. Whether it fits [type] is a
  /// validation rule, not a parsing rule.
  final Object? defaultValue;

  /// Options of an `enum` setting, empty for other types.
  final List<SettingOption> options;

  Map<String, Object?> toJson() => {
    'key': key,
    'label': label,
    'type': type.wireName,
    'default': defaultValue,
    if (type == SettingType.enumeration)
      'options': [for (final o in options) o.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is SettingField &&
      other.key == key &&
      other.label == label &&
      other.type == type &&
      _jsonEquals(other.defaultValue, defaultValue) &&
      _listEquals(other.options, options);

  @override
  int get hashCode => Object.hash(
    key,
    label,
    type,
    _jsonHash(defaultValue),
    Object.hashAll(options),
  );
}

/// The `bundle` section: the JavaScript file and its hash.
class BundleRef {
  const BundleRef({required this.file, required this.sha256});

  /// The bundle file name.
  final String file;

  /// Lowercase hex SHA-256 of the bundle bytes, as declared.
  final String sha256;

  Map<String, Object?> toJson() => {'file': file, 'sha256': sha256};

  @override
  bool operator ==(Object other) =>
      other is BundleRef && other.file == file && other.sha256 == sha256;

  @override
  int get hashCode => Object.hash(file, sha256);
}

/// The optional `icon` section.
class IconRef {
  const IconRef({required this.file, required this.sha256});

  final String file;
  final String sha256;

  Map<String, Object?> toJson() => {'file': file, 'sha256': sha256};

  @override
  bool operator ==(Object other) =>
      other is IconRef && other.file == file && other.sha256 == sha256;

  @override
  int get hashCode => Object.hash(file, sha256);
}

/// A parsed `manifest.json`.
///
/// Unknown top-level fields are preserved in [unknownFields] (and written back
/// by [toJson]) so a newer minor API's additions survive a round trip and the
/// canonical form that a signature covers is never altered by this model.
class PluginManifest {
  PluginManifest({
    required this.id,
    required this.name,
    required this.version,
    required this.author,
    required this.description,
    required this.apiVersion,
    required List<PluginCapability> capabilities,
    required this.permissions,
    List<SettingField> settings = const [],
    required this.bundle,
    this.icon,
    this.keyId,
    Map<String, Object?> unknownFields = const {},
  }) : capabilities = List.unmodifiable(capabilities),
       settings = List.unmodifiable(settings),
       unknownFields = Map.unmodifiable(unknownFields);

  /// Parses a decoded manifest, collecting every structural error.
  static ManifestParseResult fromJson(Map<String, Object?> json) =>
      parseManifestJson(json);

  final String id;
  final String name;
  final SemanticVersion version;
  final ManifestAuthor author;
  final String description;
  final ApiVersion apiVersion;
  final List<PluginCapability> capabilities;
  final ManifestPermissions permissions;
  final List<SettingField> settings;
  final BundleRef bundle;
  final IconRef? icon;

  /// Id of the publisher key that signs this manifest, when it is signed.
  final String? keyId;

  /// Top-level fields this version of the model does not know.
  final Map<String, Object?> unknownFields;

  /// The manifest as JSON. `PluginManifest.fromJson(m.toJson())` yields an
  /// equal manifest.
  Map<String, Object?> toJson() => {
    ...unknownFields,
    'id': id,
    'name': name,
    'version': version.toString(),
    'author': author.toJson(),
    'description': description,
    'apiVersion': apiVersion.toString(),
    'capabilities': [for (final c in capabilities) c.wireName],
    'permissions': permissions.toJson(),
    if (settings.isNotEmpty) 'settings': [for (final s in settings) s.toJson()],
    'bundle': bundle.toJson(),
    if (icon != null) 'icon': icon!.toJson(),
    if (keyId != null) 'keyId': keyId,
  };

  @override
  bool operator ==(Object other) =>
      other is PluginManifest &&
      other.id == id &&
      other.name == name &&
      other.version == version &&
      other.author == author &&
      other.description == description &&
      other.apiVersion == apiVersion &&
      _listEquals(other.capabilities, capabilities) &&
      other.permissions == permissions &&
      _listEquals(other.settings, settings) &&
      other.bundle == bundle &&
      other.icon == icon &&
      other.keyId == keyId &&
      _jsonEquals(other.unknownFields, unknownFields);

  @override
  int get hashCode => Object.hash(
    id,
    name,
    version,
    author,
    description,
    apiVersion,
    Object.hashAll(capabilities),
    permissions,
    Object.hashAll(settings),
    bundle,
    icon,
    keyId,
    _jsonHash(unknownFields),
  );

  @override
  String toString() => 'PluginManifest($id $version)';
}

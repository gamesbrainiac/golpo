/// Strict-by-type parsing of `manifest.json` content.
///
/// Parsing checks structure only: required fields, JSON types, and values that
/// cannot be represented in the model (a version that is not a semantic
/// version, an unknown capability or setting type). Every structural error is
/// collected in one pass. Semantic rules are the job of [ManifestValidator]s.
library;

import 'dart:convert';

import 'package_error.dart';
import 'plugin_manifest.dart';
import 'versions.dart';

/// Outcome of parsing: a manifest or the list of errors, never both.
sealed class ManifestParseResult {
  const ManifestParseResult();

  /// The manifest when parsing succeeded, otherwise null.
  PluginManifest? get manifest;

  /// The errors found; empty when parsing succeeded.
  List<PackageError> get errors;

  bool get isValid => manifest != null;
}

/// Parsing succeeded.
final class ManifestParsed extends ManifestParseResult {
  const ManifestParsed(this.manifest);

  @override
  final PluginManifest manifest;

  @override
  List<PackageError> get errors => const [];
}

/// Parsing (or a validator) found errors.
final class ManifestRejected extends ManifestParseResult {
  ManifestRejected(List<PackageError> errors)
    : errors = List.unmodifiable(errors);

  @override
  final List<PackageError> errors;

  @override
  PluginManifest? get manifest => null;
}

/// Seam for the semantic rules of tasks 1.3, 1.4 and 1.12: identity limits,
/// capability and permission consistency, settings defaults, network and
/// sign-in domain rules. Implementations return every error they find and
/// never throw. Hand them to [parseManifest] or [parseManifestJson].
abstract interface class ManifestValidator {
  List<PackageError> validate(PluginManifest manifest);
}

/// Parses manifest text. Not-JSON and non-object input yield
/// `manifest.malformed`.
///
/// Duplicate-key and UTF-8 strictness (task 1.5) are not applied here; the
/// text is already decoded. Any [validators] run only when parsing succeeded.
ManifestParseResult parseManifest(
  String text, {
  List<ManifestValidator> validators = const [],
}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException catch (e) {
    return ManifestRejected([
      PackageError(PackageErrorCode.manifestMalformed, detail: e.message),
    ]);
  }
  if (decoded is! Map<String, Object?>) {
    return ManifestRejected([
      PackageError(
        PackageErrorCode.manifestMalformed,
        detail: 'top level is ${_typeName(decoded)}, expected an object',
      ),
    ]);
  }
  return parseManifestJson(decoded, validators: validators);
}

/// Parses an already decoded manifest object.
ManifestParseResult parseManifestJson(
  Map<String, Object?> json, {
  List<ManifestValidator> validators = const [],
}) {
  final reader = _Reader();
  final manifest = reader.manifest(json);
  if (manifest == null || reader.errors.isNotEmpty) {
    return ManifestRejected(reader.errors);
  }
  final semantic = [for (final v in validators) ...v.validate(manifest)];
  if (semantic.isNotEmpty) return ManifestRejected(semantic);
  return ManifestParsed(manifest);
}

String _typeName(Object? v) => switch (v) {
  null => 'null',
  bool() => 'a boolean',
  num() => 'a number',
  String() => 'a string',
  List() => 'an array',
  Map() => 'an object',
  _ => 'an unsupported value',
};

String _join(String parent, String key) =>
    parent.isEmpty ? key : '$parent.$key';

const _knownTopLevel = {
  'id',
  'name',
  'version',
  'author',
  'description',
  'apiVersion',
  'capabilities',
  'permissions',
  'settings',
  'bundle',
  'icon',
  'keyId',
};

class _Reader {
  final errors = <PackageError>[];

  void _missing(String path) => errors.add(
    PackageError(
      PackageErrorCode.manifestMissingField,
      field: path,
      detail: 'required field is missing',
    ),
  );

  void _invalid(
    String path,
    String detail, {
    PackageErrorCode code = PackageErrorCode.manifestInvalidField,
    String? value,
  }) =>
      errors.add(PackageError(code, field: path, value: value, detail: detail));

  /// The value of [key] in [map] as [T], or null after recording an error.
  T? _get<T extends Object>(
    Map<String, Object?> map,
    String parent,
    String key,
    String typeName, {
    bool required = true,
  }) {
    final path = _join(parent, key);
    final v = map[key];
    if (v == null) {
      if (required) _missing(path);
      return null;
    }
    if (v is! T) {
      _invalid(path, 'expected $typeName, found ${_typeName(v)}');
      return null;
    }
    return v;
  }

  String? _string(
    Map<String, Object?> map,
    String parent,
    String key, {
    bool required = true,
  }) => _get<String>(map, parent, key, 'a string', required: required);

  Map<String, Object?>? _object(
    Map<String, Object?> map,
    String parent,
    String key, {
    bool required = true,
  }) {
    final path = _join(parent, key);
    final v = map[key];
    if (v == null) {
      if (required) _missing(path);
      return null;
    }
    if (v is! Map) {
      _invalid(path, 'expected an object, found ${_typeName(v)}');
      return null;
    }
    return v.cast<String, Object?>();
  }

  List<String>? _stringList(
    Map<String, Object?> map,
    String parent,
    String key, {
    bool required = true,
  }) {
    final list = _get<List<Object?>>(
      map,
      parent,
      key,
      'an array',
      required: required,
    );
    if (list == null) return null;
    final path = _join(parent, key);
    final out = <String>[];
    var ok = true;
    for (var i = 0; i < list.length; i++) {
      final item = list[i];
      if (item is String) {
        out.add(item);
      } else {
        ok = false;
        _invalid('$path[$i]', 'expected a string, found ${_typeName(item)}');
      }
    }
    return ok ? out : null;
  }

  PluginManifest? manifest(Map<String, Object?> json) {
    final id = _string(json, '', 'id');
    final name = _string(json, '', 'name');
    final versionText = _string(json, '', 'version');
    final description = _string(json, '', 'description');
    final apiText = _string(json, '', 'apiVersion');
    final keyId = _string(json, '', 'keyId', required: false);

    SemanticVersion? version;
    if (versionText != null) {
      version = SemanticVersion.tryParse(versionText);
      if (version == null) {
        _invalid('version', 'not a semantic version', value: versionText);
      }
    }
    ApiVersion? apiVersion;
    if (apiText != null) {
      apiVersion = ApiVersion.tryParse(apiText);
      if (apiVersion == null) {
        _invalid('apiVersion', 'expected major.minor', value: apiText);
      }
    }

    final author = _author(json);
    final capabilities = _capabilities(json);
    final permissions = _permissions(json);
    final settings = _settings(json);
    final bundle = _fileRef(json, 'bundle', required: true);
    final icon = _fileRef(json, 'icon', required: false);

    if (errors.isNotEmpty ||
        id == null ||
        name == null ||
        version == null ||
        description == null ||
        apiVersion == null ||
        author == null ||
        capabilities == null ||
        permissions == null ||
        settings == null ||
        bundle == null) {
      return null;
    }
    return PluginManifest(
      id: id,
      name: name,
      version: version,
      author: author,
      description: description,
      apiVersion: apiVersion,
      capabilities: capabilities,
      permissions: permissions,
      settings: settings,
      bundle: BundleRef(file: bundle.$1, sha256: bundle.$2),
      icon: icon == null ? null : IconRef(file: icon.$1, sha256: icon.$2),
      keyId: keyId,
      unknownFields: {
        for (final e in json.entries)
          if (!_knownTopLevel.contains(e.key)) e.key: e.value,
      },
    );
  }

  ManifestAuthor? _author(Map<String, Object?> json) {
    final map = _object(json, '', 'author');
    if (map == null) return null;
    final name = _string(map, 'author', 'name');
    final url = _string(map, 'author', 'url', required: false);
    return name == null ? null : ManifestAuthor(name: name, url: url);
  }

  List<PluginCapability>? _capabilities(Map<String, Object?> json) {
    final raw = _get<List<Object?>>(json, '', 'capabilities', 'an array');
    if (raw == null) return null;
    if (raw.isEmpty) {
      errors.add(
        const PackageError(
          PackageErrorCode.manifestMissingField,
          field: 'capabilities',
          detail: 'at least one capability is required',
        ),
      );
      return null;
    }
    final out = <PluginCapability>[];
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      final path = 'capabilities[$i]';
      if (item is! String) {
        _invalid(path, 'expected a string, found ${_typeName(item)}');
        continue;
      }
      final cap = PluginCapability.fromWireName(item);
      if (cap == null) {
        _invalid(
          path,
          'unknown capability',
          code: PackageErrorCode.manifestUnknownCapability,
          value: item,
        );
      } else {
        out.add(cap);
      }
    }
    return out;
  }

  ManifestPermissions? _permissions(Map<String, Object?> json) {
    final map = _object(json, '', 'permissions');
    if (map == null) return null;
    final network = _stringList(map, 'permissions', 'network');
    final signIn = _stringList(map, 'permissions', 'signIn', required: false);
    final secure = _get<bool>(map, 'permissions', 'secureStorage', 'a boolean');
    if (network == null || secure == null) return null;
    if (map['signIn'] != null && signIn == null) return null;
    return ManifestPermissions(
      network: network,
      signIn: signIn,
      secureStorage: secure,
    );
  }

  List<SettingField>? _settings(Map<String, Object?> json) {
    final raw = _get<List<Object?>>(
      json,
      '',
      'settings',
      'an array',
      required: false,
    );
    if (raw == null) return json['settings'] == null ? const [] : null;
    final out = <SettingField>[];
    var ok = true;
    for (var i = 0; i < raw.length; i++) {
      final path = 'settings[$i]';
      final item = raw[i];
      if (item is! Map) {
        _invalid(path, 'expected an object, found ${_typeName(item)}');
        ok = false;
        continue;
      }
      final field = _setting(item.cast<String, Object?>(), path);
      if (field == null) {
        ok = false;
      } else {
        out.add(field);
      }
    }
    return ok ? out : null;
  }

  SettingField? _setting(Map<String, Object?> map, String path) {
    final key = _string(map, path, 'key');
    final label = _string(map, path, 'label');
    final typeText = _string(map, path, 'type');
    final hasDefault = map['default'] != null;
    if (!hasDefault) _missing('$path.default');

    SettingType? type;
    if (typeText != null) {
      type = SettingType.fromWireName(typeText);
      if (type == null) {
        _invalid(
          '$path.type',
          typeText == 'password'
              ? 'a password is not a setting: credentials must use sign-in '
                    '(a key the user types is a secret setting, API 1.1)'
              : 'unknown setting type',
          code: PackageErrorCode.manifestInvalidSetting,
          value: typeText,
        );
      }
    }

    final options = <SettingOption>[];
    var optionsOk = true;
    if (type == SettingType.enumeration) {
      final raw = _get<List<Object?>>(map, path, 'options', 'an array');
      if (raw == null) {
        optionsOk = false;
      } else {
        for (var i = 0; i < raw.length; i++) {
          final optPath = '$path.options[$i]';
          final item = raw[i];
          if (item is! Map) {
            _invalid(optPath, 'expected an object, found ${_typeName(item)}');
            optionsOk = false;
            continue;
          }
          final o = item.cast<String, Object?>();
          final value = _string(o, optPath, 'value');
          final optLabel = _string(o, optPath, 'label');
          if (value == null || optLabel == null) {
            optionsOk = false;
          } else {
            options.add(SettingOption(value: value, label: optLabel));
          }
        }
      }
    }

    if (key == null ||
        label == null ||
        type == null ||
        !hasDefault ||
        !optionsOk) {
      return null;
    }
    return SettingField(
      key: key,
      label: label,
      type: type,
      defaultValue: map['default'],
      options: options,
    );
  }

  (String, String)? _fileRef(
    Map<String, Object?> json,
    String key, {
    required bool required,
  }) {
    final map = _object(json, '', key, required: required);
    if (map == null) return null;
    final file = _string(map, key, 'file');
    final sha = _string(map, key, 'sha256');
    return file == null || sha == null ? null : (file, sha);
  }
}

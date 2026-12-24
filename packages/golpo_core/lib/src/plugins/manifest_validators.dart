/// Semantic manifest rules of task 1.3: identity, capabilities, secure-storage
/// consistency and the settings schema.
///
/// Every validator reports all the errors it finds, never throws, and names
/// the manifest field path of each. Network rules live in
/// `domain_allowlist.dart` (task 1.4) and sign-in domain rules in
/// `sign_in_domains.dart` (task 1.18). Each appends its validator to
/// [defaultManifestValidators].
library;

import 'domain_allowlist.dart';
import 'manifest_parser.dart';
import 'package_error.dart';
import 'plugin_manifest.dart';
import 'sign_in_domains.dart';
import 'strict_manifest_reader.dart' as strict;
import 'versions.dart';

/// Limits of the manifest rules. Lengths count Unicode code points.
abstract final class ManifestLimits {
  static const idMinLength = 3;
  static const idMaxLength = 100;
  static const nameMaxLength = 40;
  static const descriptionMaxLength = 300;
  static const authorNameMaxLength = 100;
  static const settingLabelMaxLength = 40;
  static const settingKeyMaxLength = 40;
  static const maxSettings = 30;
  static const maxOptions = 50;
  static const optionValueMaxLength = 100;
  static const stringDefaultMaxLength = 500;

  /// Longest value of a `secret` setting (host API 1.1), in characters.
  static const secretSettingMaxChars = 1024;

  /// Integers must survive a round trip through JSON doubles.
  static const maxSafeInteger = strict.maxSafeInteger;
}

/// The validators every manifest goes through, in reporting order. Later
/// tasks append theirs.
final List<ManifestValidator> defaultManifestValidators = List.unmodifiable([
  const IdentityValidator(),
  const CapabilityValidator(),
  const StoragePermissionValidator(),
  const SettingsSchemaValidator(),
  const NetworkPermissionValidator(),
  const SignInPermissionValidator(),
]);

/// Parses [json] and runs [validators] (by default
/// [defaultManifestValidators]).
///
/// Structural errors stop the semantic validators, because they need a model.
/// So that a manifest with, say, a missing `version` and a malformed `id`
/// still reports both, identity rules are also applied to the raw fields when
/// parsing fails.
ManifestParseResult validateManifest(
  Map<String, Object?> json, {
  List<ManifestValidator>? validators,
}) {
  final result = parseManifestJson(
    json,
    validators: validators ?? defaultManifestValidators,
  );
  if (result.manifest != null || !result.errors.any(_isStructural)) {
    return result;
  }
  final author = json['author'];
  final raw = identityErrors(
    id: _stringOrNull(json['id']),
    name: _stringOrNull(json['name']),
    description: _stringOrNull(json['description']),
    authorName: author is Map ? _stringOrNull(author['name']) : null,
  );
  final known = result.errors.map((e) => (e.code, e.field)).toSet();
  return ManifestRejected([
    ...result.errors,
    for (final e in raw)
      if (!known.contains((e.code, e.field))) e,
  ]);
}

bool _isStructural(PackageError e) => switch (e.code) {
  PackageErrorCode.manifestMalformed ||
  PackageErrorCode.manifestMissingField ||
  PackageErrorCode.manifestInvalidField ||
  PackageErrorCode.manifestUnknownCapability ||
  PackageErrorCode.manifestInvalidSetting => true,
  _ => false,
};

String? _stringOrNull(Object? v) => v is String ? v : null;

int _length(String s) => s.runes.length;

String _clip(String s) {
  final runes = s.runes.toList();
  return runes.length <= 60 ? s : '${String.fromCharCodes(runes.take(60))}...';
}

final _idPattern = RegExp(
  r'^[a-z][a-z0-9]*(-[a-z0-9]+)*(\.[a-z0-9]+(-[a-z0-9]+)*)+$',
);

bool _hasControl(String s, {bool allowNewline = false}) => s.runes.any(
  (r) =>
      (r < 0x20 && !(allowNewline && (r == 0x0A || r == 0x0D))) ||
      (r >= 0x7F && r <= 0x9F),
);

/// Identity rule violations for whichever fields are given (null skips the
/// field).
List<PackageError> identityErrors({
  String? id,
  String? name,
  String? description,
  String? authorName,
}) {
  final errors = <PackageError>[];
  void invalid(String field, String detail, String? value) => errors.add(
    PackageError(
      PackageErrorCode.manifestInvalidField,
      field: field,
      value: value == null ? null : _clip(value),
      detail: detail,
    ),
  );

  if (id != null) {
    final n = _length(id);
    if (n < ManifestLimits.idMinLength || n > ManifestLimits.idMaxLength) {
      invalid(
        'id',
        'must be ${ManifestLimits.idMinLength} to '
            '${ManifestLimits.idMaxLength} characters',
        id,
      );
    } else if (!_idPattern.hasMatch(id)) {
      invalid(
        'id',
        'must be reverse-DNS: lowercase letters, digits and hyphens in '
            'dot-separated segments, such as org.example.plugin',
        id,
      );
    } else if (id.endsWith('.setting')) {
      // Secret settings live in the keychain under `golpo.plugin.<id>.setting.<key>`,
      // so an id ending in `.setting` could share names with another plugin's.
      invalid(
        'id',
        'the last part of the id must not be "setting": its keychain names '
            'could overlap another plugin\'s secret settings',
        id,
      );
    }
  }
  if (name != null &&
      (name.trim().isEmpty ||
          _length(name) > ManifestLimits.nameMaxLength ||
          _hasControl(name))) {
    invalid(
      'name',
      'must be 1 to ${ManifestLimits.nameMaxLength} characters without '
          'control characters',
      name,
    );
  }
  if (description != null &&
      (_length(description) > ManifestLimits.descriptionMaxLength ||
          _hasControl(description, allowNewline: true))) {
    invalid(
      'description',
      'must be at most ${ManifestLimits.descriptionMaxLength} characters '
          'without control characters',
      null,
    );
  }
  if (authorName != null &&
      (authorName.trim().isEmpty ||
          _length(authorName) > ManifestLimits.authorNameMaxLength ||
          _hasControl(authorName))) {
    invalid(
      'author.name',
      'must be 1 to ${ManifestLimits.authorNameMaxLength} characters '
          'without control characters',
      authorName,
    );
  }
  return errors;
}

/// `id`, `name`, `description` and `author.name` rules. `version` and
/// `apiVersion` are checked while parsing.
class IdentityValidator implements ManifestValidator {
  const IdentityValidator();

  @override
  List<PackageError> validate(PluginManifest manifest) => identityErrors(
    id: manifest.id,
    name: manifest.name,
    description: manifest.description,
    authorName: manifest.author.name,
  );
}

/// Capabilities are non-empty and unique.
///
/// Unknown names are rejected while parsing. The companion declaration each
/// capability needs is checked by [StoragePermissionValidator] (`account`
/// needs secure storage) and [SignInPermissionValidator] (`account` needs
/// sign-in domains).
class CapabilityValidator implements ManifestValidator {
  const CapabilityValidator();

  @override
  List<PackageError> validate(PluginManifest manifest) {
    final errors = <PackageError>[];
    if (manifest.capabilities.isEmpty) {
      errors.add(
        const PackageError(
          PackageErrorCode.manifestMissingField,
          field: 'capabilities',
          detail: 'at least one capability is required',
        ),
      );
    }
    final seen = <PluginCapability>{};
    for (var i = 0; i < manifest.capabilities.length; i++) {
      final cap = manifest.capabilities[i];
      if (!seen.add(cap)) {
        errors.add(
          PackageError(
            PackageErrorCode.manifestInvalidField,
            field: 'capabilities[$i]',
            value: cap.wireName,
            detail: 'capability is declared more than once',
          ),
        );
      }
    }
    return errors;
  }
}

/// `account` requires `permissions.secureStorage: true`.
///
/// `secureStorage: true` without `account` is allowed; the host grants that
/// plugin no storage.
class StoragePermissionValidator implements ManifestValidator {
  const StoragePermissionValidator();

  @override
  List<PackageError> validate(PluginManifest manifest) {
    if (manifest.capabilities.contains(PluginCapability.account) &&
        !manifest.permissions.secureStorage) {
      return const [
        PackageError(
          PackageErrorCode.manifestInconsistentPermissions,
          field: 'permissions.secureStorage',
          detail: 'the account capability requires secureStorage: true',
        ),
      ];
    }
    return const [];
  }
}

/// `secret` settings arrived with API 1.1: the declared version must be 1.1
/// or later of the same major.
bool _secretAllowed(ApiVersion v) =>
    v.major > 1 || (v.major == 1 && v.minor >= 1);

final _settingKeyPattern = RegExp(r'^[A-Za-z][A-Za-z0-9_]*$');

/// The `settings` schema: well-formed unique keys, labels, defaults that fit
/// the type, and options for `enum` settings.
class SettingsSchemaValidator implements ManifestValidator {
  const SettingsSchemaValidator();

  @override
  List<PackageError> validate(PluginManifest manifest) {
    final errors = <PackageError>[];
    final settings = manifest.settings;
    if (settings.length > ManifestLimits.maxSettings) {
      errors.add(
        const PackageError(
          PackageErrorCode.manifestInvalidSetting,
          field: 'settings',
          detail: 'at most ${ManifestLimits.maxSettings} settings are allowed',
        ),
      );
    }
    final keys = <String>{};
    for (var i = 0; i < settings.length; i++) {
      final s = settings[i];
      final path = 'settings[$i]';
      void bad(String field, String detail) => errors.add(
        PackageError(
          PackageErrorCode.manifestInvalidSetting,
          field: '$path.$field',
          value: _clip(s.key),
          detail: detail,
        ),
      );

      if (s.key.length > ManifestLimits.settingKeyMaxLength ||
          !_settingKeyPattern.hasMatch(s.key)) {
        bad(
          'key',
          'must start with a letter and use only letters, digits and '
              'underscores, at most ${ManifestLimits.settingKeyMaxLength} '
              'characters',
        );
      } else if (!keys.add(s.key)) {
        bad('key', 'setting key is declared more than once');
      }
      if (s.label.trim().isEmpty ||
          _length(s.label) > ManifestLimits.settingLabelMaxLength ||
          _hasControl(s.label)) {
        bad(
          'label',
          'must be 1 to ${ManifestLimits.settingLabelMaxLength} characters',
        );
      }
      _checkDefault(s, bad);
      if (s.type == SettingType.secret &&
          !_secretAllowed(manifest.apiVersion)) {
        bad('type', 'a secret setting needs apiVersion 1.1 or later');
      }
    }
    return errors;
  }

  void _checkDefault(SettingField s, void Function(String, String) bad) {
    final d = s.defaultValue;
    switch (s.type) {
      case SettingType.string:
        if (d is! String) {
          bad('default', 'a string setting needs a string default');
        } else if (_length(d) > ManifestLimits.stringDefaultMaxLength) {
          bad(
            'default',
            'default is longer than '
                '${ManifestLimits.stringDefaultMaxLength} characters',
          );
        }
      case SettingType.boolean:
        if (d is! bool) {
          bad('default', 'a boolean setting needs true or false as default');
        }
      case SettingType.integer:
        if (d is! int || d.abs() > ManifestLimits.maxSafeInteger) {
          bad('default', 'an integer setting needs a whole number default');
        }
      case SettingType.enumeration:
        _checkEnum(s, bad);
      case SettingType.secret:
        if (d != '') {
          bad(
            'default',
            'a secret has no default: it must be the empty string',
          );
        }
    }
  }

  void _checkEnum(SettingField s, void Function(String, String) bad) {
    final options = s.options;
    if (options.isEmpty) {
      bad('options', 'an enum setting needs at least one option');
    } else if (options.length > ManifestLimits.maxOptions) {
      bad('options', 'at most ${ManifestLimits.maxOptions} options');
    }
    final values = <String>{};
    for (var j = 0; j < options.length; j++) {
      final o = options[j];
      if (o.value.isEmpty ||
          _length(o.value) > ManifestLimits.optionValueMaxLength) {
        bad(
          'options[$j].value',
          'must be 1 to ${ManifestLimits.optionValueMaxLength} characters',
        );
      } else if (!values.add(o.value)) {
        bad('options[$j].value', 'option value is declared more than once');
      }
      if (o.label.trim().isEmpty ||
          _length(o.label) > ManifestLimits.settingLabelMaxLength ||
          _hasControl(o.label)) {
        bad(
          'options[$j].label',
          'must be 1 to ${ManifestLimits.settingLabelMaxLength} characters',
        );
      }
    }
    final d = s.defaultValue;
    if (d is! String || !options.any((o) => o.value == d)) {
      bad('default', 'default must be one of the option values');
    }
  }
}

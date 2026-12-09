/// Stub step definitions for the `plugin-package` feature files.
///
/// Every step throws [UnimplementedError] so a scenario that loses its `@wip`
/// tag before its task lands fails loudly instead of reporting "undefined".
/// They live here only because the plugin host package
/// (`packages/golpo_plugin_host/`) and its own domain runner do not exist yet;
/// they move to that package's step registry when it does (tasks 1.11, 1.16
/// and 1.21 of add-plugin-runtime turn them green).
library;

import 'dart:convert';

import 'package:golpo_core/golpo_core.dart';

import '../support/plugin_package_fixture.dart';
import 'registry.dart';

/// Every step phrase used by `features/plugin-package/`, `{string}` marking
/// each quoted parameter. Keywords (Given/When/Then) are not part of a match.
const _pluginPackageSteps = <String>[
  'App Store-safe mode is on',
  'a manifest at {string} that names the bundle {string}',
  'a package signed by a publisher key the host knows',
  'a package whose bundle has one byte changed after {string} was computed',
  'a package whose bundle hashes to the manifest\'s {string}',
  'a plugin package file signed by a key already on device',
  'a well-formed archive',
  'a well-formed archive whose entries would expand beyond 5 MB',
  'an archive with entries:',
  'an installed plugin',
  'an unpacked package directory with files:',
  'an unpacked package is offered',
  'an unpacked package signed by a publisher key the host knows',
  'an unpacked package whose bundle response grows past the 5 MB budget',
  'an unpacked package whose downloaded bundle differs from the manifest\'s {string}',
  'an unpacked package whose manifest and bundle download',
  'an unpacked package whose manifest declares apiVersion {string}',
  'an unpacked package whose manifest has no {string}',
  'an unpacked package whose manifest response exceeds 256 KB',
  'integrity validation passes',
  'it can only be installed as unverified',
  'it can only be installed as unverified, outside App Store-safe mode',
  'its stored bundle file is modified',
  'nothing is staged',
  'nothing is written outside the staging area',
  'reinstall is offered',
  'the archive also contains the entry {string}',
  'the archive has no signature file',
  'the bundle cannot be found beside it',
  'the device is offline',
  'the files are staged as an archive would be',
  'the host aborts with error {string}',
  'the host checks the bundle hash',
  'the host does not parse the bundle',
  'the host fails with error {string}',
  'the host fetches nothing from {string}',
  'the host fetches {string}',
  'the host reads the archive',
  'the host refuses it with {string}',
  'the host refuses to load it',
  'the host rejects the package with error {string} naming {string}',
  'the host resolves the bundle',
  'the host stages the unpacked package',
  'the host stops extracting at the limit',
  'the host validates the package',
  'the host verifies the signature',
  'the install fails with error {string}',
  'the manifest is altered after signing',
  'the manifest\'s keys are reordered without changing values',
  'the package is attributed to that publisher',
  'the package is not shown as unverified',
  'the package is treated as unsigned',
  'the package proceeds to manifest validation',
  'the plugin is marked as {string}',
  'the plugin is next loaded',
  'the plugin\'s sign-in domains record {string}',
  'the request for {string} answers HTTP 503',
  'the request for {string} answers not found',
  'the request for {string} times out',
  'validation completes and reports the package as valid with its publisher',
];

/// Registers the plugin-package steps: real ones first, then the failing
/// stubs of scenarios still tagged `@wip`.
void registerPluginPackageSteps(StepRegistry registry) {
  _registerManifestSteps(registry);
  _registerApiVersionSteps(registry);
  registry
    ..define(
      'a manifest text containing the key {string} twice with different values',
      (ctx, args) {
        final key = args[0]! as String;
        final first = jsonEncode({
          ..._strictReaderManifest,
          key: 'first-value',
        });
        // Without the repeat the manifest must be accepted, so a rejection
        // can only come from the duplicate.
        final baseline = readManifestBytes(utf8.encode(first));
        if (!baseline.isValid) {
          throw StateError('Fixture manifest is invalid: ${baseline.errors}');
        }
        // Append the repeated key by hand: no JSON encoder emits a duplicate.
        final text =
            '${first.substring(0, first.length - 1)},'
            '${jsonEncode(key)}:"second-value"}';
        ctx['manifestBytes'] = utf8.encode(text);
      },
    )
    ..define('the host reads the manifest', (ctx, args) {
      final manifestBytes = ctx['manifestBytes'];
      if (manifestBytes is! List<int>) {
        throw StateError('No manifest bytes to read');
      }
      final result = readManifestBytes(manifestBytes);
      ctx['manifestResult'] = result;
      ctx['errors'] = result.errors;
    })
    ..define('the host rejects the package with error {string}', (ctx, args) {
      final code = args[0]! as String;
      if (PackageErrorCode.fromCode(code) == null) {
        throw StateError('Unknown package error code $code');
      }
      final errors = ctx['errors'];
      if (errors is! List<PackageError>) {
        throw StateError('No package errors were recorded');
      }
      if (!errors.any((e) => e.codeName == code)) {
        throw StateError(
          'Expected error $code, got ${errors.map((e) => e.codeName).toList()}',
        );
      }
    })
    ..define('a package rejected with error {string}', (ctx, args) {
      final code = PackageErrorCode.fromCode(args[0]! as String);
      if (code == null) {
        throw StateError('Unknown package error code ${args[0]}');
      }
      ctx['error'] = PackageError(code);
    })
    ..define('the error message is read', (ctx, args) {
      final error = ctx['error'];
      if (error is! PackageError) {
        throw StateError('No package error to read a message from');
      }
      ctx['message'] = error.message;
    })
    ..define(
      'the message explains in plain language that the plugin could not be '
      'verified and should not be trusted',
      (ctx, args) {
        final message = '${ctx['message']}'.toLowerCase();
        for (final phrase in [
          'could not be verified',
          'should not be trusted',
        ]) {
          if (!message.contains(phrase)) {
            throw StateError('Message lacks "$phrase": $message');
          }
        }
        for (final leak in ['exception', 'stack', '#0', 'package:']) {
          if (message.contains(leak)) {
            throw StateError('Message leaks technical text "$leak": $message');
          }
        }
      },
    );
  for (final step in _pluginPackageSteps) {
    registry.define(step, (ctx, args) {
      throw UnimplementedError(step);
    });
  }
}

// ---- Manifest steps (real) -------------------------------------------------

PluginPackageFixture _fixture(ScenarioContext ctx) {
  final f = ctx['fixture'];
  if (f is! PluginPackageFixture) {
    throw StateError('No manifest yet: start with "a valid manifest"');
  }
  return f;
}

void _setManifest(ScenarioContext ctx, Map<String, Object?> fields) =>
    ctx['fixture'] = _fixture(ctx).withManifest(fields);

/// Replaces keys inside the `permissions` object of the scenario's manifest.
void _setPermissions(ScenarioContext ctx, Map<String, Object?> changes) {
  final permissions = {
    ..._fixture(ctx).manifestJson()['permissions']! as Map<String, Object?>,
  };
  for (final e in changes.entries) {
    if (e.value == null) {
      permissions.remove(e.key);
    } else {
      permissions[e.key] = e.value;
    }
  }
  _setManifest(ctx, {'permissions': permissions});
}

List<String> _csv(String text) => [
  for (final part in text.split(','))
    if (part.trim().isNotEmpty) part.trim(),
];

/// A table or quoted value as the manifest would hold it: `author` is an
/// object with a name, everything else stays text.
Object? _fieldValue(String field, String value) =>
    field == 'author' ? {'name': value} : value;

/// A setting default as the author would write it for [type]: whole numbers
/// and `true`/`false` become numbers and booleans, anything else stays text.
Object? _settingDefault(String type, String text) => switch (type) {
  'integer' => int.tryParse(text) ?? text,
  'boolean' => switch (text) {
    'true' => true,
    'false' => false,
    _ => text,
  },
  _ => text,
};

void _addSetting(
  ScenarioContext ctx,
  String key,
  String type,
  String defaultText, {
  List<String>? options,
}) {
  final existing = _fixture(ctx).manifestJson()['settings'];
  _setManifest(ctx, {
    'settings': [
      if (existing is List<Object?>) ...existing,
      {
        'key': key,
        'label': key,
        'type': type,
        'default': _settingDefault(type, defaultText),
        if (options != null)
          'options': [
            for (final o in options) {'value': o, 'label': o},
          ],
      },
    ],
  });
}

ManifestParseResult _result(ScenarioContext ctx) {
  final r = ctx['result'];
  if (r is! ManifestParseResult) {
    throw StateError('The manifest has not been validated yet');
  }
  return r;
}

PluginManifest _validManifest(ScenarioContext ctx) {
  final result = _result(ctx);
  final manifest = result.manifest;
  if (manifest == null) {
    throw StateError('Manifest is not valid: ${result.errors}');
  }
  return manifest;
}

String _describe(List<PackageError> errors) =>
    errors.isEmpty ? 'no errors' : errors.join('; ');

void _expectError(
  ScenarioContext ctx,
  String code, {
  String? field,
  String? naming,
  String? detailContains,
}) {
  final errors = _result(ctx).errors;
  final found = errors.any(
    (e) =>
        e.codeName == code &&
        (field == null || e.field == field) &&
        (naming == null || e.value == naming || e.field == naming) &&
        (detailContains == null || e.detail.contains(detailContains)),
  );
  if (!found) {
    throw StateError(
      'Expected error $code'
      '${field == null ? '' : ' for field $field'}'
      '${naming == null ? '' : ' naming $naming'}'
      '${detailContains == null ? '' : ' mentioning "$detailContains"'}'
      ' but got ${_describe(errors)}',
    );
  }
}

void _expect(bool ok, String message) {
  if (!ok) throw StateError(message);
}

// ---- API version steps (real) ----------------------------------------------

ApiVersion _apiVersion(String text) {
  final version = ApiVersion.tryParse(text);
  if (version == null) throw StateError('Not an API version: $text');
  return version;
}

/// Asserts the checked plugin is incompatible with [code] and that its message
/// contains [phrase] (lower case), which says who must update.
void _expectIncompatible(ScenarioContext ctx, String code, String phrase) {
  final result = ctx['compatibility'];
  if (result is! ApiCompatibilityResult) {
    throw StateError('Compatibility has not been checked');
  }
  if (result is! ApiIncompatible) {
    throw StateError('Expected $code but the plugin is compatible');
  }
  final error = result.error;
  _expect(error.codeName == code, 'Expected $code but got ${error.codeName}');
  _expect(
    error.message.toLowerCase().contains(phrase),
    'Message lacks "$phrase": ${error.message}',
  );
}

void _registerApiVersionSteps(StepRegistry registry) {
  registry
    ..define('the host supports API {string}', (ctx, args) {
      final v = _apiVersion(args[0]! as String);
      ctx['host'] = HostApiSupport(major: v.major, minor: v.minor);
    })
    ..define('the host supports only API major {string}', (ctx, args) {
      final major = int.parse(args[0]! as String);
      ctx['host'] = HostApiSupport(major: major, minor: 0);
    })
    ..define('a plugin declares apiVersion {string}', (ctx, args) {
      ctx['declared'] = _apiVersion(args[0]! as String);
    })
    ..define('compatibility is checked', (ctx, args) {
      final host = ctx['host'];
      final declared = ctx['declared'];
      if (host is! HostApiSupport) {
        throw StateError('No host API support set by a Given step');
      }
      if (declared is! ApiVersion) {
        throw StateError('No plugin apiVersion set by a Given step');
      }
      ctx['compatibility'] = checkApiCompatibility(declared, host: host);
    })
    ..define('the plugin is compatible and receives API {string} behaviour', (
      ctx,
      args,
    ) {
      final expected = _apiVersion(args[0]! as String);
      final result = ctx['compatibility'];
      _expect(
        result is ApiCompatible && result.version == expected,
        'Expected compatible with API $expected but got $result',
      );
    })
    ..define(
      'the check fails with error {string} stating that an app update is '
      'required',
      (ctx, args) =>
          _expectIncompatible(ctx, args[0]! as String, 'update the app'),
    )
    ..define(
      'the check fails with error {string} stating that a plugin update is '
      'required',
      (ctx, args) => _expectIncompatible(
        ctx,
        args[0]! as String,
        'ask its author for an update',
      ),
    );
}

void _registerManifestSteps(StepRegistry registry) {
  registry
    ..define('a valid manifest', (ctx, args) {
      ctx['fixture'] = PluginPackageFixture.valid();
    })
    ..define('a manifest with fields:', (ctx, args) {
      var fixture = PluginPackageFixture.valid();
      final rows = ctx.table ?? const <List<String>>[];
      for (final row in rows.skip(1)) {
        fixture = fixture.withManifest({row[0]: _fieldValue(row[0], row[1])});
      }
      ctx['fixture'] = fixture;
    })
    ..define('the manifest sets {string} to {string}', (ctx, args) {
      final field = args[0]! as String;
      _setManifest(ctx, {field: _fieldValue(field, args[1]! as String)});
    })
    ..define('the manifest omits {string}', (ctx, args) {
      _setManifest(ctx, {args[0]! as String: null});
    })
    ..define('the manifest declares capabilities {string}', (ctx, args) {
      _setManifest(ctx, {'capabilities': _csv(args[0]! as String)});
    })
    ..define('the manifest declares secure storage {string}', (ctx, args) {
      _setPermissions(ctx, {'secureStorage': args[0] == 'true'});
    })
    ..define('the manifest declares network permissions {string}', (ctx, args) {
      _setPermissions(ctx, {'network': _csv(args[0]! as String)});
    })
    ..define('the manifest declares sign-in domains {string}', (ctx, args) {
      _setPermissions(ctx, {'signIn': _csv(args[0]! as String)});
    })
    ..define('the manifest declares no sign-in domains', (ctx, args) {
      _setPermissions(ctx, {'signIn': null});
    })
    ..define(
      'the manifest declares a setting {string} of type {string} with '
      'default {string}',
      (ctx, args) => _addSetting(
        ctx,
        args[0]! as String,
        args[1]! as String,
        args[2]! as String,
      ),
    )
    ..define(
      'the manifest declares a setting {string} of type {string} with '
      'default {string} and options {string}',
      (ctx, args) => _addSetting(
        ctx,
        args[0]! as String,
        args[1]! as String,
        args[2]! as String,
        options: _csv(args[3]! as String),
      ),
    )
    ..define('the manifest is validated', (ctx, args) {
      ctx['result'] = validateManifest(_fixture(ctx).manifestJson());
    })
    ..define('validation passes', (ctx, args) {
      final result = _result(ctx);
      _expect(
        result.manifest != null && result.errors.isEmpty,
        'Expected a valid manifest but got ${_describe(result.errors)}',
      );
    })
    ..define('the plugin\'s allowlist records {string}', (ctx, args) {
      final expected = _csv(args[0]! as String);
      final recorded = DomainAllowlist.fromManifest(_validManifest(ctx))
          .patterns;
      _expect(
        recorded.join(',') == expected.join(','),
        'Expected allowlist $expected but recorded $recorded',
      );
    })
    ..define('validation fails with error {string}', (ctx, args) {
      _expectError(ctx, args[0]! as String);
    })
    ..define('validation fails with error {string} for field {string}', (
      ctx,
      args,
    ) {
      _expectError(ctx, args[0]! as String, field: args[1]! as String);
    })
    ..define('validation fails with error {string} naming {string}', (
      ctx,
      args,
    ) {
      _expectError(ctx, args[0]! as String, naming: args[1]! as String);
    })
    ..define('validation fails with error {string} explaining that credentials '
        'must use sign-in', (ctx, args) {
      _expectError(
        ctx,
        args[0]! as String,
        detailContains: 'credentials must use sign-in',
      );
    })
    ..define('the validation result lists error {string} for field {string}', (
      ctx,
      args,
    ) {
      _expectError(ctx, args[0]! as String, field: args[1]! as String);
    })
    ..define('the setting {string} is available to the settings screen', (
      ctx,
      args,
    ) {
      final key = args[0]! as String;
      _expect(
        _validManifest(ctx).settings.any((s) => s.key == key),
        'Setting $key is not in the settings schema',
      );
    })
    ..define('the plugin is recorded with capabilities {string}', (ctx, args) {
      final recorded = [
        for (final c in _validManifest(ctx).capabilities) c.wireName,
      ];
      final expected = _csv(args[0]! as String);
      _expect(
        recorded.length == expected.length &&
            recorded.toSet().containsAll(expected),
        'Recorded $recorded, expected $expected',
      );
    })
    ..define(
      'the plugin is recorded as able to search for and provide ebook files '
      'as well as audiobooks',
      (ctx, args) {
        final caps = _validManifest(ctx).capabilities;
        _expect(
          caps.contains(PluginCapability.texts) &&
              caps.contains(PluginCapability.search),
          'Capabilities $caps lack texts and search',
        );
      },
    )
    ..define(
      'the plugin is never asked for audiobook search results or downloads',
      (ctx, args) {
        final caps = _validManifest(ctx).capabilities;
        _expect(
          !caps.contains(PluginCapability.search) &&
              !caps.contains(PluginCapability.source),
          'Capabilities $caps include search or source',
        );
      },
    )
    ..define('the plugin is never asked for search results', (ctx, args) {
      final caps = _validManifest(ctx).capabilities;
      _expect(
        !caps.contains(PluginCapability.search),
        'Capabilities $caps include search',
      );
    })
    ..define('the permission summary lists no secure storage access', (
      ctx,
      args,
    ) {
      _expect(
        !_validManifest(ctx).permissions.secureStorage,
        'The manifest declares secure storage access',
      );
    });
}

/// A manifest that passes structural parsing, for steps that alter one entry.
const _strictReaderManifest = <String, Object?>{
  'id': 'org.example.catalog',
  'name': 'Example',
  'version': '1.0.0',
  'author': {'name': 'Example'},
  'description': 'An example plugin.',
  'apiVersion': '1.0',
  'capabilities': ['search'],
  'permissions': {
    'network': ['example.org'],
    'secureStorage': false,
  },
  'bundle': {
    'file': 'plugin.js',
    'sha256':
        '0000000000000000000000000000000000000000000000000000000000000000',
  },
};

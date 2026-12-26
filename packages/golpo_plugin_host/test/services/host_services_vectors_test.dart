/// Runs the shared host-service vectors
/// (`tools/plugin-fixtures/vectors/host-services.json`, task REF-113)
/// through the app's real code: the grant table
/// ([HostApiSurface.current]), [PluginStorageService] on an in-memory
/// library database, [PluginSecureStorageService] on an
/// [InMemorySecureKeyValueStore], [PluginSettingsService] and
/// [PluginCryptoService], each reached
/// through a [HostServiceRouter] with the arguments decoded from JSON as the
/// runtime decodes a host request.
///
/// The plugin SDK's mock host runs the same cases
/// (`packages/plugin_sdk/test/mock-permissions.test.ts`). The vectors are
/// the contract: a disagreement is a spec change, not a test to adjust (see
/// the README next to the vectors).
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/vectors.dart';
import 'package:test/test.dart';

Map<String, Object?> _load() {
  var dir = Directory.current.absolute;
  while (true) {
    final file = File(
      '${dir.path}/tools/plugin-fixtures/vectors/'
      'host-services.json',
    );
    if (file.existsSync()) {
      return jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('tools/plugin-fixtures/vectors not found');
    }
    dir = parent;
  }
}

List<Map<String, Object?>> _section(Map<String, Object?> doc, String name) =>
    (doc[name]! as List<Object?>).cast<Map<String, Object?>>();

/// Migration context running the feature's steps on a plain database.
final class _Ctx implements MigrationContext {
  _Ctx(this.db);
  final LibraryDatabase db;

  @override
  Future<void> execute(String sql, [List<Object?> parameters = const []]) =>
      db.customStatement(sql, parameters);

  @override
  Future<List<Map<String, Object?>>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]) async => [for (final r in await db.customSelect(sql).get()) r.data];
}

/// Expands the README's `{"$repeat": unit, "count": n}` strings.
Object? _expand(Object? v) => switch (v) {
  {r'$repeat': final String unit, 'count': final int count} => unit * count,
  final List<Object?> l => [for (final e in l) _expand(e)],
  final Map<String, Object?> m => {
    for (final e in m.entries) e.key: _expand(e.value),
  },
  _ => v,
};

/// The step's arguments as the runtime has them: decoded from JSON text.
List<Object?> _args(Map<String, Object?> step) {
  final text = step['argsJson'] as String? ?? jsonEncode(_expand(step['args']));
  return (jsonDecode(text) as List<Object?>).toList();
}

typedef _Outcome = ({bool ok, Object? result, HostCallError? error});

Future<_Outcome> _dispatch(
  HostDispatcher router,
  String pluginId,
  String member,
  List<Object?> args,
) async {
  try {
    final result = await router.dispatch(
      HostRequest(
        pluginId: pluginId,
        callId: 1,
        entryPoint: 'search',
        requestId: 1,
        member: member,
        args: List.unmodifiable(args),
        cancellation: HostCallCancellation(),
      ),
    );
    // What reaches the plugin: the result as JSON.
    return (ok: true, result: jsonDecode(jsonEncode(result)), error: null);
  } on HostCallError catch (e) {
    return (ok: false, result: null, error: e);
  }
}

void _expectOutcome(_Outcome got, Map<String, Object?> expected, String at) {
  if (expected['ok'] == true) {
    expect(got.ok, isTrue, reason: '$at: expected success, got ${got.error}');
    if (expected.containsKey('length')) {
      expect((got.result! as List).length, expected['length'], reason: at);
    } else if (expected['byteLength'] case final int length) {
      // Random bytes: canonical standard base64 of exactly that many.
      final text = got.result;
      expect(text, isA<String>(), reason: at);
      final bytes = base64.decode(text! as String);
      expect(base64.encode(bytes), text, reason: '$at: canonical base64');
      expect(bytes, hasLength(length), reason: at);
    } else {
      final want = expected['result'];
      expect(got.result, want, reason: at);
      if (want is Map) {
        expect(
          (got.result! as Map).keys.toList(),
          want.keys.toList(),
          reason: '$at: member order',
        );
      }
    }
  } else {
    expect(got.ok, isFalse, reason: '$at: expected a refusal');
    final e = got.error!;
    expect(
      {
        'code': e.code,
        'reason': e.reason,
        'retryAfterSeconds': e.retryAfterSeconds,
      },
      {
        'code': expected['code'],
        'reason': expected['reason'],
        'retryAfterSeconds': expected['retryAfterSeconds'],
      },
      reason: at,
    );
  }
}

SettingField _setting(Map<String, Object?> json) => SettingField(
  key: json['key']! as String,
  label: json['label']! as String,
  type: SettingType.fromWireName(json['type']! as String)!,
  defaultValue: json['default'],
  options: [
    for (final o
        in (json['options'] as List<Object?>? ?? const [])
            .cast<Map<String, Object?>>())
      SettingOption(value: o['value']! as String, label: o['label']! as String),
  ],
);

void main() {
  final doc = _load();
  final world = doc['world']! as Map<String, Object?>;
  final pluginId = world['pluginId']! as String;
  final otherId = world['otherPluginId']! as String;
  String idOf(Map<String, Object?> step) =>
      step['plugin'] == 'other' ? otherId : pluginId;

  test('the header limits are the host constants', () {
    expect(doc['format'], 1);
    expect(doc['limits'], hostServicesLimits);
    expect(hostServicesLimits, {
      'pluginStorageQuotaBytes': pluginStorageQuotaBytes,
      'storageEntryOverheadBytes': storageEntryOverheadBytes,
      'maxStorageKeyChars': maxStorageKeyChars,
      'maxStorageEntries': maxStorageEntries,
      'maxPluginValueDepth': maxPluginValueDepth,
      'maxSecureStorageEntries': maxSecureStorageEntries,
      'maxSecureStorageValueBytes': maxSecureStorageValueBytes,
      'maxSecureStorageKeyChars': maxSecureStorageKeyChars,
      'secureStorageLockedRetryAfterSeconds':
          secureStorageLockedRetryAfterSeconds,
      'maxCryptoRandomBytes': maxCryptoRandomBytes,
      'maxCryptoHashInputBytes': maxCryptoHashInputBytes,
    });
  });

  group('grantCases: HostApiSurface.current.grant', () {
    for (final c in _section(doc, 'grantCases')) {
      test(c['name'], () {
        final m = c['manifest']! as Map<String, Object?>;
        final expected = c['expected']! as Map<String, Object?>;
        HostApiGrant grant() => HostApiSurface.current.grant(
          declared: ApiVersion.tryParse(m['apiVersion']! as String)!,
          capabilities: {
            for (final name in (m['capabilities']! as List).cast<String>())
              PluginCapability.fromWireName(name)!,
          },
          networkDomains: (m['network']! as List).cast<String>(),
          secureStorage: m['secureStorage']! as bool,
        );
        if (expected['ok'] == true) {
          final g = grant();
          expect(g.names, expected['members']);
          expect(g.apiVersion.toString(), expected['apiVersion']);
        } else {
          expect(grant, throwsArgumentError);
        }
      });
    }
  });

  group('storageCases: PluginStorageService', () {
    late LibraryDatabase db;
    late HostServiceRouter router;
    late PluginStorageService storage;

    setUp(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      db = LibraryDatabase(NativeDatabase.memory());
      for (final step in pluginLibraryFeature().steps) {
        await step.apply(_Ctx(db));
      }
      storage = PluginStorageService(db);
      router = HostServiceRouter()..addAll(storage.hostMembers);
    });
    tearDown(() => db.close());

    for (final c in _section(doc, 'storageCases')) {
      test(c['name'], () async {
        final steps = (c['steps']! as List).cast<Map<String, Object?>>();
        for (final (i, step) in steps.indexed) {
          final at = 'step $i';
          if (step.containsKey('usedBytes')) {
            expect(
              await storage.usedBytes(idOf(step)),
              step['usedBytes'],
              reason: at,
            );
          } else if (step['fill'] case final Map<String, Object?> fill) {
            for (var k = 0; k < (fill['count']! as int); k++) {
              final got = await _dispatch(
                router,
                pluginId,
                fill['member']! as String,
                ['${fill['keyPrefix']}$k', fill['value']],
              );
              expect(got.ok, isTrue, reason: '$at fill $k: ${got.error}');
            }
          } else {
            final got = await _dispatch(
              router,
              idOf(step),
              step['call']! as String,
              _args(step),
            );
            _expectOutcome(
              got,
              step['expected']! as Map<String, Object?>,
              '$at ${step['call']}',
            );
          }
        }
      });
    }
  });

  group('secureStorageCases: PluginSecureStorageService', () {
    for (final c in _section(doc, 'secureStorageCases')) {
      test(c['name'], () async {
        final store = InMemorySecureKeyValueStore();
        final service = PluginSecureStorageService(
          store: store,
          secrets: InMemorySecretRegistry(),
        );
        final router = HostServiceRouter()..addAll(service.handlers);
        final steps = (c['steps']! as List).cast<Map<String, Object?>>();
        for (final (i, step) in steps.indexed) {
          final at = 'step $i';
          if (step['secureStore'] case final String state) {
            store.failure = switch (state) {
              'locked' => SecureStoreFailure.locked,
              'unavailable' => SecureStoreFailure.unavailable,
              'available' => null,
              _ => throw StateError('unknown store state $state'),
            };
          } else if (step['fill'] case final Map<String, Object?> fill) {
            for (var k = 0; k < (fill['count']! as int); k++) {
              final got = await _dispatch(
                router,
                pluginId,
                fill['member']! as String,
                ['${fill['keyPrefix']}$k', fill['value']],
              );
              expect(got.ok, isTrue, reason: '$at fill $k: ${got.error}');
            }
          } else {
            final got = await _dispatch(
              router,
              idOf(step),
              step['call']! as String,
              _args(step),
            );
            _expectOutcome(
              got,
              step['expected']! as Map<String, Object?>,
              '$at ${step['call']}',
            );
          }
        }
      });
    }
  });

  group('settingsCases: PluginSettingsService', () {
    for (final c in _section(doc, 'settingsCases')) {
      test(c['name'], () async {
        final declared = [
          for (final s in (c['settings']! as List).cast<Map<String, Object?>>())
            _setting(s),
        ];
        final service = PluginSettingsService(
          store: InMemoryPluginSettingsStore({
            pluginId: c['stored']! as Map<String, Object?>,
          }),
          declarations: (id) => id == pluginId ? declared : null,
        );
        final router = HostServiceRouter()..addAll(service.hostMembers);
        final steps = (c['steps']! as List).cast<Map<String, Object?>>();
        for (final (i, step) in steps.indexed) {
          final got = await _dispatch(
            router,
            idOf(step),
            step['call']! as String,
            _args(step),
          );
          _expectOutcome(
            got,
            step['expected']! as Map<String, Object?>,
            'step $i ${step['call']}',
          );
        }
      });
    }
  });

  group('cryptoCases: PluginCryptoService', () {
    for (final c in _section(doc, 'cryptoCases')) {
      test(c['name'], () async {
        final router = HostServiceRouter()
          ..addAll(PluginCryptoService().hostMembers)
          // In the app the plugin's worker computes this one.
          ..addAll({
            'crypto.sha256': (r) async =>
                PluginCryptoService.sha256Call(r.args),
          });
        final steps = (c['steps']! as List).cast<Map<String, Object?>>();
        for (final (i, step) in steps.indexed) {
          final got = await _dispatch(
            router,
            idOf(step),
            step['call']! as String,
            _args(step),
          );
          _expectOutcome(
            got,
            step['expected']! as Map<String, Object?>,
            'step $i ${step['call']}',
          );
        }
      });
    }
  });
}

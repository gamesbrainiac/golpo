/// Step definitions for `features/plugin-host-api/preparing-detail.feature`
/// (add-librivox-debrid design D15; written by DBR-701, made real by
/// DBR-702).
///
/// Each scenario runs a real QuickJS plugin whose `getDownload` throws the
/// answers the steps name, under a real [PluginScheduler], through the real
/// [PluginGateway]. The LibriVox plugin's facts come from its shipped
/// manifest (`plugins/org.golpo.librivox/manifest.json`, with the declared
/// `apiVersion` of the step) through [GatewayPlugin.fromManifest], so the
/// provider labels are the real "TorBox", "Premiumize" and "LibriVox
/// (archive.org)". A secret setting is stored in an in-memory keychain by
/// the real [SecretSettingsStore] and registered by its `preloadSecrets`
/// before the plugin loads, as in the app. Values are TEST ONLY.
library;

import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

const _pluginId = 'org.golpo.librivox';

/// The TEST ONLY value a "user has set" secret setting holds.
const _secretValue = 'TEST-ONLY-preparing-key-7d2e41';

final class _Sink implements PluginLogSink {
  final entries = <PluginLogEntry>[];

  @override
  void add(PluginLogEntry entry) => entries.add(entry);
}

final class _PreparingWorld {
  _PreparingWorld(this.manifest);

  /// The LibriVox manifest at the scenario's declared API version.
  final PluginManifest manifest;

  /// The JS statements each `getDownload` call runs, in turn (the last one
  /// repeats).
  final List<String> answers = [];
  final List<GatewayError> failures = [];
  final sink = _Sink();
  var now = DateTime.utc(2026, 12, 25, 12);
  final registry = InMemorySecretRegistry();
  final keychain = InMemorySecureKeyValueStore();
  late final secrets = SecretSettingsStore(
    store: keychain,
    secrets: registry,
    declarations: (id) => id == _pluginId ? manifest.settings : null,
  );

  /// Calls `getDownload` once per answer through a fresh gateway.
  Future<void> callAll(int times) async {
    final dir = Directory.systemTemp.createTempSync('golpo-preparing-steps-');
    final body = StringBuffer()
      ..writeln('var calls = 0;')
      ..writeln('var answers = [');
    for (final a in answers) {
      body.writeln('  function () { $a },');
    }
    body
      ..writeln('];')
      ..writeln('async function getDownload(id) {')
      ..writeln('  var a = answers[Math.min(calls, answers.length - 1)];')
      ..writeln('  calls++;')
      ..writeln('  a();')
      ..writeln('}')
      ..writeln('async function search(q, page) { return { items: [] }; }')
      ..writeln('async function getDetails(id) { return null; }');
    final file = File('${dir.path}/plugin.js')
      ..writeAsStringSync(body.toString());
    final scheduler = PluginScheduler(
      logSink: sink,
      secrets: registry,
      beforeLoad: secrets.preloadSecrets,
    );
    try {
      await scheduler.register(
        PluginBundle(
          pluginId: _pluginId,
          capabilities: const {
            PluginCapability.search,
            PluginCapability.source,
          },
          bundlePath: file.path,
          sha256: hexOf(
            const DartSha256().hashSync(file.readAsBytesSync()).bytes,
          ),
          apiVersion: manifest.apiVersion,
          networkDomains: const ['archive.org'],
        ),
      );
      final gateway = PluginGateway(
        scheduler: scheduler,
        plugins: GatewayPluginTable()
          ..put(GatewayPlugin.fromManifest(manifest)),
        logSink: sink,
        secrets: registry,
        now: () => now,
      );
      for (var i = 0; i < times; i++) {
        // Each poll comes after the plugin's retry time, as the preparing
        // wait makes it (a `rate-limited` answer shuts the entry point).
        now = now.add(const Duration(minutes: 1));
        final r = await gateway.getDownload(_pluginId, 'item-$i');
        final error = r.errorOrNull;
        expect(error, isNotNull, reason: '$r');
        failures.add(error!);
      }
    } finally {
      await scheduler.dispose();
      dir.deleteSync(recursive: true);
    }
  }

  GatewayError get only {
    expect(failures, hasLength(1));
    return failures.single;
  }
}

/// The repository root (the directory holding `plugins/`).
Directory _repoRoot() {
  var dir = Directory.current.absolute;
  while (!File('${dir.path}/plugins/org.golpo.librivox/manifest.json')
      .existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) throw StateError('repository root not found');
    dir = parent;
  }
  return dir;
}

PluginManifest _librivox(String apiVersion) {
  final json = jsonDecode(
    File('${_repoRoot().path}/plugins/org.golpo.librivox/manifest.json')
        .readAsStringSync(),
  ) as Map<String, Object?>;
  json['apiVersion'] = apiVersion;
  final parsed = parseManifestJson(json);
  if (parsed is! ManifestParsed) throw StateError('$parsed');
  return parsed.manifest;
}

_PreparingWorld _world(ScenarioContext ctx) {
  final world = ctx['preparing.world'];
  if (world is _PreparingWorld) return world;
  throw StateError('no plugin was set up for this scenario');
}

_PreparingWorld _start(ScenarioContext ctx, String apiVersion) {
  final world = _PreparingWorld(_librivox(apiVersion));
  ctx['preparing.world'] = world;
  return world;
}

/// A JS string literal of [s].
String _js(String s) => jsonEncode(s);

/// The statement that throws [code] with [retry] (or none) and [preparing]
/// (a JS object expression, or none).
String _throw(String code, {int? retry, String? preparing}) {
  final options = [
    if (retry != null) 'retryAfterSeconds: $retry',
    if (preparing != null) 'preparing: $preparing',
  ].join(', ');
  return 'throw host.PluginError(${_js(code)}, "Preparing", { $options });';
}

const _fullDetail = '{ provider: "TorBox", progress: 0.42, stage: "fetching" }';

/// Registers the preparing-detail steps.
void registerPreparingDetailSteps(StepRegistry registry) {
  registry
    ..define(
      'a plugin declaring apiVersion {string} whose getDownload rejects with '
      '{string}, retryAfterSeconds {int} and a preparing detail',
      (ctx, args) {
        _start(ctx, args[0] as String).answers.add(
          _throw(
            args[1] as String,
            retry: args[2] as int,
            preparing: _fullDetail,
          ),
        );
      },
    )
    ..define(
      'the host calls getDownload through the gateway',
      (ctx, args) => _world(ctx).callAll(1),
    )
    ..define('the host calls getDownload through the gateway for each', (
      ctx,
      args,
    ) {
      final world = _world(ctx);
      return world.callAll(world.answers.length);
    })
    ..define('the failure is {string} with retryAfterSeconds {int}', (
      ctx,
      args,
    ) {
      final e = _world(ctx).only;
      expect(e.code.wireName, args[0]);
      expect(e.retryAfterSeconds, args[1]);
    })
    ..define('the failure carries no preparing detail', (ctx, args) {
      expect(_world(ctx).only.preparing, isNull);
    })
    ..define(
      'the LibriVox plugin declares apiVersion {string} and its {string} '
      'setting has an option labelled {string}',
      (ctx, args) {
        final world = _start(ctx, args[0] as String);
        final setting = world.manifest.settings.singleWhere(
          (s) => s.key == args[1],
        );
        expect(setting.type, SettingType.enumeration);
        expect(setting.options.map((o) => o.label), contains(args[2]));
      },
    )
    ..define(
      'its getDownload rejects with {string}, retryAfterSeconds {int} and '
      'preparing provider {string}, progress {double} and stage {string}',
      (ctx, args) {
        _world(ctx).answers.add(
          _throw(
            args[0] as String,
            retry: args[1] as int,
            preparing:
                '{ provider: ${_js(args[2] as String)}, '
                'progress: ${args[3]}, stage: ${_js(args[4] as String)} }',
          ),
        );
      },
    )
    ..define(
      "the failure's preparing detail is provider {string}, progress {double} "
      'and stage {string}',
      (ctx, args) {
        expect(
          _world(ctx).only.preparing,
          PreparingDetail(
            provider: args[0] as String,
            progress: args[1] as double,
            stage: PreparingStage.fromWireName(args[2]),
          ),
        );
      },
    )
    ..define(
      "the failure's preparing detail has no provider, progress {double} and "
      'stage {string}',
      (ctx, args) {
        expect(
          _world(ctx).only.preparing,
          PreparingDetail(
            progress: args[0] as double,
            stage: PreparingStage.fromWireName(args[1]),
          ),
        );
      },
    )
    ..define(
      'its getDownload rejects with a preparing provider of {string} followed '
      'by U+202E and more text',
      (ctx, args) {
        _world(ctx).answers.add(
          _throw(
            'rate-limited',
            retry: 30,
            preparing:
                '{ provider: ${_js('${args[0]}\u202Ednuos ecnis')}, '
                'progress: 0.42, stage: "fetching" }',
          ),
        );
      },
    )
    ..define("the failure's preparing detail has no provider", (ctx, args) {
      final e = _world(ctx).only;
      expect(e.code, GatewayErrorCode.rateLimited);
      expect(e.preparing?.provider, isNull);
    })
    ..define(
      'the LibriVox plugin declares apiVersion {string} and the user has set '
      '{string}',
      (ctx, args) async {
        final world = _start(ctx, args[0] as String);
        await world.secrets.write(_pluginId, args[1] as String, _secretValue);
        ctx['preparing.secretKey'] = args[1];
      },
    )
    ..define(
      'its getDownload rejects with a preparing provider that contains the '
      'value of {string}',
      (ctx, args) {
        expect(ctx['preparing.secretKey'], args[0]);
        _world(ctx).answers.add(
          _throw(
            'rate-limited',
            retry: 30,
            preparing:
                '{ provider: ${_js('TorBox $_secretValue')}, stage: "queued" }',
          ),
        );
      },
    )
    ..define('the value of {string} is in no log entry of the plugin', (
      ctx,
      args,
    ) async {
      final world = _world(ctx);
      expect(ctx['preparing.secretKey'], args[0]);
      expect(
        await world.secrets.read(_pluginId, args[0] as String),
        _secretValue,
      );
      for (final e in world.sink.entries) {
        expect(e.message, isNot(contains(_secretValue)));
        expect('${e.fields}', isNot(contains(_secretValue)));
      }
      for (final f in world.failures) {
        expect(f.message ?? '', isNot(contains(_secretValue)));
        expect(f.toString(), isNot(contains(_secretValue)));
      }
    })
    ..define(
      'its getDownload rejects with preparing progress values 1.5, -0.1 and '
      'NaN in turn',
      (ctx, args) {
        final world = _world(ctx);
        for (final p in ['1.5', '-0.1', 'NaN']) {
          world.answers.add(
            _throw(
              'rate-limited',
              retry: 30,
              preparing: '{ provider: "TorBox", progress: $p }',
            ),
          );
        }
      },
    )
    ..define("no failure's preparing detail has a progress", (ctx, args) {
      final failures = _world(ctx).failures;
      expect(failures, hasLength(3));
      for (final f in failures) {
        expect(f.code, GatewayErrorCode.rateLimited);
        expect(f.preparing?.progress, isNull);
        expect(f.preparing?.provider, 'TorBox', reason: 'the rest is kept');
      }
    })
    ..define(
      'its getDownload rejects with {string}, retryAfterSeconds {int} and '
      'preparing stage {string}',
      (ctx, args) {
        _world(ctx).answers.add(
          _throw(
            args[0] as String,
            retry: args[1] as int,
            preparing:
                '{ provider: "TorBox", stage: ${_js(args[2] as String)} }',
          ),
        );
      },
    )
    ..define("the failure's preparing detail has no stage", (ctx, args) {
      final e = _world(ctx).only;
      expect(e.preparing?.stage, isNull);
      expect(e.preparing?.provider, 'TorBox', reason: 'the rest is kept');
    })
    ..define(
      'its getDownload rejects with {string} and a preparing detail, and then '
      'with {string} without retryAfterSeconds and a preparing detail',
      (ctx, args) {
        _world(ctx).answers
          ..add(_throw(args[0] as String, preparing: _fullDetail))
          ..add(_throw(args[1] as String, preparing: _fullDetail));
      },
    )
    ..define('no failure carries a preparing detail', (ctx, args) {
      final failures = _world(ctx).failures;
      expect(failures, hasLength(2));
      for (final f in failures) {
        expect(f.preparing, isNull, reason: '$f');
      }
    });
}

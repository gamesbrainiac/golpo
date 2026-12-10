/// Steps of the settings scenarios (task PLG-308; plugin-host-api spec,
/// "Settings and logging services"), run against a real
/// `PluginSettingsService` called through a `HostServiceRouter` exactly as
/// the runtime does, with an in-memory settings store.
///
/// "it receives {string}" and "it receives undefined" are generic: they read
/// the scenario's `result` and `call.error`, so other host services can
/// reuse them. "undefined" is checked as null, the only wire form a host
/// result has.
library;

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

/// The plugin of steps that say "the plugin".
const _thePlugin = 'org.example.settings';

final class _SettingsWorld {
  final InMemoryPluginSettingsStore store = InMemoryPluginSettingsStore();
  final Map<String, List<SettingField>> declared = {};

  late final HostServiceRouter router = HostServiceRouter()
    ..addAll(
      PluginSettingsService(
        store: store,
        declarations: (id) => declared[id],
      ).hostMembers,
    );

  Future<Object?> call(String plugin, String member, List<Object?> args) =>
      router.dispatch(
        HostRequest(
          pluginId: plugin,
          callId: 1,
          entryPoint: 'search',
          requestId: 1,
          member: member,
          args: List.unmodifiable(args),
          cancellation: HostCallCancellation(),
        ),
      );
}

_SettingsWorld _world(ScenarioContext ctx) {
  final existing = ctx['settings.world'];
  if (existing is _SettingsWorld) return existing;
  final world = _SettingsWorld();
  ctx['settings.world'] = world;
  return world;
}

/// Runs [body], keeping a host error as the scenario's `call.error`.
Future<void> _attempt(
  ScenarioContext ctx,
  Future<Object?> Function() body,
) async {
  ctx['call.error'] = null;
  try {
    ctx['result'] = await body();
  } on HostCallError catch (e) {
    ctx['call.error'] = e;
  }
}

/// Registers the settings steps.
void registerSettingsLogSteps(StepRegistry registry) {
  registry
    ..define(
      'a plugin that declares the setting {string} with the default {string}',
      (ctx, args) {
        final w = _world(ctx);
        (w.declared[_thePlugin] ??= []).add(
          SettingField(
            key: args[0]! as String,
            label: args[0]! as String,
            type: SettingType.string,
            defaultValue: args[1],
          ),
        );
      },
    )
    ..define('the user has never changed {string}', (ctx, args) async {
      final w = _world(ctx);
      expect(
        (await w.store.valuesFor(_thePlugin)).containsKey(args[0]),
        isFalse,
        reason: 'the user has a stored value for ${args[0]}',
      );
    })
    ..define('the plugin reads the setting {string}', (ctx, args) async {
      final w = _world(ctx);
      await _attempt(ctx, () => w.call(_thePlugin, 'settings.get', [args[0]]));
    })
    ..define('it receives {string}', (ctx, args) {
      final error = ctx['call.error'];
      expect(error, isNull, reason: 'the call failed: $error');
      expect(ctx['result'], args[0]);
    })
    ..define('it receives undefined', (ctx, args) {
      final error = ctx['call.error'];
      expect(error, isNull, reason: 'the call failed: $error');
      expect(ctx['result'], isNull);
    });
}

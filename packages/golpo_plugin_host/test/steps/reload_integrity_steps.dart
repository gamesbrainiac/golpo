/// Steps of "Bundle tampered on device after install" (plugin-package spec,
/// task PLG-205): a stored bundle is re-hashed by the plugin runtime on every
/// load, through a real worker isolate and the real QuickJS runtime.
library;

import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

const _bundleSource = '''
async function search(query) { return { items: [] }; }
async function getDetails(id) { return { id: id }; }
''';

PluginBundle _installed(ScenarioContext ctx) {
  final b = ctx['installedBundle'];
  if (b is! PluginBundle) {
    throw StateError('No installed plugin: start with "an installed plugin"');
  }
  return b;
}

PluginDamaged _damaged(ScenarioContext ctx) {
  final error = ctx['loadError'];
  if (error is! PluginDamaged) {
    throw StateError('Expected the load to fail as damaged, got $error');
  }
  return error;
}

void registerReloadIntegritySteps(StepRegistry registry) {
  registry
    ..define('an installed plugin', (ctx, args) {
      // The stored bundle and the hash recorded when it was verified.
      final dir = Directory.systemTemp.createTempSync('golpo-installed-');
      final file = File('${dir.path}/plugin.js')
        ..writeAsStringSync(_bundleSource);
      ctx['installedDir'] = dir;
      ctx['installedBundle'] = PluginBundle(
        pluginId: 'org.example.installed',
        capabilities: const {PluginCapability.search},
        bundlePath: file.path,
        sha256: hexOf(
          const DartSha256().hashSync(file.readAsBytesSync()).bytes,
        ),
      );
    })
    ..define('its stored bundle file is modified', (ctx, args) {
      final file = File(_installed(ctx).bundlePath);
      final bytes = file.readAsBytesSync();
      bytes[bytes.length ~/ 2] ^= 0x01;
      file.writeAsBytesSync(bytes);
    })
    ..define('the plugin is next loaded', (ctx, args) async {
      final runtime = PluginRuntime(
        _installed(ctx),
        signInFlavour: SignInFlavour.open,
      );
      try {
        await runtime.load();
        ctx['loadError'] = null;
      } on PluginRuntimeException catch (e) {
        ctx['loadError'] = e;
      }
      ctx['stateAfterLoad'] = runtime.state;
      await runtime.dispose();
      final dir = ctx['installedDir'];
      if (dir is Directory) dir.deleteSync(recursive: true);
    })
    ..define('the host refuses to load it', (ctx, args) {
      final damaged = _damaged(ctx);
      if (damaged.error.code != PackageErrorCode.packageHashMismatch) {
        throw StateError('Expected package.hash-mismatch, got $damaged');
      }
      if (ctx['stateAfterLoad'] != PluginRuntimeState.unloaded) {
        throw StateError('The runtime is ${ctx['stateAfterLoad']}');
      }
    })
    ..define('the plugin is marked as {string}', (ctx, args) {
      final status = _damaged(ctx).status;
      if (status != args[0]) {
        throw StateError('The plugin is marked as "$status"');
      }
    })
    ..define('reinstall is offered', (ctx, args) {
      if (!_damaged(ctx).offersReinstall) {
        throw StateError('Reinstall is not offered');
      }
    });
}

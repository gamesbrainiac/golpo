// The plugins of the journey `plugin-isolation`: one that runs away on demand
// and a well-behaved one, as real `.golpo` packages.
library;

import 'dart:convert';

import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../../test/support/plugin_package.dart';
import 'plugin_world.dart';

/// What the runaway plugin does when it is asked to search for the name of
/// one of these.
enum Runaway {
  /// `while (true) {}`.
  loop,

  /// Allocates without bound.
  memory,

  /// Keeps as many host calls in the air as the host allows, and logs.
  hostCalls,

  /// The same with the host call that costs the host the most work: hashing
  /// the largest input it takes.
  hashing,
}

const _runaway = '''
function forever(oneCall) {
  function again() { return oneCall().then(again, again); }
  var all = [];
  for (var i = 0; i < 60; i++) all.push(again());
  return Promise.all(all);
}
function search(query) {
  switch (query.text) {
    case 'loop': while (true) {}
    case 'memory': { var hoard = []; while (true) hoard.push('x'.repeat(65536) + hoard.length); }
    case 'hostCalls': {
      var n = 0;
      return forever(function () {
        n++;
        host.log.info('flood ' + n);
        return host.storage.set('key' + (n % 50), { n: n, pad: 'p'.repeat(1000) });
      });
    }
    case 'hashing': {
      var big = 'h'.repeat(60000);
      return forever(function () { return host.crypto.sha256(big); });
    }
  }
  return { items: [] };
}
function getDetails(id) { return { id: id, title: 'none' }; }
''';

const _neighbour = '''
function search(query) { return { items: [{ id: 'n1', title: 'Answer to ' + query.text, authors: ['Nobody'], availability: 'free' }] }; }
function getDetails(id) { return { id: id, title: 'none' }; }
''';

/// Copies of the runaway plugin, so that one runaway can be repeated without
/// reaching the app's pause after repeated faults.
final runawayIds = [for (var i = 1; i <= 14; i++) 'org.example.runaway$i'];
const wedgedId = 'org.example.wedged';
const pausedId = 'org.example.paused';
const neighbourId = 'org.example.neighbour';

/// The runaway plugin under many ids (faults are counted per plugin) and the
/// neighbour, which answers "Answer to (query)" at once.
Future<JourneyPlugins> isolationPlugins() async {
  final signer = await TestSigningKey.fromLabel('plugin-isolation journey');
  Future<BundledPluginPackage> package(
    String id,
    String name,
    String source,
  ) async {
    const version = '1.0.0';
    final archive = buildZip(
      await signedPackageEntries(
        signer,
        bundle: utf8.encode(source),
        withIcon: false,
        overrides: {'id': id, 'name': name, 'version': version},
      ),
    );
    return BundledPluginPackage(
      id: id,
      version: version,
      open: () => Stream.value(archive),
    );
  }

  return JourneyPlugins(
    [
      for (final id in runawayIds) await package(id, 'Runaway', _runaway),
      await package(wedgedId, 'Wedged', _runaway),
      await package(pausedId, 'Paused', _runaway),
      await package(neighbourId, 'Good neighbour', _neighbour),
    ],
    FirstPartyKeys.of([signer.key]),
    await signRevocationList({
      'type': 'golpo-revocation-list',
      'version': 1,
      'sequence': 1,
      'packages': <Object?>[],
      'keys': <Object?>[],
      'plugins': <Object?>[],
    }, signer),
  );
}

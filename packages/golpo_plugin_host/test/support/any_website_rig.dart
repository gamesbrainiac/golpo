/// A running [PluginHost] with plugins that list only `api.example.org`, over
/// the hermetic HTTPS world, for the user's choice of any website
/// (allow-any-host design D12). Every key is a TEST ONLY key.
library;

import 'dart:convert';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart' show pinnedLabel, unknownLabel;
import 'package:test/test.dart';

import 'host_world.dart';
import 'https_harness.dart';
import 'package_signer.dart';
import 'zip_builder.dart';

/// The one website the rig's plugins list.
const listedHost = 'api.example.org';

/// A website nobody listed.
const unlistedHost = 'x7.cdn-of-the-day.net';

/// The plugin's code: a search fetches the address it is given and keeps the
/// answer or the reason of the refusal.
const _code = '''
async function search(q, page) {
  let seen;
  try {
    seen = String((await host.fetch(q.text)).status);
  } catch (e) {
    seen = String(e.reason);
  }
  await host.storage.set('seen', seen);
  return { items: [] };
}
async function getDetails(id) { return null; }
''';

final class AnyWebsiteRig {
  AnyWebsiteRig._(this.world, this.https, this.author, this.otherAuthor);

  static Future<AnyWebsiteRig> start() async {
    final world = await HostWorld.create();
    final https = await HttpsHarness.start();
    // The client gets exactly the list the host made.
    world
      ..httpClientFor = ((allowlist) => https.client(allowlist.patterns))
      ..storageRoot = FixedStorageRoot(world.tmp.resolveSymbolicLinksSync());
    addTearDown(() async {
      await world.close();
      await https.close();
    });
    final rig = AnyWebsiteRig._(
      world,
      https,
      await TestSigningKey.fromLabel(pinnedLabel),
      await TestSigningKey.fromLabel(unknownLabel),
    );
    expect(await world.launch(), isA<PluginHostReady>());
    return rig;
  }

  final HostWorld world;
  final HttpsHarness https;

  /// The key that signs the plugins, and one of somebody else.
  final TestSigningKey author;
  final TestSigningKey otherAuthor;

  /// What the user was last asked to accept.
  ConsentRequest? lastRequest;

  PluginHost get host => world.ready;

  /// Installs or updates [id], signed by [by] (unsigned when null). When [by]
  /// is another key than before, [rotatedFrom] is the one that names it.
  Future<InstallOutcome> install(
    String id, {
    required TestSigningKey? by,
    String version = '1.0.0',
    List<String> network = const [listedHost],
    TestSigningKey? rotatedFrom,
  }) async {
    final package = PackageBytesSource(
      buildZip(
        await signedPackageEntries(
          by,
          bundle: utf8.encode('$_code// $version\n'),
          overrides: {
            'id': id,
            'version': version,
            'apiVersion': '1.3',
            'capabilities': ['search'],
            'permissions': {'network': network, 'secureStorage': false},
          },
        ),
      ),
      name: '$id.golpo',
    );
    return host.install(
      rotatedFrom == null
          ? package
          : WithRotationStatements(package, [
              await _rotation(rotatedFrom, to: by!.keyId, pluginId: id),
            ]),
      consent: (request) async {
        lastRequest = request;
        return ConsentDecision.accept;
      },
    );
  }

  Future<List<int>> _rotation(
    TestSigningKey from, {
    required String to,
    required String pluginId,
  }) async {
    final body = RotationStatement.body(
      pluginId: pluginId,
      fromKeyId: from.keyId,
      toKeyId: to,
      sequence: 1,
    );
    return RotationStatement.encode(
      body,
      await from.signBytes(RotationStatement.messageToSign(body)),
    );
  }

  /// The user turns the switch on or off.
  Future<void> allow(String id, {bool allowed = true}) async => expect(
    await host.state.setAnyWebsite(id, allowed: allowed),
    isTrue,
    reason: 'the choice was not recorded',
  );

  /// One `host.fetch` of [id] through the host's own dispatcher: the answer,
  /// or the [HostCallError].
  Future<Object?> fetch(String id, String url) async {
    try {
      return await host.services.dispatch(
        HostRequest(
          pluginId: id,
          callId: 1,
          entryPoint: 'search',
          requestId: 1,
          member: 'fetch',
          args: [url],
          cancellation: HostCallCancellation(),
        ),
      );
    } on HostCallError catch (e) {
      return e;
    }
  }

  /// What the running plugin [id] sees when its own code fetches [url]: the
  /// status, or the reason of the refusal.
  Future<String> seenByPlugin(String id, String url) async {
    final result = await host.gateway.search(id, PluginSearchQuery(text: url));
    expect(result, isA<GatewaySuccess<PluginSearchPage>>(), reason: '$result');
    final row = await world.db
        .customSelect(
          "SELECT value FROM plugin_kv WHERE plugin_id = '$id' "
          "AND key = 'seen'",
        )
        .getSingle();
    return jsonDecode(row.read<String>('value')) as String;
  }

  /// The list in force for [id] everywhere a list is asked for; the places
  /// must agree.
  Future<List<String>> allowed(String id) async {
    final record = (await host.installed.byId(id))!.allowlist.patterns;
    expect(host.state.allowlistOf(id)!.patterns, record);
    expect(host.gateway.plugins.plugin(id)!.allowlist.patterns, record);
    return record;
  }
}

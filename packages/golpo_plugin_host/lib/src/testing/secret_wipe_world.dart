/// TEST SUPPORT ONLY (`package:golpo_plugin_host/testing.dart`).
///
/// A real [PluginHost] on a scratch device (add-librivox-debrid task 3.5):
/// the proof that removing a plugin, or updating it so it no longer declares
/// a secret setting, deletes the listener's key from the keychain through the
/// host's own wiring (`PluginHost.remove`, `PluginHost.install`), not through
/// a hand-built remover or updater.
///
/// The plugin is an unsigned package built here (a stored zip, hashes from
/// `package:cryptography`), installed with an accepting consent hook. The
/// keychain is the in-memory fake of [HostWorld]. Values are placeholders,
/// never a real key.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import 'host_world.dart';

/// The id of the plugin the world installs.
const wipeWorldPluginId = 'org.example.librivox';

const _bundleSource = 'function search() { return []; }';

final List<int> _crcTable = List.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int _crc32(List<int> data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}

String _sha256Hex(List<int> bytes) => const DartSha256()
    .hashSync(bytes)
    .bytes
    .map((b) => b.toRadixString(16).padLeft(2, '0'))
    .join();

/// A zip of stored (uncompressed) entries.
Uint8List _storedZip(Map<String, List<int>> files) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  void u16(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF]);
  void u32(BytesBuilder b, int v) =>
      b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  for (final e in files.entries) {
    final name = utf8.encode(e.key);
    final crc = _crc32(e.value);
    final offset = out.length;
    for (final b in [out, central]) {
      if (identical(b, out)) {
        u32(b, 0x04034b50);
        u16(b, 20);
      } else {
        u32(b, 0x02014b50);
        u16(b, 0x0314);
        u16(b, 20);
      }
      u16(b, 0); // flags
      u16(b, 0); // stored
      u16(b, 0); // time
      u16(b, 0x21); // date
      u32(b, crc);
      u32(b, e.value.length);
      u32(b, e.value.length);
      u16(b, name.length);
      u16(b, 0); // extra
      if (identical(b, central)) {
        u16(b, 0); // comment
        u16(b, 0); // disk
        u16(b, 0); // internal attributes
        u32(b, 0x81A40000); // unix regular file
        u32(b, offset);
      }
      b.add(name);
    }
    out.add(e.value);
  }
  final start = out.length;
  final dir = central.toBytes();
  out
    ..add(dir)
    ..add([0x50, 0x4b, 0x05, 0x06, 0, 0, 0, 0]);
  u16(out, files.length);
  u16(out, files.length);
  u32(out, dir.length);
  u32(out, start);
  u16(out, 0);
  return out.toBytes();
}

/// A device with a started real host and one plugin whose secret settings
/// the test chooses.
final class SecretWipeWorld {
  SecretWipeWorld._(this.world);

  /// Starts the host.
  static Future<SecretWipeWorld> start() async {
    final world = await HostWorld.create();
    final w = SecretWipeWorld._(world);
    final handle = await world.launch();
    if (handle is! PluginHostReady) {
      throw StateError('the plugin host did not start: $handle');
    }
    return w;
  }

  final HostWorld world;

  PluginHost get host => world.ready;

  /// The package of the plugin declaring the secret settings [secrets]
  /// (key to label), at [version].
  static Uint8List package(Map<String, String> secrets, String version) {
    final bundle = utf8.encode(_bundleSource);
    final manifest = {
      'id': wipeWorldPluginId,
      'name': 'LibriVox',
      'version': version,
      'author': {'name': 'Example', 'url': 'https://example.org'},
      'description': 'Finds audiobooks.',
      'apiVersion': '1.1',
      'capabilities': ['search'],
      'permissions': {
        'network': ['librivox.org'],
        'secureStorage': true,
      },
      'settings': [
        for (final e in secrets.entries)
          {'key': e.key, 'label': e.value, 'type': 'secret', 'default': ''},
      ],
      'bundle': {'file': 'plugin.js', 'sha256': _sha256Hex(bundle)},
    };
    return _storedZip({
      'manifest.json': utf8.encode(jsonEncode(manifest)),
      'plugin.js': bundle,
    });
  }

  /// Installs (or updates to) the plugin declaring [secrets] at [version]
  /// through [PluginHost.install]; throws unless it was installed or
  /// updated.
  Future<InstallOutcome> install(
    Map<String, String> secrets, {
    String version = '1.0.0',
  }) async {
    final outcome = await host.install(
      PackageBytesSource(package(secrets, version), name: 'librivox.golpo'),
      consent: (_) async => ConsentDecision.accept,
    );
    if (outcome is! Installed && outcome is! Updated) {
      throw StateError('install did not finish: $outcome');
    }
    return outcome;
  }

  /// Stores [value] as the secret setting [key] of the plugin.
  Future<void> setSecret(String key, String value) =>
      host.secretSettings.write(wipeWorldPluginId, key, value);

  /// Whether the host reports [key] as set (what the row shows).
  Future<bool> isSet(String key) =>
      host.secretSettings.isSet(wipeWorldPluginId, key);

  /// The keychain items that hold the plugin's secret settings.
  List<String> keychainItems() => [
    for (final k in world.secureStore.items.keys)
      if (k.startsWith(secretSettingPrefix(wipeWorldPluginId))) k,
  ];

  /// Whether the keychain holds an item for [key].
  bool keychainHolds(String key) => world.secureStore.items.containsKey(
    secretSettingItemKey(wipeWorldPluginId, key),
  );

  /// Removes the plugin through [PluginHost.remove].
  Future<RemoveOutcome> remove() => host.remove(wipeWorldPluginId);

  Future<void> close() => world.close();
}

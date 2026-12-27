/// The LibriVox plugin as it was before any-website access (0.2.7, API 1.2):
/// the shipped package with the older version, API and host list, signed with
/// the TEST ONLY first-party key, so for the app of `testOnlyWorld`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart' show firstPartyLabel;

import 'host_world.dart';
import 'package_signer.dart';
import 'zip_builder.dart';

const librivoxId = 'org.golpo.librivox';
const olderLibrivoxVersion = '0.2.7';

/// The version the app ships.
Future<String> shippedLibrivoxVersion() async =>
    (await FolderBundledCatalog.app().packages())
        .firstWhere((p) => p.id == librivoxId)
        .version;

/// The older package as the app of that time bundled it.
Future<BundledPluginPackage> olderLibrivox() async {
  final json = jsonDecode(
    File('${findRepoRoot().path}/plugins/$librivoxId/manifest.json')
        .readAsStringSync(),
  ) as Map<String, Object?>;
  final permissions = json['permissions']! as Map<String, Object?>;
  final bytes = buildZip(
    await signedPackageEntries(
      await TestSigningKey.fromLabel(firstPartyLabel),
      overrides: {
        for (final name in ['id', 'name', 'capabilities', 'settings'])
          name: json[name],
        'version': olderLibrivoxVersion,
        'apiVersion': '1.2',
        'permissions': {
          ...permissions,
          'network': [
            for (final h in permissions['network']! as List<Object?>)
              if (h != '*') h,
          ],
        },
      },
    ),
  );
  return BundledPluginPackage(
    id: librivoxId,
    version: olderLibrivoxVersion,
    open: () => Stream.value(bytes),
  );
}

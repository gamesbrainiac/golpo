/// Access to the committed plugin fixture set (`test/fixtures/packages/`,
/// written by `tools/plugin-fixtures/`) and the full install pipeline entry
/// the security tests run over it.
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// One entry of `corpus.json` or `good.json`.
class FixtureItem {
  FixtureItem(this.file, this.description, this.expected);

  /// Path relative to the fixture root, such as `corpus/tampered-bundle.golpo`.
  final String file;
  final String description;

  /// `expectedCode` for corpus items, `expectedTrust` for good packages.
  final String expected;

  String get name => file.split('/').last.replaceAll('.golpo', '');
}

/// The committed fixture set.
class FixtureSet {
  FixtureSet._(this.root, this.corpus, this.good, this.keyring);

  /// Reads the committed set. Tests run with the package or the repository
  /// root as working directory.
  static FixtureSet read() {
    final root =
        [
          Directory('test/fixtures/packages'),
          Directory('packages/golpo_plugin_host/test/fixtures/packages'),
        ].firstWhere(
          (d) => d.existsSync(),
          orElse: () => throw StateError(
            'test/fixtures/packages not found; run `make plugin-fixtures`',
          ),
        );
    List<FixtureItem> items(String index, String key) {
      final json = jsonDecode(
        File('${root.path}/$index').readAsStringSync(),
      ) as Map<String, Object?>;
      return [
        for (final item
            in (json['items']! as List<Object?>).cast<Map<String, Object?>>())
          FixtureItem(
            item['file']! as String,
            item['description']! as String,
            item[key]! as String,
          ),
      ];
    }

    final ring = jsonDecode(
      File('${root.path}/keys/keyring.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final keyring = InMemoryKeyring([
      for (final k
          in (ring['keys']! as List<Object?>).cast<Map<String, Object?>>())
        KeyringEntry(
          PublisherKey.fromKeyId(k['keyId']! as String)!,
          k['trust'] == 'first-party'
              ? TrustLevel.firstParty
              : TrustLevel.unverified,
        ),
    ]);
    return FixtureSet._(
      root,
      items('corpus.json', 'expectedCode'),
      items('good.json', 'expectedTrust'),
      keyring,
    );
  }

  final Directory root;
  final List<FixtureItem> corpus;
  final List<FixtureItem> good;

  /// The keyring of `keys/keyring.json`.
  final PublisherKeyring keyring;

  File fileOf(FixtureItem item) => File('${root.path}/${item.file}');

  /// `.golpo` files under `corpus/` or `good/`, relative to [root].
  Set<String> filesIn(String dir) => {
    for (final e in Directory('${root.path}/$dir').listSync())
      if (e is File) '$dir/${e.uri.pathSegments.last}',
  };
}

/// What the install pipeline did with one package.
class PipelineResult {
  PipelineResult.accepted(VerifiedPackage this.verified) : rejected = null;
  PipelineResult.rejected(PackageException this.rejected) : verified = null;

  final VerifiedPackage? verified;
  final PackageException? rejected;

  /// The code of the first error, or null when accepted.
  PackageErrorCode? get code => rejected?.error.code;
}

/// Runs the pipeline entry the installer uses: [ArchiveReader.readFile], then
/// [PackageVerifier.verify].
Future<PipelineResult> runPipeline(
  File archive,
  Directory stagingBase,
  PublisherKeyring keyring,
) async {
  try {
    final staged = await ArchiveReader(stagingBase: stagingBase)
        .readFile(archive);
    return PipelineResult.accepted(
      await PackageVerifier(keyring: keyring).verify(staged),
    );
  } on PackageException catch (e) {
    return PipelineResult.rejected(e);
  }
}

/// Wire name of the trust of an accepted package, as used by `good.json`.
String trustName(PackageTrust trust) => switch (trust) {
  FirstPartySigned() => 'first-party',
  PublisherSigned(knownKey: true) => 'publisher-signed-pinned',
  PublisherSigned() => 'publisher-signed-unknown',
  Unsigned() => 'unsigned',
};

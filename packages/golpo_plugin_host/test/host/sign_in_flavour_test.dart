// The flavour the app gives `PluginHost` reaches both ends of a sign-in: the
// address the plugin reads (`host.auth.callbackUrl`, from its runtime) and the
// address the sheet waits for (from the sign-in service). One without the
// other would leave a sign-in hanging.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:plugin_fixtures/generator.dart' show firstPartyLabel;
import 'package:test/test.dart';

import '../support/package_signer.dart';
import '../support/zip_builder.dart';

const _id = 'org.example.store';
const _source = '''
async function search() { return { items: [] }; }
async function getDetails() { return null; }
async function acquire() { return null; }
async function signOut() { return null; }
async function getAccount() { return null; }
async function signIn() {
  const result = await host.auth.openSignIn({ url: 'https://accounts.example.org/login' });
  return { read: host.auth.callbackUrl, result };
}
''';

final class _Catalog implements BundledPluginCatalog {
  _Catalog(this.bytes);
  final Uint8List bytes;

  @override
  Future<Set<String>> reservedIds() async => {_id};

  @override
  Future<List<BundledPluginPackage>> packages() async => [
    BundledPluginPackage(
      id: _id,
      version: '1.0.0',
      open: () => Stream.value(bytes),
    ),
  ];
}

/// The system browser after the user signed in: back at the address the host
/// waits for.
final class _Presenter implements SignInPresenter {
  final awaited = <String>[];

  @override
  Future<SignInWarningChoice> warnUnverified(
    SignInSheetRequest request, {
    required Future<void> close,
  }) => throw StateError('a first-party plugin is never warned about');

  @override
  Future<SignInSheetResult> present(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async {
    awaited.add(request.callback.url);
    return SignInSheetCompleted(callbackUrl: '${request.callback.url}?code=1');
  }
}

void main() {
  for (final (flavour, address) in [
    (SignInFlavour.store, 'golpo-plugin://callback/$_id'),
    (SignInFlavour.open, 'golpo-open-plugin://callback/$_id'),
  ]) {
    test('${flavour.name}: the plugin reads and the sheet waits for '
        '$address', () async {
      final key = await TestSigningKey.fromLabel(firstPartyLabel);
      final list = await signRevocationList(
        RevocationList.body(sequence: 1),
        key,
      );
      final presenter = _Presenter();
      final world = await HostWorld.create()
        ..signInFlavour = flavour
        ..signInPresenter = presenter
        ..keys = (() async => FirstPartyKeys.of([key.key], productBuild: false))
        ..revocationList = (() => list)
        ..catalog = _Catalog(
          buildZip(
            await signedPackageEntries(
              key,
              withIcon: false,
              bundle: utf8.encode(_source),
              overrides: {
                'id': _id,
                'apiVersion': '1.0',
                'version': '1.0.0',
                'capabilities': ['search', 'account'],
                'permissions': {
                  'network': ['accounts.example.org'],
                  'signIn': ['accounts.example.org'],
                  'secureStorage': true,
                },
              },
            ),
          ),
        );
      addTearDown(world.close);
      final handle = await world.launch() as PluginHostReady;
      final seeded = handle.seeding!.of(_id)!;
      expect(seeded.status, BundledSeedStatus.installed, reason: '$seeded');

      final answer = await world.ready.scheduler.call(_id, 'signIn') as Map?;

      expect(answer!['read'], address);
      expect(presenter.awaited, [address]);
      expect((answer['result'] as Map)['callbackUrl'], '$address?code=1');
    });
  }

  test('an account plugin gets no runtime without the flavour', () {
    PluginRuntime runtime(Set<PluginCapability> capabilities) => PluginRuntime(
      PluginBundle(
        pluginId: _id,
        capabilities: capabilities,
        bundlePath: '/unused',
        sha256: 'a' * 64,
      ),
    );
    expect(
      () => runtime({PluginCapability.search, PluginCapability.account}),
      throwsArgumentError,
    );
    expect(
      runtime({PluginCapability.search}).hostValues,
      isNot(contains('auth.callbackUrl')),
    );
  });
}

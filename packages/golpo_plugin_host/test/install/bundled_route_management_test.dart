// Plugin-management safety properties reached through the bundled install
// route both flavours share (add-open-distribution task 1.18; build-flavours
// spec, "Safety behaviour is identical in both flavours"). The plugin is a
// first-party bundled package installed through [ManagementRig] with
// `bundled: true`, so this file runs unchanged with the store flavour's
// defines, which refuse every other install source, and is compared by
// `make flavour-parity`.
//
// The file-route versions are the plugin-management @domain scenarios
// (enable-disable, removal, api-version, install-sources, same-id-install,
// updates) and installer_test.dart / update_test.dart; this file proves the
// same properties for the plugin both flavours can install. Every key is a
// TEST ONLY key.
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/install_residue.dart';
import '../support/management_rig.dart';

const _id = 'org.golpo.builtin';
const _other = 'org.golpo.other';

/// Records every consent request and answers [answer].
final class _Consents {
  _Consents([this.answer = ConsentDecision.accept]);
  final ConsentDecision answer;
  final requests = <ConsentRequest>[];

  Future<ConsentDecision> call(ConsentRequest r) async {
    requests.add(r);
    return answer;
  }
}

void main() {
  late ManagementRig rig;

  setUp(() async {
    rig = await ManagementRig.start(bundled: true);
    addTearDown(rig.close);
  });

  /// Offers [bytes] as the bundled package of [listedId] at [version].
  Future<(InstallOutcome, List<ConsentRequest>)> offer(
    List<int> bytes, {
    String listedId = _id,
    String version = '1.2.0',
    ConsentDecision answer = ConsentDecision.accept,
  }) async {
    final asked = _Consents(answer);
    final outcome = await rig.installer.install(
      rig.source(listedId, bytes, version: version),
      consent: asked.call,
    );
    if (outcome case Installed(:final plugin) || Updated(:final plugin)) {
      await rig.state.refresh(plugin.pluginId);
    }
    return (outcome, asked.requests);
  }

  test('the route under test is the bundled one, first-party signed', () async {
    final plugin = await rig.install(_id);
    expect(plugin.sourceKind, InstallSourceKind.bundled);
    expect(plugin.trust, TrustLevel.firstParty);
    expect(rig.state.stateOf(_id), isA<PluginEnabled>());
  });

  group('enable and disable', () {
    test(
      'switching a bundled plugin off cancels its call in flight and it '
      'receives no further calls (Disable stops calls immediately)',
      () async {
        await rig.install(_id);
        rig.dispatcher.hold = true;
        final call = rig.gateway.search(
          _id,
          const PluginSearchQuery(text: 'wait'),
        );
        final inFlight = await rig.dispatcher.waitFor(_id);

        expect(await rig.state.disable(_id), isA<Disabled>());
        final result = await call;
        expect(
          (result as GatewayFailure<PluginSearchPage>).error.code,
          GatewayErrorCode.disabled,
        );
        expect(inFlight.cancellation.isCancelled, isTrue);
        expect(rig.scheduler.pluginIds, isNot(contains(_id)));

        final before = rig.dispatcher.of(_id).length;
        final next = await rig.gateway.search(
          _id,
          const PluginSearchQuery(text: 'ok'),
        );
        expect(
          (next as GatewayFailure<PluginSearchPage>).error.code,
          GatewayErrorCode.disabled,
        );
        expect(rig.dispatcher.of(_id), hasLength(before));
        expect(rig.scheduler.stateOf(_id), isNull);
      },
    );

    test('switching it back on keeps the sign-in (Re-enable keeps '
        'sign-in)', () async {
      await rig.install(_id);
      await rig.seed(_id);
      expect((await rig.signIn(_id)).state, PluginAccountState.signedIn);
      expect(await rig.state.disable(_id), isA<Disabled>());
      final account = await rig.accounts.account(_id);
      final keychain = rig.keychain.items;

      expect(await rig.state.enable(_id), isA<Enabled>());
      expect(await rig.accounts.account(_id), account);
      expect(rig.keychain.items, keychain);
      expect(await rig.leftovers(_id), contains('keychain'));
      expect(rig.state.stateOf(_id), isA<PluginEnabled>());
      expect((await rig.signIn(_id)).state, PluginAccountState.signedIn);
      expect(rig.keychain.items, keychain);
    });
  });

  group('removal', () {
    test('removing a bundled plugin wipes its keychain, storage, cookies, '
        'settings, logs, secrets and account cache (Remove wipes plugin '
        'data)', () async {
      await rig.install(_id);
      await rig.seed(_id);
      await rig.signIn(_id);
      expect(
        await rig.leftovers(_id),
        containsAll(['storage', 'keychain', 'cookies', 'settings', 'logs']),
      );

      expect(await rig.remove(_id), isA<Removed>());
      expect(await rig.leftovers(_id), isEmpty);
      expect(await rig.kvRows(_id), 0);
      expect(rig.keychain.items, isEmpty);
      await expectNoTraceOf(rig.root, rig.db, _id);
      expect(rig.state.stateOf(_id), isNull);
    });

    test('downloaded books and their content keys stay (Remove keeps '
        'downloaded books)', () async {
      await rig.install(_id);
      await rig.seed(_id);
      await rig.addBooks(_id);
      final library = await rig.libraryTables();

      expect(await rig.remove(_id), isA<Removed>());
      expect(await rig.libraryTables(), library);
      final parts = await rig.db.select(rig.db.bookParts).get();
      expect(parts.map((p) => p.bookId), unorderedEquals(['book-1', 'book-2']));
      expect(rig.keychain.items, {
        'golpo.book.book-1.key': 'content-key-bytes',
      });
      expect(await rig.leftovers(_id), isEmpty);
    });

    test('offline, the local data is still wiped and the failed remote '
        'sign-out is reported (Remove while offline)', () async {
      await rig.install(_id);
      await rig.seed(_id);
      await rig.signIn(_id);
      rig.dispatcher.offline = true;

      final outcome = await rig.remove(_id);
      expect(outcome, isA<Removed>());
      final report = (outcome as Removed).report;
      expect(report.signOut, RemoteSignOut.failed);
      expect(report.signOut.remoteSessionMayRemain, isTrue);
      expect(report.failedSteps, isEmpty);
      expect(await rig.leftovers(_id), isEmpty);
      expect(rig.keychain.items, isEmpty);
      await expectNoTraceOf(rig.root, rig.db, _id);
    });
  });

  group('API version', () {
    test('a bundled plugin whose API major an app update drops needs an '
        'update, receives no calls and keeps its account data (Installed '
        'plugin becomes incompatible)', () async {
      await rig.install(_id, api: '1.0');
      await rig.seed(_id);
      await rig.signIn(_id);
      final keychain = rig.keychain.items;
      final account = await rig.accounts.account(_id);

      await rig.restart(api: const HostApiSupport(major: 2, minor: 0));
      final state = rig.state.stateOf(_id);
      expect(state, isA<PluginNeedsUpdate>());
      expect((state! as PluginNeedsUpdate).kind, NeedsUpdateKind.pluginTooOld);
      final before = rig.dispatcher.of(_id).length;
      final result = await rig.gateway.search(
        _id,
        const PluginSearchQuery(text: 'ok'),
      );
      final error = (result as GatewayFailure<PluginSearchPage>).error;
      expect(error.code, GatewayErrorCode.disabled);
      expect(error.reason, 'needs-update');
      expect(rig.dispatcher.of(_id), hasLength(before));
      expect(rig.keychain.items, keychain);
      expect(await rig.kvRows(_id), 1);
      final after = await rig.accounts.account(_id);
      expect(after.state, account.state);
      expect(after.summary, account.summary);
      expect(await rig.installed.byId(_id), isNotNull);
    });

    for (final api in ['1.6', '2.0']) {
      test('a bundled package that needs API $api is refused before consent '
          'and nothing is staged (Plugin needs newer app)', () async {
        final before = await InstallState.capture(rig.root, rig.db);
        final (outcome, asked) = await offer(await rig.package(_id, api: api));
        expect(outcome, isA<ApiIncompatibleRefused>());
        expect(
          (outcome as InstallRefused).userMessage,
          'This plugin needs a newer version of Golpo. Update the app to use '
          'it.',
        );
        expect(asked, isEmpty);
        expect(rig.installResidue(), isEmpty);
        await expectNoResidue(rig.root, rig.db, before);
      });
    }
  });

  group('package checks and consent', () {
    test('a bundled package whose bundle hash does not match its manifest is '
        'refused as damaged, before consent (Invalid package file)', () async {
      final before = await InstallState.capture(rig.root, rig.db);
      final (outcome, asked) = await offer(await rig.damagedPackage(_id));
      expect(outcome, isA<PackageInvalid>());
      expect(
        (outcome as PackageInvalid).error.codeName,
        'package.hash-mismatch',
      );
      expect(
        outcome.userMessage,
        'This plugin is damaged or has been tampered with',
      );
      expect(asked, isEmpty);
      expect(await rig.installed.all(), isEmpty);
      await expectNoResidue(rig.root, rig.db, before);
    });

    test('a declined consent leaves no trace (Cancel leaves no '
        'trace)', () async {
      final before = await InstallState.capture(rig.root, rig.db);
      final (outcome, asked) = await offer(
        await rig.package(_id),
        answer: ConsentDecision.decline,
      );
      expect(outcome, isA<InstallCancelled>());
      expect(asked.single.pluginId, _id);
      expect(asked.single.trust, TrustLevel.firstParty);
      await expectNoTraceOf(rig.root, rig.db, _id);
      expect(await rig.leftovers(_id), isEmpty);
      await expectNoResidue(rig.root, rig.db, before);
      expect(rig.state.stateOf(_id), isNull);
    });
  });

  group('a bundled package of an installed id', () {
    late InstallState before;

    setUp(() async {
      await rig.install(_id);
      await rig.seed(_id);
      before = await InstallState.capture(rig.root, rig.db);
    });

    Future<void> expectUnchanged() async {
      await expectNoResidue(rig.root, rig.db, before);
      final record = await rig.installed.byId(_id);
      expect(record!.version, '1.2.0');
      expect(rig.state.stateOf(_id), isA<PluginEnabled>());
    }

    test('a newer first-party version with no permission change is applied '
        'without asking and keeps the data (Update with no permission '
        'change)', () async {
      final (outcome, asked) = await offer(
        await rig.package(_id, version: '1.3.0'),
        version: '1.3.0',
      );
      expect(outcome, isA<Updated>());
      expect((outcome as Updated).consentAsked, isFalse);
      expect(asked, isEmpty);
      expect((await rig.installed.byId(_id))!.version, '1.3.0');
      expect(await rig.kvRows(_id), 1);
      expect(await rig.leftovers(_id), contains('keychain'));
    });

    test('a newer version that adds a domain asks with the added domain only '
        'and keeps the old version until approved (Update adds a '
        'domain)', () async {
      final bytes = await rig.package(
        _id,
        version: '1.3.0',
        network: const ['*.mockstore.test', 'cdn.example.org'],
      );
      final (declined, asked) = await offer(
        bytes,
        version: '1.3.0',
        answer: ConsentDecision.decline,
      );
      expect(declined, isA<InstallCancelled>());
      final update = asked.single.update!;
      expect(update.installedVersion, '1.2.0');
      expect(update.fullConsent, isFalse);
      expect(update.diff.addedNetworkDomains, ['cdn.example.org']);
      expect(update.diff.requiresConsent, isTrue);
      await expectUnchanged();

      final (accepted, again) = await offer(bytes, version: '1.3.0');
      expect(accepted, isA<Updated>());
      expect((accepted as Updated).consentAsked, isTrue);
      expect(again, hasLength(1));
      expect((await rig.installed.byId(_id))!.version, '1.3.0');
      expect(await rig.kvRows(_id), 1);
    });

    test('an older version is refused without asking (Version downgrade '
        'refused)', () async {
      final (outcome, asked) = await offer(
        await rig.package(_id, version: '1.1.0'),
        version: '1.1.0',
      );
      expect(
        outcome,
        isA<UpdateRefused>().having(
          (o) => o.reason,
          'reason',
          UpdateRefusal.downgrade,
        ),
      );
      expect(asked, isEmpty);
      await expectUnchanged();
    });

    test('the same version with other content is refused without '
        'asking', () async {
      final (outcome, asked) = await offer(
        await rig.package(
          _id,
          network: const ['*.mockstore.test', 'cdn.example.org'],
        ),
      );
      expect(
        outcome,
        isA<UpdateRefused>().having(
          (o) => o.reason,
          'reason',
          UpdateRefusal.sameVersion,
        ),
      );
      expect(asked, isEmpty);
      await expectUnchanged();
    });

    test('a package listed under another id never replaces the installed '
        'plugin', () async {
      final (outcome, asked) = await offer(
        await rig.package(_id, version: '1.3.0'),
        listedId: _other,
        version: '1.3.0',
      );
      expect(
        outcome,
        isA<UpdateRefused>().having(
          (o) => o.reason,
          'reason',
          UpdateRefusal.otherPlugin,
        ),
      );
      expect(asked, isEmpty);
      await expectUnchanged();
      expect(await rig.installed.byId(_other), isNull);
    });

    // Not first-party signed: the store flavour refuses the trust level
    // (TrustNotAllowed) before the pin is read, the open flavour reaches the
    // pin, which refuses it (PublisherRefused). Both are asserted exactly;
    // the safety property compared is that it is refused, asks nothing and
    // changes nothing.
    final notFirstParty = anyOf(
      isA<TrustNotAllowed>(),
      isA<PublisherRefused>().having(
        (o) => o.decision,
        'decision',
        anyOf(isA<UnsignedReplacingSigned>(), isA<DifferentPublisher>()),
      ),
    );

    test('an unsigned package with its id is refused without asking '
        '(Unsigned package with the id of a signed plugin)', () async {
      final (outcome, asked) = await offer(
        await rig.package(_id, version: '1.3.0', unsigned: true),
        version: '1.3.0',
      );
      expect(outcome, notFirstParty);
      expect(asked, isEmpty);
      await expectUnchanged();
    });

    test('a package with its id signed by another key is refused without '
        'asking (Different key for an installed id)', () async {
      final (outcome, asked) = await offer(
        await rig.package(_id, version: '1.3.0', signer: rig.publisher),
        version: '1.3.0',
      );
      expect(outcome, notFirstParty);
      expect(asked, isEmpty);
      await expectUnchanged();
    });
  });
}

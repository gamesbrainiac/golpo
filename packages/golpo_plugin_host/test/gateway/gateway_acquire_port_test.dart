// Task 2.6 of add-search-and-downloads (SRD-206): the core acquisition
// controller's redeemed approval is the thing the plugin runtime verifies
// (design D6). Over the real scheduler and real QuickJS plugins: the
// adapter mints the runtime SpendConfirmation only from a just-redeemed core
// approval with the same token, binding and expiry; a missing, replayed,
// expired or differently bound approval reaches no plugin; the plugin sees
// the token only as the `acquire` token parameter.
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

const _secret = 'sk-live-0123456789abcdef';

const _bundle = r'''
var calls = [];
function note(entry, args) {
  calls.push({ entry: entry, args: Array.prototype.slice.call(args),
    count: args.length });
}
async function search(q) {
  return { items: calls.map(function (c, i) {
    return { id: 'c' + i, title: JSON.stringify(c), authors: ['A'], availability: 'free' };
  }) };
}
async function getDetails(id) { note('getDetails', arguments); return null; }
async function signIn() {}
async function signOut() {}
async function getAccount() { note('getAccount', arguments); return { signedIn: true, creditBalance: 3 }; }
async function acquire(id, method, options) {
  note('acquire', arguments);
  switch (id) {
    case 'pend': return { status: 'pending' };
    case 'poor': throw host.PluginError('not-entitled', 'Not enough credits for sk-live-0123456789abcdef',
      { reason: 'insufficient-credits' });
    case 'gone': throw host.PluginError('not-entitled', 'No such title', { reason: 'not-found' });
    case 'net': throw host.PluginError('network', 'store down');
    case 'boom': throw new Error('crash');
  }
  return { status: 'owned' };
}
async function getDownload(id) {
  note('getDownload', arguments);
  if (id === 'unowned') throw host.PluginError('not-entitled', 'not yours');
  if (id === 'net') throw host.PluginError('network', 'down');
  return { files: [{ url: 'https://example.org/f.mp3', sizeBytes: 100, mimeType: 'audio/mpeg' }] };
}
''';

const _capabilities = {
  PluginCapability.search,
  PluginCapability.account,
  PluginCapability.source,
};

late Directory _dir;
late PluginScheduler _scheduler;
late GatewayPluginTable _table;
late PluginGateway _gateway;
late InMemorySecretRegistry _secrets;
var _n = 0;

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

Future<String> _install() async {
  final id = 'test.acquire.port${_n++}';
  final file = File('${_dir.path}/$id.js')..writeAsStringSync(_bundle);
  await _scheduler.register(
    PluginBundle(
      pluginId: id,
      capabilities: _capabilities,
      bundlePath: file.path,
      sha256: _sha(file.readAsBytesSync()),
      networkDomains: const ['example.org'],
    ),
  );
  _table.put(
    GatewayPlugin(
      pluginId: id,
      capabilities: _capabilities,
      allowlist: DomainAllowlist.parse(const ['example.org']),
      enabled: true,
    ),
  );
  _secrets.add(id, _secret);
  return id;
}

/// Every call plugin [id] received (entry point, arguments, count).
Future<List<Map<String, Object?>>> _received(String id) async {
  final page = await _gateway.search(id, const PluginSearchQuery(text: 'x'));
  return [
    for (final item in page.valueOrNull!.items)
      jsonDecode(item.title) as Map<String, Object?>,
  ];
}

Future<List<Map<String, Object?>>> _acquires(String id) async => [
  for (final c in await _received(id))
    if (c['entry'] == 'acquire') c,
];

/// One detail screen for [sourceId] of [pluginId], over the real adapter.
final class _Screen {
  _Screen(this.pluginId, this.sourceId, {GatewayAcquirePort? port})
    : clock = FakeClock(DateTime.utc(2026, 12, 20, 12)) {
    issuer = SpendConfirmationIssuer(now: clock.now);
    this.port = port ?? GatewayAcquirePort(_gateway, issuer, secrets: _secrets);
    store = InMemoryAcquisitionAuditStore(
      redact: this.port.auditRedactor,
      newId: () => 'attempt-${++_ids}',
      clock: clock.now,
    );
    controller = AcquisitionController(
      generations: this.port,
      title: title,
      header: const AcquisitionHeader(title: 'Dracula'),
      details: FakeDetailsPort.returning(
        const AcquisitionDetails(
          title: 'Dracula',
          methods: ['credit'],
          credits: 1,
        ),
      ),
      account: FakeAccountPort.returning(
        AccountSnapshot(
          account: const AcquisitionAccount.signedIn(balance: 3),
          updatedAt: clock.now(),
        ),
      ),
      library: FakeLibraryLookup(),
      connectivity: FakeConnectivity(),
      clock: clock,
      audit: store,
      acquirer: this.port,
      entitlement: this.port,
      pending: PendingAcquisitions(
        entitlement: this.port,
        connectivity: FakeConnectivity(),
        clock: clock,
        audit: store,
      ),
      signIn: FakeSignInPort(),
      newToken: () {
        final t = 'TokenForSpend${++_tokens}'.padRight(22, 'x');
        tokens.add(t);
        return t;
      },
    );
    addTearDown(controller.dispose);
  }

  final String pluginId;
  final String sourceId;
  final FakeClock clock;
  late final SpendConfirmationIssuer issuer;
  late final GatewayAcquirePort port;
  late final InMemoryAcquisitionAuditStore store;
  late final AcquisitionController controller;
  final tokens = <String>[];
  var _ids = 0;
  var _tokens = 0;

  PluginTitle get title => PluginTitle(
    pluginId: pluginId,
    pluginName: 'Mock Store',
    sourceId: sourceId,
  );

  Future<SpendApproval> confirmed() async {
    await controller.load();
    expect(await controller.tapPrimaryAction(), ActionGate.confirm);
    return (await controller.confirm())!;
  }

  /// A redeemed approval, as the acquire step holds it right before the call.
  Future<ApprovalRedeemed> redeemed() async {
    final approval = await confirmed();
    return controller.redeemApproval(
      approval,
      pluginId: pluginId,
      sourceId: sourceId,
      credits: 1,
    ) as ApprovalRedeemed;
  }
}

void main() {
  setUpAll(() async {
    _dir = Directory.systemTemp.createTempSync('golpo-acquire-port-test');
    _table = GatewayPluginTable();
    _secrets = InMemorySecretRegistry();
    _scheduler = PluginScheduler(signInFlavour: SignInFlavour.open);
    _gateway = PluginGateway(
      scheduler: _scheduler,
      plugins: _table,
      secrets: _secrets,
    );
  });

  tearDownAll(() async {
    await _scheduler.dispose();
    _dir.deleteSync(recursive: true);
  });

  group('the confirmed approval is what the runtime checks', () {
    test('confirm, acquire: one plugin call carrying the approval token as '
        'the acquire token parameter only', () async {
      final id = await _install();
      final screen = _Screen(id, 'd1');
      final end = await screen.controller.acquire(await screen.confirmed());
      expect(end, isA<AcquisitionEntitled>());
      final calls = await _received(id);
      final acquires = [
        for (final c in calls)
          if (c['entry'] == 'acquire') c,
      ];
      expect(acquires, hasLength(1));
      expect(acquires.single['count'], 3);
      expect(acquires.single['args'], [
        'd1',
        'credit',
        {'confirmationToken': screen.tokens.single},
      ]);
      // The ownership claim was checked with getDownload(id), which got no
      // token; no other entry point saw the token.
      final others = [
        for (final c in calls)
          if (c['entry'] != 'acquire') c,
      ];
      expect([for (final c in others) c['entry']], contains('getDownload'));
      for (final c in others) {
        expect(jsonEncode(c), isNot(contains(screen.tokens.single)));
      }
      expect(
        (await screen.store.list()).single.outcome,
        AcquisitionOutcome.completed,
      );
    });

    test('without a redeemable approval nothing reaches the plugin', () async {
      final id = await _install();
      final screen = _Screen(id, 'd1');
      final approval = await screen.confirmed();
      screen.clock.advance(const Duration(seconds: 61));
      await screen.controller.acquire(approval);
      // Expired at the controller: refused before the adapter is asked.
      expect(await _acquires(id), isEmpty);
      expect(
        (await screen.store.list()).single.errorCode,
        'confirmation-expired',
      );
    });

    test('a replayed approval is refused, also by another adapter and '
        'issuer', () async {
      final id = await _install();
      final screen = _Screen(id, 'd1');
      final redeemed = await screen.redeemed();
      expect(
        await screen.port.acquire(screen.title, 1, redeemed),
        isA<AcquireAccepted>(),
      );
      final again = await screen.port.acquire(screen.title, 1, redeemed);
      expect(again, isA<AcquireNotSent>());
      expect((again as AcquireNotSent).code, 'confirmation-refused');
      final fresh = GatewayAcquirePort(_gateway, SpendConfirmationIssuer());
      expect(
        await fresh.acquire(screen.title, 1, redeemed),
        isA<AcquireNotSent>(),
      );
      expect(await _acquires(id), hasLength(1));
    });

    test('an approval that expires between redeem and call is refused by '
        'the runtime', () async {
      final id = await _install();
      final screen = _Screen(id, 'd1');
      final redeemed = await screen.redeemed();
      expect(redeemed.expiresAt, redeemed.issuedAt.add(spendApprovalLifetime));
      screen.clock.advance(const Duration(seconds: 60));
      final answer = await screen.port.acquire(screen.title, 1, redeemed);
      expect(answer, isA<AcquireNotSent>());
      expect((answer as AcquireNotSent).reason, 'expired');
      expect(await _acquires(id), isEmpty);
    });

    test('an approval presented for another title, plugin or cost is '
        'refused and spent', () async {
      final id = await _install();
      final other = await _install();
      final screen = _Screen(id, 'd1');

      final forTitle = await screen.redeemed();
      final title = await screen.port.acquire(
        PluginTitle(pluginId: id, pluginName: 'Mock Store', sourceId: 'c1'),
        1,
        forTitle,
      );
      expect((title as AcquireNotSent).reason, 'other-book');

      final s2 = _Screen(id, 'd1');
      final forPlugin = await s2.redeemed();
      final plugin = await s2.port.acquire(
        PluginTitle(pluginId: other, pluginName: 'Other', sourceId: 'd1'),
        1,
        forPlugin,
      );
      expect((plugin as AcquireNotSent).reason, 'other-plugin');

      final s3 = _Screen(id, 'd1');
      final forCost = await s3.redeemed();
      final cost = await s3.port.acquire(s3.title, 2, forCost);
      expect((cost as AcquireNotSent).reason, 'cost-changed');
      // Spent: the right call afterwards is refused too.
      expect(
        await s3.port.acquire(s3.title, 1, forCost),
        isA<AcquireNotSent>(),
      );

      expect(await _acquires(id), isEmpty);
      expect(await _acquires(other), isEmpty);
    });

    test('the minted confirmation carries the approval binding', () async {
      final id = await _install();
      final screen = _Screen(id, 'd1');
      final redeemed = await screen.redeemed();
      final c = screen.issuer.issueForRedeemedApproval(redeemed)!;
      expect(c.pluginId, id);
      expect(c.bookId, 'd1');
      expect(c.title, 'Dracula');
      expect(c.credits, 1);
      expect(c.issuedAt, redeemed.issuedAt);
      expect(c.expiresAt, redeemed.expiresAt);
      expect(c.toString(), isNot(contains(redeemed.token)));
      // A second mint from the same approval is impossible.
      expect(screen.issuer.issueForRedeemedApproval(redeemed), isNull);
    });
  });

  group('answers of a real plugin', () {
    Future<(AcquireAnswer, _Screen)> answer(String sourceId) async {
      final id = await _install();
      final screen = _Screen(id, sourceId);
      final r = await screen.redeemed();
      return (await screen.port.acquire(screen.title, 1, r), screen);
    }

    test('owned and pending are accepted claims', () async {
      expect(((await answer('d1')).$1 as AcquireAccepted).pending, isFalse);
      expect(((await answer('pend')).$1 as AcquireAccepted).pending, isTrue);
    });

    test('a refusal keeps the redacted message; an unknown reason is '
        'dropped by the runtime', () async {
      final (a, screen) = await answer('poor');
      final rejected = a as AcquireRejected;
      expect(rejected.code, 'not-entitled');
      expect(rejected.reason, isNull);
      expect(rejected.message, isNot(contains(_secret)));
      expect(rejected.message, contains('Not enough credits'));
      // The audit store gets the same redaction.
      expect(
        screen.port.auditRedactor(screen.pluginId, 'key $_secret'),
        isNot(contains(_secret)),
      );
    });

    test('not-found keeps its reason', () async {
      expect(
        ((await answer('gone')).$1 as AcquireRejected).reason,
        'not-found',
      );
    });

    test('network and crashes after sending are no answer', () async {
      expect(((await answer('net')).$1 as AcquireNoAnswer).code, 'network');
      expect(
        ((await answer('boom')).$1 as AcquireNoAnswer).code,
        'plugin-fault',
      );
    });

    test('the whole flow over a crash records unknown', () async {
      final id = await _install();
      final screen = _Screen(id, 'boom');
      expect(
        await screen.controller.acquire(await screen.confirmed()),
        isA<AcquisitionUncertain>(),
      );
      expect(
        (await screen.store.list()).single.outcome,
        AcquisitionOutcome.unknown,
      );
    });
  });

  group('entitlement through getDownload', () {
    test('a valid descriptor verifies; not-entitled denies; network is '
        'unknown', () async {
      final id = await _install();
      final port = GatewayAcquirePort(_gateway, SpendConfirmationIssuer());
      PluginTitle t(String s) =>
          PluginTitle(pluginId: id, pluginName: 'Mock Store', sourceId: s);
      expect(
        await port.verify(t('d1'), CancelToken()),
        isA<EntitlementVerified>(),
      );
      expect(
        await port.verify(t('unowned'), CancelToken()),
        isA<EntitlementDenied>(),
      );
      expect(
        ((await port.verify(
          t('net'),
          CancelToken(),
        )) as EntitlementUnknown).code,
        'network',
      );
      final downloads = [
        for (final c in await _received(id))
          if (c['entry'] == 'getDownload') c['args'],
      ];
      expect(downloads, [
        ['d1'],
        ['unowned'],
        ['net'],
      ]);
    });

    test('an owned claim the store does not confirm is unverified', () async {
      final id = await _install();
      final screen = _Screen(id, 'unowned');
      expect(
        await screen.controller.acquire(await screen.confirmed()),
        isA<AcquisitionUnverified>(),
      );
      expect(
        (await screen.store.list()).single.outcome,
        AcquisitionOutcome.unverified,
      );
    });
  });

  group('acquireAnswerForGatewayError', () {
    GatewayError e(GatewayErrorCode code, [String? reason]) =>
        GatewayError(code: code, pluginId: 'p', reason: reason);

    test('every code is placed; only sent calls can be uncertain', () {
      final sent = {
        GatewayErrorCode.network,
        GatewayErrorCode.pluginFault,
        GatewayErrorCode.cancelled,
        GatewayErrorCode.unavailable,
      };
      final rejected = {
        GatewayErrorCode.notEntitled,
        GatewayErrorCode.authRequired,
        GatewayErrorCode.rateLimited,
      };
      for (final code in GatewayErrorCode.values) {
        final a = acquireAnswerForGatewayError(e(code));
        if (sent.contains(code)) {
          expect(a, isA<AcquireNoAnswer>(), reason: code.wireName);
        } else if (rejected.contains(code)) {
          expect(a, isA<AcquireRejected>(), reason: code.wireName);
        } else {
          expect(a, isA<AcquireNotSent>(), reason: code.wireName);
        }
      }
    });

    test(
      'the store\'s wait is carried on, for a refusal and a balance read',
      () {
        final rejected = acquireAnswerForGatewayError(
          const GatewayError(
            code: GatewayErrorCode.rateLimited,
            pluginId: 'p',
            retryAfterSeconds: 40,
          ),
        ) as AcquireRejected;
        expect(rejected.retryAfterSeconds, 40);
        final notSent = acquireAnswerForGatewayError(
          const GatewayError(
            code: GatewayErrorCode.unavailable,
            pluginId: 'p',
            reason: 'balance-unavailable',
            retryAfterSeconds: 12,
          ),
        ) as AcquireNotSent;
        expect(notSent.retryAfterSeconds, 12);
      },
    );

    test('host refusals that never sent anything are not sent', () {
      for (final (code, reason) in [
        (GatewayErrorCode.rateLimited, 'queue-full'),
        (GatewayErrorCode.rateLimited, 'queue-wait'),
        (GatewayErrorCode.pluginFault, 'invalid-method'),
        (GatewayErrorCode.unavailable, 'balance-unavailable'),
        (GatewayErrorCode.confirmationRefused, 'expired'),
      ]) {
        expect(
          acquireAnswerForGatewayError(e(code, reason)),
          isA<AcquireNotSent>(),
          reason: '$code $reason',
        );
      }
      final timeout = acquireAnswerForGatewayError(
        e(GatewayErrorCode.pluginFault, 'timeout'),
      );
      expect((timeout as AcquireNoAnswer).reason, 'timeout');
      // The scheduler never stops a spend to make room; if it did, the
      // plugin had been called.
      expect(
        acquireAnswerForGatewayError(
          e(GatewayErrorCode.rateLimited, 'slot-needed'),
        ),
        isA<AcquireNoAnswer>(),
      );
    });
  });
}

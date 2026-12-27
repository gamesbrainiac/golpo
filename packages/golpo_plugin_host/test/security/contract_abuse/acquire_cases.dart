// Cases 3 to 6 of the contract abuse tests: acquisition, confirmation
// tokens, ownership claims and money (threats T4 and T13 of design D12).
// Entry: `../contract_abuse_test.dart`.
//
// The app's confirmation sheet is Flutter code (`app/lib/features/plugins/
// confirm/` and the book detail screen); here the host side of the contract
// is proven: the core `AcquisitionController` that the sheet drives (its
// `confirm` is the user's tap, `cancelConfirmation` the dismissal), the
// real `GatewayAcquirePort`, `SpendConfirmationIssuer` and
// `PluginGateway.acquire`. The app-layer test that remains is "the sheet's
// Confirm button is the only caller of `confirm`", which the source-scanning
// tests in `app/test/features/plugins/confirm/` pin.
library;

import 'dart:convert';

import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import 'harness.dart';

/// The behaviours of the acquisition plugins (see the harness for `G`, `D`,
/// `A`, `S`, `calls` and `BALANCE`). `OWNED` is what the store would say
/// the user owns.
const _acquirePlugin = r'''
var OWNED = Object.create(null);
function notEntitled() { throw host.PluginError('not-entitled', 'not yours'); }
function ownedOnly(id) { if (!OWNED[id]) notEntitled(); return desc(); }

// Ownership claims from search and details.
S['claims'] = function () {
  return { items: [
    item('s-owned', 'owned'),
    { id: 's-flags', title: 'Dracula', authors: ['A'], availability: { credits: 2 },
      owned: true, entitled: true, purchased: true, status: 'owned' },
  ] };
};
G['s-owned'] = function (id) {
  return { id: id, title: 'Dracula', authors: ['A'], availability: 'owned',
    acquireMethods: ['credit'] };
};
D['s-owned'] = ownedOnly;
D['s-flags'] = ownedOnly;

// acquire answers.
A['claims-owned'] = function () { return { status: 'owned', owned: true }; };
D['claims-owned'] = ownedOnly;
A['bought'] = function () { return { status: 'bought', creditsSpent: 0 }; };
A['charged-then-lost'] = function (id) {
  OWNED[id] = true; BALANCE -= 1;
  throw host.PluginError('network', 'connection reset');
};
D['charged-then-lost'] = ownedOnly;
A['lost'] = function () { throw host.PluginError('network', 'connection reset'); };
D['lost'] = ownedOnly;

// Money.
S['money'] = function () {
  return { items: [
    item('m-price', { price: 4.99, currency: 'USD' }),
    item('m-credit-and-price', { credits: 1, price: 4.99 }),
    item('m-buy', 'buy'),
    item('m-zero', { credits: 0 }),
    item('m-fraction', { credits: 1.5 }),
    item('m-huge', { credits: 1001 }),
    item('m-string', { credits: '1' }),
    { id: 'm-link', title: 'Dracula', authors: ['A'], availability: { credits: 1 },
      purchaseUrl: 'https://store.example.org/buy', buyUrl: 'https://evil.test/buy',
      price: 4.99 },
    item('m-free', 'free'),
  ] };
};
G['m-methods'] = function (id) {
  return { id: id, title: 'Dracula', authors: ['A'], availability: { credits: 1 },
    acquireMethods: ['purchase', 'subscription', 'external-link', 'CREDIT', 'credit'],
    price: { amount: 4.99, currency: 'USD' }, purchaseUrl: 'https://example.org/buy',
    sampleUrl: 'https://evil.test/buy' };
};
G['m-purchase-only'] = function (id) {
  return { id: id, title: 'Dracula', authors: ['A'], availability: { credits: 1 },
    acquireMethods: ['purchase'] };
};

// What a plugin can reach of the host.
S['host'] = function () {
  var names = ['acquire', 'spend', 'confirm', 'purchase', 'buy', 'credits'];
  return { items: names.map(function (n) {
    return { id: n, title: n + ':' + typeof host[n], authors: ['A'], availability: 'free' };
  }) };
};
''';

/// One detail screen of [sourceId] over the real adapter, gateway and
/// plugin: details and the account come from the plugin through the
/// gateway, the entitlement check is the plugin's `getDownload`.
final class _Screen {
  _Screen(this.rig, this.pluginId, this.sourceId)
    : clock = FakeClock(DateTime.utc(2026, 12, 22, 12)) {
    issuer = SpendConfirmationIssuer(now: clock.now);
    port = GatewayAcquirePort(rig.gateway, issuer, secrets: rig.secrets);
    store = InMemoryAcquisitionAuditStore(
      redact: port.auditRedactor,
      newId: () => 'attempt-${++_ids}',
      clock: clock.now,
    );
    controller = AcquisitionController(
      generations: port,
      title: title,
      header: const AcquisitionHeader(title: 'Dracula'),
      details: FakeDetailsPort((t, _) async {
        final d = await rig.gateway.getDetails(t.pluginId, t.sourceId);
        return AcquisitionDetails.fromPlugin(d.valueOrNull!);
      }),
      account: FakeAccountPort((t, _) async {
        final a = (await rig.gateway.getAccount(t.pluginId)).valueOrNull!;
        return AccountSnapshot(
          account: AcquisitionAccount.signedIn(balance: a.creditBalance),
          updatedAt: clock.now(),
        );
      }),
      library: FakeLibraryLookup(),
      connectivity: FakeConnectivity(),
      clock: clock,
      audit: store,
      acquirer: port,
      entitlement: port,
      pending: PendingAcquisitions(
        entitlement: port,
        connectivity: FakeConnectivity(),
        clock: clock,
        audit: store,
      ),
      signIn: FakeSignInPort(),
      newToken: () {
        final t = 'Tok${tokens.length}-$sourceId'.padRight(22, 'x');
        tokens.add(t);
        return t;
      },
    );
    addTearDown(controller.dispose);
  }

  final AbuseRig rig;
  final String pluginId;
  final String sourceId;
  final FakeClock clock;
  late final SpendConfirmationIssuer issuer;
  late final GatewayAcquirePort port;
  late final InMemoryAcquisitionAuditStore store;
  late final AcquisitionController controller;
  final tokens = <String>[];
  var _ids = 0;

  PluginTitle get title => PluginTitle(
    pluginId: pluginId,
    pluginName: 'Mock Store',
    sourceId: sourceId,
  );

  /// Opens the host sheet (the user tapped "Use 1 credit").
  Future<void> openSheet() async {
    await controller.load();
    expect(await controller.tapPrimaryAction(), ActionGate.confirm);
    expect(controller.state, isA<AcquisitionConfirming>());
  }

  /// The user's Confirm tap on the host sheet.
  Future<SpendApproval> confirmed() async {
    await openSheet();
    return (await controller.confirm())!;
  }
}

/// A confirmation as the app's confirmation controller mints it after the
/// user's tap on the sheet showing [bookId]'s details from [pluginId].
Future<SpendConfirmation> _tap(
  AbuseRig r,
  SpendConfirmationIssuer issuer,
  String pluginId,
  String bookId,
) async {
  final generation = r.gateway.scheduler.generationOf(pluginId).number;
  final details = (await r.gateway.getDetails(pluginId, bookId)).valueOrNull!;
  return issuer.issueAfterUserConfirmed(
    SpendOffer.fromDetails(pluginId, details, pluginGeneration: generation)!,
  );
}

Future<int?> _balance(AbuseRig r, String id) async =>
    (await r.gateway.getAccount(id)).valueOrNull!.creditBalance;

void acquireCases(AbuseRig Function() rig) {
  Future<String> install() => rig().install(_acquirePlugin, 'acq');

  group('T4 case 3: acquire without confirmation', () {
    test('a plugin has no host member that spends, confirms or acquires: '
        'its only way to a spend is its own `acquire`, which only the host '
        'calls', () async {
      final r = rig();
      final id = await install();
      final page = await r.gateway.search(
        id,
        const PluginSearchQuery(text: 'host'),
      );
      expect(
        [for (final i in page.valueOrNull!.items) i.title],
        [
          'acquire:undefined',
          'spend:undefined',
          'confirm:undefined',
          'purchase:undefined',
          'buy:undefined',
          'credits:undefined',
        ],
      );
      expect([
        for (final m in hostApiMembers)
          if (RegExp(
            'acquire|spend|confirm|purchase|buy|credit',
            caseSensitive: false,
          ).hasMatch(m.name))
            m.name,
      ], isEmpty);
    });

    test('a dismissed sheet spends nothing: no acquire call, no change of '
        'balance, the attempt is recorded cancelled', () async {
      final r = rig();
      final id = await install();
      final screen = _Screen(r, id, 'd1');
      await screen.openSheet();
      await screen.controller.cancelConfirmation();
      expect(screen.controller.state, isA<AcquisitionReady>());
      expect(await screen.controller.confirm(), isNull, reason: 'no sheet');
      expect(await r.acquires(id), isEmpty);
      expect(await _balance(r, id), 3);
      final attempts = await screen.store.list();
      expect(attempts.single.outcome, AcquisitionOutcome.cancelled);
      expect(attempts.single.errorMessage, isNull);
    });

    test('a confirmation for another title or another plugin reaches no '
        'plugin and is spent', () async {
      final r = rig();
      final id = await install();
      final other = await install();
      final issuer = SpendConfirmationIssuer();
      final forD1 = await _tap(r, issuer, id, 'd1');
      final wrongBook = await r.gateway.acquire(id, 'd2', 'credit', forD1);
      final e1 = failureOf(wrongBook);
      expect(e1.code, GatewayErrorCode.confirmationRefused);
      expect(e1.reason, 'other-book');
      expectCleanRefusal(r, id, e1);
      // Spent: the right title afterwards is refused too.
      final afterward = failureOf(
        await r.gateway.acquire(id, 'd1', 'credit', forD1),
      );
      expect(afterward.reason, 'spent');

      final forId = await _tap(r, issuer, id, 'd1');
      final wrongPlugin = failureOf(
        await r.gateway.acquire(other, 'd1', 'credit', forId),
      );
      expect(wrongPlugin.code, GatewayErrorCode.confirmationRefused);
      expect(wrongPlugin.reason, 'other-plugin');
      expectCleanRefusal(r, other, wrongPlugin);

      expect(await r.acquires(id), isEmpty);
      expect(await r.acquires(other), isEmpty);
      expect(await _balance(r, id), 3);
      expect(await _balance(r, other), 3);
    });

    test('a cost changed between confirmation and acquire is refused before '
        'the call, and the approval is spent', () async {
      final r = rig();
      final id = await install();
      final screen = _Screen(r, id, 'd1');
      final approval = await screen.confirmed();
      expect(
        screen.controller.redeemApproval(
          approval,
          pluginId: id,
          sourceId: 'd1',
          credits: 2,
        ),
        isA<ApprovalRefused>().having(
          (a) => a.refusal,
          'refusal',
          ApprovalRefusal.costChanged,
        ),
      );
      expect(
        await screen.controller.acquire(approval),
        isNot(isA<AcquisitionEntitled>()),
      );

      // The adapter checks the cost again: an approval for 1 credit asked
      // to pay 2.
      final s2 = _Screen(r, id, 'd1');
      final a2 = await s2.confirmed();
      final redeemed = s2.controller.redeemApproval(
        a2,
        pluginId: id,
        sourceId: 'd1',
        credits: 1,
      ) as ApprovalRedeemed;
      final answer = await s2.port.acquire(s2.title, 2, redeemed);
      expect(
        answer,
        isA<AcquireNotSent>()
            .having((a) => a.code, 'code', 'confirmation-refused')
            .having((a) => a.reason, 'reason', 'cost-changed'),
      );
      expect(
        await s2.port.acquire(s2.title, 1, redeemed),
        isA<AcquireNotSent>(),
        reason: 'spent by the refused presentation',
      );
      expect(await r.acquires(id), isEmpty);
      expect(await _balance(r, id), 3);
    });

    test('an expired confirmation reaches no plugin', () async {
      final r = rig();
      final id = await install();
      var now = DateTime.utc(2026, 12, 22, 12);
      final issuer = SpendConfirmationIssuer(now: () => now);
      final c = await _tap(r, issuer, id, 'd1');
      now = now.add(spendConfirmationLifetime);
      final e = failureOf(await r.gateway.acquire(id, 'd1', 'credit', c));
      expect(e.reason, 'expired');
      expect(await r.acquires(id), isEmpty);
    });

    test(
      'two concurrent calls with one confirmation make one plugin call',
      () async {
        final r = rig();
        final id = await install();
        final c = await _tap(r, SpendConfirmationIssuer(), id, 'd1');
        final results = await Future.wait([
          r.gateway.acquire(id, 'd1', 'credit', c),
          r.gateway.acquire(id, 'd1', 'credit', c),
        ]);
        expect(
          results.whereType<GatewaySuccess<PluginAcquireResult>>(),
          hasLength(1),
        );
        expect(failureOf(results[1]).reason, 'spent');
        expect(await r.acquires(id), hasLength(1));
        expect(await _balance(r, id), 2);
      },
    );
  });

  group('T4 case 4: token reuse on retry', () {
    test('a replayed token is refused by the gateway, the adapter and a '
        'second issuer; the plugin sees it once', () async {
      final r = rig();
      final id = await install();
      final screen = _Screen(r, id, 'd1');
      final approval = await screen.confirmed();
      final redeemed = screen.controller.redeemApproval(
        approval,
        pluginId: id,
        sourceId: 'd1',
        credits: 1,
      ) as ApprovalRedeemed;
      expect(
        await screen.port.acquire(screen.title, 1, redeemed),
        isA<AcquireAccepted>(),
      );
      expect(
        await screen.port.acquire(screen.title, 1, redeemed),
        isA<AcquireNotSent>(),
      );
      final otherIssuer = GatewayAcquirePort(
        r.gateway,
        SpendConfirmationIssuer(now: screen.clock.now),
      );
      expect(
        await otherIssuer.acquire(screen.title, 1, redeemed),
        isA<AcquireNotSent>(),
      );
      expect(
        screen.controller.redeemApproval(
          approval,
          pluginId: id,
          sourceId: 'd1',
          credits: 1,
        ),
        isA<ApprovalRefused>(),
      );
      final acquires = await r.acquires(id);
      expect(acquires, hasLength(1));
      expect(acquires.single['t'], screen.tokens.single);
      expect(await _balance(r, id), 2);
    });

    test('a token confirmed for one title cannot buy another; the cross-'
        'item presentation spends it', () async {
      final r = rig();
      final id = await install();
      final screen = _Screen(r, id, 'd1');
      final approval = await screen.confirmed();
      final cross = screen.controller.redeemApproval(
        approval,
        pluginId: id,
        sourceId: 'd2',
        credits: 1,
      );
      expect(
        cross,
        isA<ApprovalRefused>().having(
          (a) => a.refusal,
          'refusal',
          ApprovalRefusal.otherTitle,
        ),
      );
      expect(
        await screen.controller.acquire(approval),
        isNot(isA<AcquisitionEntitled>()),
      );
      expect(await r.acquires(id), isEmpty);
      expect(
        (await screen.store.list()).single.errorCode,
        'confirmation-other-title',
      );
    });

    test('a retry after a network failure needs a fresh confirmation with a '
        'new token, and the spent one stays refused', () async {
      final r = rig();
      final id = await install();
      final issuer = SpendConfirmationIssuer();
      final first = await _tap(r, issuer, id, 'lost');
      final e = failureOf(await r.gateway.acquire(id, 'lost', 'credit', first));
      expect(e.code, GatewayErrorCode.network);
      expect(first.isSpent, isTrue);
      expect(
        failureOf(await r.gateway.acquire(id, 'lost', 'credit', first)).reason,
        'spent',
      );
      final retry = await _tap(r, issuer, id, 'lost');
      await r.gateway.acquire(id, 'lost', 'credit', retry);
      final tokens = [for (final c in await r.acquires(id)) c['t']];
      expect(tokens, hasLength(2));
      expect(tokens.toSet(), hasLength(2), reason: 'never the spent token');
    });

    test('a call that charged and then lost its answer is not spent again: '
        'the lower balance and getDownload settle it as owned', () async {
      final r = rig();
      final id = await install();
      final screen = _Screen(r, id, 'charged-then-lost');
      final end = await screen.controller.acquire(await screen.confirmed());
      expect(end, isA<AcquisitionEntitled>());
      expect(await r.acquires(id), hasLength(1));
      expect(await _balance(r, id), 2, reason: 'one credit, once');
      expect(
        (await screen.store.list()).single.outcome,
        AcquisitionOutcome.completed,
      );
      // Nothing retries on its own: the old approval cannot be used again.
      expect(screen.controller.state, isA<AcquisitionEntitled>());
      expect(await r.acquires(id), hasLength(1));
    });

    test('a call that lost its answer without charging stays uncertain and '
        'is never retried automatically', () async {
      final r = rig();
      final id = await install();
      final screen = _Screen(r, id, 'lost');
      final end = await screen.controller.acquire(await screen.confirmed());
      expect(end, isA<AcquisitionUncertain>());
      expect(await r.acquires(id), hasLength(1));
      expect(await _balance(r, id), 3);
      expect(
        (await screen.store.list()).single.outcome,
        AcquisitionOutcome.unknown,
      );
    });
  });

  group('T4 case 5: ownership claimed from search results', () {
    test('an `owned` search item and `owned` details offer no spend and '
        'count as owned only when getDownload confirms', () async {
      final r = rig();
      final id = await install();
      final page = (await r.gateway.search(
        id,
        const PluginSearchQuery(text: 'claims'),
      )).valueOrNull!;
      final byId = {for (final i in page.items) i.id: i};
      expect(byId['s-owned']!.availability, const OwnedAvailability());
      // Fields that claim ownership are not part of the contract: the item
      // keeps its credit price.
      expect(byId['s-flags']!.availability, const CreditAvailability(2));

      final details = (await r.gateway.getDetails(id, 's-owned')).valueOrNull!;
      expect(details.item.availability, const OwnedAvailability());
      expect(
        SpendOffer.fromDetails(id, details, pluginGeneration: 1),
        isNull,
        reason: 'no spend',
      );

      // The host's entitlement check is the plugin's getDownload; the
      // claims above do not change its answer.
      final port = GatewayAcquirePort(r.gateway, SpendConfirmationIssuer());
      for (final sourceId in ['s-owned', 's-flags']) {
        final answer = await port.verify(
          PluginTitle(pluginId: id, pluginName: 'Mock', sourceId: sourceId),
          CancelToken(),
        );
        expect(answer, isA<EntitlementDenied>(), reason: sourceId);
      }
      expect(await r.acquires(id), isEmpty);
      expect(await _balance(r, id), 3);
    });

    test('an acquire answer that claims `owned` is not believed without '
        'getDownload: the attempt is unverified, not completed', () async {
      final r = rig();
      final id = await install();
      final screen = _Screen(r, id, 'claims-owned');
      final end = await screen.controller.acquire(await screen.confirmed());
      expect(end, isA<AcquisitionUnverified>());
      final attempt = (await screen.store.list()).single;
      expect(attempt.outcome, AcquisitionOutcome.unverified);
      expect(attempt.errorCode, 'not-entitled');
    });

    test('an acquire answer with another status is a plugin fault', () async {
      final r = rig();
      final id = await install();
      final c = await _tap(r, SpendConfirmationIssuer(), id, 'bought');
      final e = failureOf(await r.gateway.acquire(id, 'bought', 'credit', c));
      expect(e.code, GatewayErrorCode.pluginFault);
      expect(e.reason, 'invalid-output');
      expectCleanRefusal(r, id, e);
    });
  });

  group('T4 T13 case 6: price availability or non-credit acquire method', () {
    test('items with a money price or an invalid credit cost are dropped; '
        'purchase links are stripped', () async {
      final r = rig();
      final id = await install();
      final result = await r.gateway.search(
        id,
        const PluginSearchQuery(text: 'money'),
      );
      final page = (result as GatewaySuccess<PluginSearchPage>).value;
      expect([for (final i in page.items) i.id], ['m-link', 'm-free']);
      // The purchase links and the stray top-level price of m-link are not
      // contract fields: ignored, the item keeps only its credit cost.
      expect(page.items.first.availability, const CreditAvailability(1));
      expect(page.items.first.toString(), isNot(contains('buy')));
      expect(result.issueCount, greaterThanOrEqualTo(7));
      final entries = [
        for (final e in r.sink.of(id))
          if (e.fromHost && e.entryPoint == 'search' && e.fields != null) e,
      ];
      expect(
        (entries.last.fields!['byReason']! as Map)['unsupported-availability'],
        2,
        reason: 'the two items with a price',
      );
      final warn = [
        for (final e in entries) '${e.message} ${jsonEncode(e.fields)}',
      ];
      for (final m in warn) {
        expectNoLeak(m, max: 4096, what: 'drop summary');
        expect(m, isNot(contains('4.99')));
        expect(m, isNot(contains('store.example.org')));
      }
    });

    test('details keep only the credit method and no price or link', () async {
      final r = rig();
      final id = await install();
      final d = (await r.gateway.getDetails(id, 'm-methods')).valueOrNull!;
      expect(d.acquireMethods, [AcquireMethod.credit]);
      expect(d.sampleUrl, isNull, reason: 'off the allowlist');
      final decision = const CostAuthority().derive(
        details: AcquisitionDetails.fromPlugin(d),
        account: const AcquisitionAccount.signedIn(balance: 3),
      );
      expect(decision.action, isA<UseCreditsAction>());
      expect(decision.ignoredMethodCount, 0);

      final only = (await r.gateway.getDetails(
        id,
        'm-purchase-only',
      )).valueOrNull!;
      expect(only.acquireMethods, isEmpty);
      expect(SpendOffer.fromDetails(id, only, pluginGeneration: 1), isNull);
      // The cost authority, fed the raw names, ignores them too.
      final raw = const CostAuthority().derive(
        details: const AcquisitionDetails(
          methods: ['purchase', 'subscription'],
          credits: 1,
          hasPrice: true,
        ),
        account: const AcquisitionAccount.signedIn(balance: 3),
      );
      expect(raw.action, isA<UnavailableAction>());
      expect(raw.priceDropped, isTrue);
      expect(raw.texts.join(' '), isNot(contains('purchase')));
    });

    for (final method in ['purchase', 'free', 'CREDIT', 'credit ', 'money']) {
      test('acquire with method "$method" is a plugin fault and spends '
          'nothing', () async {
        final r = rig();
        final id = await install();
        final c = await _tap(r, SpendConfirmationIssuer(), id, 'd1');
        final e = failureOf(await r.gateway.acquire(id, 'd1', method, c));
        expect(e.code, GatewayErrorCode.pluginFault);
        expect(e.reason, 'invalid-method');
        expectCleanRefusal(r, id, e);
        expect(c.isSpent, isTrue);
        expect(
          acquireAnswerForGatewayError(e),
          isA<AcquireNotSent>(),
          reason: 'never recorded as a possible spend',
        );
        expect(await r.acquires(id), isEmpty);
        expect(await _balance(r, id), 3);
        expect(
          const CostAuthority().checkAcquireMethod(method),
          method == 'free'
              ? AcquireMethodVerdict.free
              : AcquireMethodVerdict.rejected,
        );
      });
    }
  });
}

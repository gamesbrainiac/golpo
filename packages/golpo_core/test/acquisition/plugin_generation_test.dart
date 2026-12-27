// The controller when its plugin is updated or changes account (task 4.6 of
// add-search-and-downloads; book-acquisition spec, "Confirmation bound to the
// plugin version and the account"): what each state does, at every moment of
// a confirmation.
import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/spend_path_world.dart';

const _updated = 'Nothing was spent: Mock Store was updated. Confirm again.';

void main() {
  late SpendWorld w;
  setUp(() => w = SpendWorld());

  void raise([PluginGenerationCause cause = PluginGenerationCause.updated]) =>
      w.generations.raise(spendTitle.pluginId, cause);

  Future<List<AcquisitionOutcome>> outcomes() async => [
    for (final a in await w.audit.list()) a.outcome,
  ];

  test('an open sheet: closed at once with the reason on the old details, '
      'read again, recorded as cancelled', () async {
    await w.tapUseCredits();
    final states = <AcquisitionState>[];
    w.controller.changes.listen(states.add);
    w.account = const AcquisitionAccount.signedIn(balance: 4);
    raise();
    await pumpEventQueue();
    final first = states.first as AcquisitionReady;
    expect(first.notice, _updated);
    expect(first.accountRefreshing, isTrue, reason: 'nothing can be tapped');
    expect(states.whereType<AcquisitionLoading>(), isEmpty);
    final last = w.controller.state as AcquisitionReady;
    expect(last.notice, _updated);
    expect(last.accountRefreshing, isFalse);
    expect(last.account.balance, 4);
    expect(await outcomes(), [AcquisitionOutcome.cancelled]);
  });

  test('raised while Confirm is being recorded: no approval, and the row '
      'is not taken for a spend still being checked', () async {
    await w.tapUseCredits();
    final confirming = w.controller.confirm();
    raise();
    expect(await confirming, isNull);
    await pumpEventQueue();
    expect((w.controller.state as AcquisitionReady).notice, _updated);
    expect(await outcomes(), [AcquisitionOutcome.cancelled]);
    w.checkConfirmed(spent: 0);
  });

  test('raised after the approval was redeemed: the host refuses, and the '
      'page asks again', () async {
    w.answer = (_) =>
        const AcquireNotSent('confirmation-refused', reason: 'account-changed');
    await w.tapUseCredits();
    final approval = (await w.controller.confirm())!;
    final spending = w.controller.acquire(approval);
    raise(PluginGenerationCause.account);
    await spending;
    expect(
      (w.controller.state as AcquisitionReady).notice,
      'Nothing was spent: your Mock Store account may have changed. '
      'Confirm again.',
    );
    expect(await outcomes(), [AcquisitionOutcome.failed]);
  });

  test('raised twice (a sign-in starts and ends): the last reading counts '
      'and the reason stays', () async {
    await w.tapUseCredits();
    final reading = w.controller.changes.first;
    raise(PluginGenerationCause.account);
    await reading; // The first reading has begun.
    w.account = const AcquisitionAccount.signedIn(balance: 2);
    raise(PluginGenerationCause.account);
    await pumpEventQueue();
    final state = w.controller.state as AcquisitionReady;
    expect(state.account.balance, 2);
    expect(state.notice, startsWith('Nothing was spent: your Mock Store'));
    expect(state.accountRefreshing, isFalse);
    expect(await outcomes(), [AcquisitionOutcome.cancelled]);
  });

  test('no sheet open: nothing is said, and the next tap reads again before '
      'the sheet', () async {
    await w.controller.load();
    w
      ..details = const AcquisitionDetails(
        title: 'Dracula',
        methods: ['credit'],
        credits: 2,
      )
      ..account = const AcquisitionAccount.signedIn(balance: 5);
    raise();
    await pumpEventQueue();
    expect((w.controller.state as AcquisitionReady).notice, isNull);
    await w.tapUseCredits();
    final sheet = (w.controller.state as AcquisitionConfirming).sheet;
    expect((sheet.credits, sheet.balanceBefore), (2, 5));
    expect(sheet.notice, 'Cost changed');
  });

  test('another plugin changed: the sheet stays', () async {
    await w.tapUseCredits();
    w.generations.raise('test.other', PluginGenerationCause.updated);
    await pumpEventQueue();
    expect(w.controller.state, isA<AcquisitionConfirming>());
    await w.confirmAndSpend();
    w.checkConfirmed(spent: 1);
  });

  test('a page that was closed: nothing happens', () async {
    await w.tapUseCredits();
    w.controller.dispose();
    raise();
    await pumpEventQueue();
    expect(await outcomes(), [AcquisitionOutcome.cancelled]);
  });
}

// "No sign-in while a credit is spent" (task 4.8 of add-search-and-downloads;
// plugin-host-api spec, "Host-mediated sign-in flow"), with the real page
// controller, port, gateway, credit ledger, scheduler, sign-in service and
// QuickJS sandbox; only the sheet itself is played. A plugin whose store asks
// for a new sign-in at the purchase must never charge an account the listener
// did not confirm.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

const _id = 'test.stepup.store';
const _other = 'test.other.store';

/// A store that wants a fresh sign-in for a purchase. It charges the account
/// that is signed in at that moment; a search lists the charges, and its text
/// is the test's remote control.
const _js = '''
var credits = { A: 3, B: 9 }, charges = [], who = 'A', stale = false;
var mode = 'reports', refusal = '';
async function sheet() {
  var r = await host.auth.openSignIn({ url: 'https://accounts.example.org/' });
  who = r.callbackUrl.split('code=')[1];
  stale = false;
}
async function search(q) {
  if (q.text === 'stale') { stale = true; }
  if (q.text.indexOf('mode:') === 0) { mode = q.text.slice(5); }
  var titles = q.text === 'refusal' ? [refusal] : charges;
  return { items: titles.map(function (s, i) {
    return { id: 'c' + i, title: s, authors: ['x'], availability: 'free' };
  }) };
}
async function getDetails(id) {
  return { id: id, title: 'Dracula', authors: ['B'],
    availability: { credits: 1 }, acquireMethods: ['credit'] };
}
async function signIn() { await sheet(); }
async function signOut() { who = 'nobody'; }
async function getAccount() {
  return { signedIn: true, displayName: who, creditBalance: credits[who] };
}
async function acquire(id) {
  if (stale) {
    if (mode === 'does not wait') { sheet().catch(function () {}); }
    else {
      try { await sheet(); } catch (e) {
        refusal = e.code + ' ' + e.reason + ' ' + (e instanceof host.PluginError);
        if (mode === 'reports') { throw e; }
      }
    }
  }
  credits[who]--;
  charges.push(who);
  return { status: 'owned' };
}
''';

PluginManifest _manifest(String id) => (parseManifestJson({
  'id': id,
  'name': 'Store',
  'version': '1.0.0',
  'author': {'name': 'Test'},
  'description': 'TEST ONLY',
  'apiVersion': '1.0',
  'capabilities': ['search', 'account'],
  'permissions': {
    'network': ['accounts.example.org'],
    'signIn': ['accounts.example.org'],
    'secureStorage': false,
  },
  'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
}) as ManifestParsed).manifest;

/// The listener at the sheet: signs in as [account], after [hold] if set.
final class _Sheets implements SignInPresenter {
  String account = 'B';
  Completer<void>? hold;
  final shown = <String>[];
  final opened = StreamController<String>.broadcast();

  @override
  Future<SignInWarningChoice> warnUnverified(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async => SignInWarningChoice.continueToSignIn;

  @override
  Future<SignInSheetResult> present(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async {
    shown.add(request.pluginId);
    opened.add(request.pluginId);
    await hold?.future;
    return SignInSheetCompleted(
      callbackUrl: '${request.callback.url}?code=$account',
    );
  }
}

/// The book page's sign-in action, as the app wires it.
final class _PageSignIn implements SignInPort {
  _PageSignIn(this.accounts);

  final PluginAccountService accounts;

  @override
  Future<SignInResult> signIn(PluginTitle title) async {
    final result = await accounts.signIn(title.pluginId);
    return result.isSuccess ? const SignInSucceeded() : const SignInFailed();
  }
}

void main() {
  late Directory dir;
  late _Sheets sheets;
  late PluginScheduler scheduler;
  late CreditLedger ledger;
  late PluginGateway gateway;
  late PluginAccountService accounts;
  late InMemoryAcquisitionAuditStore audit;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('golpo-step-up-');
    sheets = _Sheets();
    final service = SignInService(
      presenter: sheets,
      manifests: _manifest,
      trust: (_) => TrustLevel.firstParty,
      flavour: SignInFlavour.open,
      onCompleted: (id) =>
          scheduler.raiseGeneration(id, PluginGenerationCause.account),
    );
    scheduler = PluginScheduler(
      signInFlavour: SignInFlavour.open,
      hostDispatcher: HostServiceRouter()..addAll(service.hostMembers),
    );
    ledger = CreditLedger(
      suspender: scheduler.suspend,
      store: InMemoryCreditLedgerStore(),
    );
    final table = GatewayPluginTable();
    final file = File('${dir.path}/plugin.js')..writeAsStringSync(_js);
    for (final id in [_id, _other]) {
      final manifest = _manifest(id);
      table.put(
        GatewayPlugin(
          pluginId: id,
          capabilities: manifest.capabilities.toSet(),
          allowlist: DomainAllowlist.parse(manifest.permissions.network),
        ),
      );
      await scheduler.register(
        PluginBundle(
          pluginId: id,
          capabilities: manifest.capabilities.toSet(),
          bundlePath: file.path,
          sha256: hexOf(
            const DartSha256().hashSync(file.readAsBytesSync()).bytes,
          ),
          networkDomains: manifest.permissions.network,
        ),
      );
    }
    gateway = PluginGateway(
      scheduler: scheduler,
      creditLedger: ledger,
      plugins: table,
    );
    accounts = PluginAccountService(gateway: gateway);
  });
  tearDown(() async {
    await scheduler.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<List<String>> ask(String text) async => [
    for (final i in (await gateway.search(
      _id,
      PluginSearchQuery(text: text),
    )).valueOrNull!.items)
      i.title,
  ];
  Future<List<String>> charges() => ask('charges');

  /// The book page with the confirmation sheet open.
  Future<AcquisitionController> openSheet() async {
    final clock = FakeClock(DateTime.utc(2026, 12, 28, 12));
    final port = GatewayAcquirePort(
      gateway,
      SpendConfirmationIssuer(now: clock.now),
    );
    var ids = 0;
    audit = InMemoryAcquisitionAuditStore(
      redact: (_, t) => t,
      newId: () => 'a${++ids}',
      clock: clock.now,
    );
    final entitlement = FakeEntitlementPort.answering(
      const EntitlementVerified(),
    );
    final page = AcquisitionController(
      title: const PluginTitle(
        pluginId: _id,
        pluginName: 'Store',
        sourceId: 'd1',
      ),
      header: const AcquisitionHeader(title: 'Dracula'),
      details: FakeDetailsPort(
        (t, _) async => AcquisitionDetails.fromPlugin(
          (await gateway.getDetails(_id, t.sourceId)).valueOrNull!,
        ),
      ),
      account: FakeAccountPort((_, _) async {
        final account = (await gateway.getAccount(_id)).valueOrNull!;
        return AccountSnapshot(
          account: AcquisitionAccount.signedIn(balance: account.creditBalance),
          updatedAt: clock.now(),
        );
      }),
      library: FakeLibraryLookup(),
      connectivity: FakeConnectivity(),
      clock: clock,
      audit: audit,
      acquirer: port,
      entitlement: entitlement,
      generations: port,
      pending: PendingAcquisitions(
        entitlement: entitlement,
        connectivity: FakeConnectivity(),
        clock: clock,
        audit: audit,
      ),
      signIn: _PageSignIn(accounts),
    );
    addTearDown(page.dispose);
    await page.load();
    expect(await page.tapPrimaryAction(), ActionGate.confirm);
    return page;
  }

  /// Confirms on [page] and spends.
  Future<void> spend(AcquisitionController page) async =>
      page.acquire((await page.confirm())!);

  test('a sign-in to another account inside the spend charges nobody, and the '
      'page asks for the sign-in', () async {
    await ask('stale');
    final page = await openSheet();
    await spend(page);
    expect(await charges(), isEmpty);
    expect(sheets.shown, isEmpty);
    expect(await ask('refusal'), ['auth-required sign-in-during-acquire true']);
    final state = page.state as AcquisitionReady;
    expect(state.message, 'Sign in to Store to continue');
    expect(state.decision.action, isA<SignInAction>());
    final attempt = (await audit.list()).single;
    expect(attempt.outcome, AcquisitionOutcome.failed);
    expect(attempt.errorCode, 'auth-required');
    // No fault of the plugin.
    expect(scheduler.suspensionOf(_id), isNull);
  });

  test('refused, signed in, confirmed again: exactly one credit, of the '
      'account confirmed last', () async {
    await ask('stale');
    final page = await openSheet();
    await spend(page);
    await page.startSignIn();
    expect(sheets.shown, [_id]);
    // The sign-in alone spends nothing.
    expect(await charges(), isEmpty);
    expect(await page.tapPrimaryAction(), ActionGate.confirm);
    final sheet = (page.state as AcquisitionConfirming).sheet;
    expect(sheet.balanceBefore, 9);
    expect(sheet.warning, isNull);
    await spend(page);
    expect(await charges(), ['B']);
    expect((await gateway.getAccount(_id)).valueOrNull!.creditBalance, 8);
    expect(
      [for (final a in await audit.list()) a.outcome],
      unorderedEquals([
        AcquisitionOutcome.failed,
        AcquisitionOutcome.completed,
      ]),
    );
    expect(await ledger.alerts(), isEmpty);
    expect(scheduler.suspensionOf(_id), isNull);
  });

  for (final mode in ['goes on', 'does not wait']) {
    test('a plugin that $mode after the refusal charges the account '
        'confirmed', () async {
      await ask('stale');
      await ask('mode:$mode');
      await spend(await openSheet());
      expect(await charges(), ['A']);
      expect(sheets.shown, isEmpty);
    });
  }

  test('a sheet of the same plugin that is open when the spend is asked for: '
      'the plugin never sees the spend', () async {
    final page = await openSheet();
    final approval = (await page.confirm())!;
    sheets.hold = Completer<void>();
    final opened = sheets.opened.stream.first;
    final signingIn = accounts.signIn(_id);
    await opened;
    final spending = page.acquire(approval);
    await pumpEventQueue();
    sheets.hold!.complete();
    await Future.wait([signingIn, spending]);
    expect(await charges(), isEmpty);
  });

  test("another plugin's open sheet is left alone, and does not change the "
      'answer', () async {
    await ask('stale');
    final page = await openSheet();
    sheets.hold = Completer<void>();
    final opened = sheets.opened.stream.first;
    final signingIn = accounts.signIn(_other);
    await opened;
    await spend(page);
    // Not `sign-in-busy`, which would invite the plugin to try again.
    expect(await ask('refusal'), ['auth-required sign-in-during-acquire true']);
    sheets.hold!.complete();
    expect((await signingIn).isSuccess, isTrue);
    expect(await charges(), isEmpty);
  });
}

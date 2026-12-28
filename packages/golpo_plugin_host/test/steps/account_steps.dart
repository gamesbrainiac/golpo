/// Steps of the account scenarios of the plugin-host-api entry-point features
/// (task PLG-423): the sign-in domain refusal and the callback address per
/// flavour (a real QuickJS plugin in a real [PluginRuntime] over the real
/// [SignInService] with a fake sheet), and the details, acquisition and
/// credit-monitoring scenarios (the conformance fixture plugin in a real
/// worker isolate, the real scheduler, gateway, account service, credit
/// ledger and fetch service, talking to the mock store on the hermetic TLS
/// harness).
///
/// Givens only record or prepare the world; the plugin runs in the When of
/// the scenario. Nothing here sets an expected answer: every Then reads the
/// real gateway result, the ledger, the scheduler or the store.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:cryptography/dart.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/acquisition/testing.dart'
    show
        FakeAccountPort,
        FakeConnectivity,
        FakeDetailsPort,
        FakeLibraryLookup,
        FakeSignInPort,
        InMemoryAcquisitionAuditStore;
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart' as core;
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../runtime/watchdog_test.dart' show FakeClock;
import '../support/https_harness.dart';
import '../support/mock_store.dart';
import 'host_object_steps.dart' show ScenarioSignInPresenter;

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

// ---------------------------------------------------------------------------
// Sign-in: a small plugin over the real sign-in service.

const _signInSource = r'''
async function signIn(url, cookies) {
  try {
    const r = await host.auth.openSignIn({ url: url, captureCookies: cookies });
    return { ok: true, callbackUrl: r.callbackUrl, cookies: r.cookies };
  } catch (e) {
    return { code: e.code, reason: e.reason };
  }
}
async function search() {
  const v = host.auth.callbackUrl;
  return { type: typeof v, value: v };
}
async function signOut() { return null; }
async function getAccount() { return null; }
async function acquire(url) { return signIn(url); }
async function getDetails() { return null; }
''';

const _defaultSignInDomain = 'accounts.example.org';

final class _Sig {
  _Sig(this.runtime, this.presenter, this.pluginId, this.flavour);

  final PluginRuntime runtime;
  final ScenarioSignInPresenter presenter;
  final String pluginId;
  final SignInFlavour flavour;

  /// What the plugin's `signIn` call settles with, once started.
  Future<Object?>? pending;
}

PluginManifest _signInManifest(
  String id,
  String name,
  List<String> signIn,
  List<String> network,
) {
  final parsed = parseManifestJson({
    'id': id,
    'name': name,
    'version': '1.0.0',
    'author': {'name': 'Test'},
    'description': 'TEST ONLY',
    'apiVersion': '1.0',
    'capabilities': ['search', 'account'],
    'permissions': {
      'network': <String>{...network, ...signIn}.toList(),
      'signIn': signIn,
      'secureStorage': false,
    },
    'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
  });
  if (parsed is! ManifestParsed) {
    fail('bad scenario manifest: ${(parsed as ManifestRejected).errors}');
  }
  return parsed.manifest;
}

SignInFlavour _flavourOf(ScenarioContext ctx) =>
    (ctx['acct.flavour'] as SignInFlavour?) ?? SignInFlavour.open;

Future<_Sig> _sig(ScenarioContext ctx) async {
  final existing = ctx['acct.sig'];
  if (existing is _Sig) return existing;
  final id = (ctx['acct.id'] as String?) ?? 'org.example.store';
  final name = (ctx['acct.name'] as String?) ?? 'Mock Store';
  final signIn =
      (ctx['acct.signIn'] as List<String>?) ?? const [_defaultSignInDomain];
  final network = (ctx['acct.network'] as List<String>?) ?? const [];
  final flavour = _flavourOf(ctx);
  final manifest = _signInManifest(id, name, signIn, network);
  final dir = Directory.systemTemp.createTempSync('golpo-account-steps-');
  addTearDown(() => dir.deleteSync(recursive: true));
  final file = File('${dir.path}/plugin.js')..writeAsStringSync(_signInSource);
  final presenter = ScenarioSignInPresenter();
  final service = SignInService(
    presenter: presenter,
    manifests: (pluginId) => pluginId == id ? manifest : null,
    trust: (_) => TrustLevel.firstParty,
    flavour: flavour,
  );
  final runtime = PluginRuntime(
    PluginBundle(
      pluginId: id,
      capabilities: {PluginCapability.search, PluginCapability.account},
      bundlePath: file.path,
      sha256: _sha(file.readAsBytesSync()),
      networkDomains: manifest.permissions.network,
    ),
    hostDispatcher: HostServiceRouter()..addAll(service.hostMembers),
    clock: FakeClock(),
    signInFlavour: flavour,
  );
  addTearDown(runtime.dispose);
  await runtime.load();
  final sig = _Sig(runtime, presenter, id, flavour);
  ctx['acct.sig'] = sig;
  return sig;
}

Future<Object?> _settle(Future<Object?> f) =>
    f.then<Object?>((v) => v, onError: (Object e) => e);

// ---------------------------------------------------------------------------
// Account: the conformance plugin, the mock store and the credit ledger.

const _pluginId = 'test.conformance.store';

/// The sign-in sheet behind the real [SignInService]: the system browser
/// after the user signed in at the store, back to the plugin's callback.
final class _SheetPresenter implements SignInPresenter {
  @override
  Future<SignInWarningChoice> warnUnverified(
    SignInSheetRequest request, {
    required Future<void> close,
  }) => throw StateError('a first-party plugin is never warned about');

  @override
  Future<SignInSheetResult> present(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async => SignInSheetCompleted(
    callbackUrl: '${request.callback.url}?code=$mockStoreSignInCode',
  );
}

final class _Calls extends PluginCallObserver {
  final started = <String>[];

  @override
  void callStarted(int callId, String entryPoint) => started.add(entryPoint);
}

final class _Lab {
  late final Directory dir;
  late final HttpsHarness https;
  late final MockStore store;
  late final LibraryDatabase db;
  late final PluginLogStore logs;
  late final PluginScheduler scheduler;
  late final PluginGateway gateway;
  late final PluginAccountService accounts;
  late final CreditLedger ledger;
  late final PluginManifest manifest;
  final issuer = SpendConfirmationIssuer();
  final calls = _Calls();
  var nextBook = 6;

  /// A 1-credit title nobody bought yet.
  String freshBook() => 'B${(nextBook++).toString().padLeft(3, '0')}';

  Future<void> dispose() async {
    await accounts.dispose();
    await ledger.dispose();
    await scheduler.dispose();
    await logs.dispose();
    await db.close();
    await https.close();
    dir.deleteSync(recursive: true);
  }
}

final class _Migrate implements MigrationContext {
  _Migrate(this.db);
  final LibraryDatabase db;

  @override
  Future<void> execute(String sql, [List<Object?> parameters = const []]) =>
      db.customStatement(sql, parameters);

  @override
  Future<List<Map<String, Object?>>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]) async => [for (final r in await db.customSelect(sql).get()) r.data];
}

Future<_Lab> _lab(ScenarioContext ctx) async {
  final existing = ctx['acct.lab'];
  if (existing is _Lab) return existing;
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final lab = _Lab();
  ctx['acct.lab'] = lab;
  lab.dir = Directory.systemTemp.createTempSync('golpo-account-lab-');
  final barrel = await Isolate.resolvePackageUri(
    Uri.parse('package:golpo_plugin_host/golpo_plugin_host.dart'),
  );
  final fixture = Directory.fromUri(
    barrel!.resolve('../test/fixtures/conformance/'),
  );
  final bundleFile = File('${fixture.path}/plugin.js');
  final manifestJson = jsonDecode(
    File('${fixture.path}/manifest.json').readAsStringSync(),
  ) as Map<String, Object?>;
  manifestJson['bundle'] = {
    'file': 'plugin.js',
    'sha256': _sha(bundleFile.readAsBytesSync()),
  };
  final manifest = (parseManifestJson(manifestJson) as ManifestParsed).manifest;
  lab.manifest = manifest;

  lab.https = await HttpsHarness.start();
  lab.store = MockStore(lab.https);
  lab.db = LibraryDatabase(NativeDatabase.memory());
  for (final step in pluginLibraryFeature().steps) {
    await step.apply(_Migrate(lab.db));
  }
  final secrets = InMemorySecretRegistry();
  lab.logs = PluginLogStore(lab.db, secrets: secrets);
  final kv = PluginStorageService(lab.db);
  final secure = PluginSecureStorageService(
    store: InMemorySecureKeyValueStore(),
    secrets: secrets,
  );
  final settings = PluginSettingsService(
    store: InMemoryPluginSettingsStore(),
    declarations: (id) => id == _pluginId ? manifest.settings : null,
  );
  final fetch = PluginFetchService(
    pluginId: _pluginId,
    client: lab.https.client(manifest.permissions.network),
    appVersion: '1.0.0',
    secrets: secrets,
  );
  final router = HostServiceRouter()
    ..addAll(kv.hostMembers)
    ..addAll(secure.handlers)
    ..addAll(settings.hostMembers)
    ..addAll({'fetch': fetch.handle})
    ..addAll(
      SignInService(
        presenter: _SheetPresenter(),
        manifests: (id) => id == _pluginId ? manifest : null,
        trust: (_) => TrustLevel.firstParty,
        flavour: SignInFlavour.open,
      ).hostMembers,
    );
  lab.scheduler = PluginScheduler(
    hostDispatcher: router,
    logSink: lab.logs,
    observerFor: (_) => lab.calls,
    beforeLoad: secure.preloadSecrets,
    signInFlavour: SignInFlavour.open,
  );
  await lab.scheduler.register(
    PluginBundle.fromManifest(manifest, bundlePath: bundleFile.path),
  );
  lab.ledger = CreditLedger(
    suspender: lab.scheduler.suspend,
    store: LibraryCreditLedgerStore(lab.db),
    logSink: lab.logs,
  );
  lab.gateway = PluginGateway(
    scheduler: lab.scheduler,
    plugins: GatewayPluginTable()..put(GatewayPlugin.fromManifest(manifest)),
    logSink: lab.logs,
    secrets: secrets,
    creditLedger: lab.ledger,
  );
  lab.accounts = PluginAccountService(
    gateway: lab.gateway,
    wipers: [PluginSessionWiper('secure-storage', secure.clear)],
  );
  addTearDown(lab.dispose);
  return lab;
}

/// A signed-in account whose balance the ledger has read: the baseline.
Future<_Lab> _signedInLab(ScenarioContext ctx, int credits) async {
  final lab = await _lab(ctx);
  lab.store.credits = credits;
  final signedIn = await lab.accounts.signIn(_pluginId);
  expect(signedIn.valueOrNull?.state, PluginAccountState.signedIn);
  final read = await lab.gateway.getAccount(_pluginId);
  expect(read.isSuccess, isTrue, reason: '$read');
  expect(await lab.ledger.baselineOf(_pluginId), credits);
  return lab;
}

String _pluginName(ScenarioContext ctx) =>
    (ctx['acct.name'] as String?) ?? 'Mock Store';

/// What the app's confirmation controller does after the user's tap on the
/// sheet: issues the one-use token for the offer the plugin's own details
/// describe.
Future<SpendConfirmation> _confirm(_Lab lab, String bookId) async {
  final generation = lab.gateway.scheduler.generationOf(_pluginId).number;
  final details = (await lab.gateway.getDetails(
    _pluginId,
    bookId,
  )).valueOrNull!;
  return lab.issuer.issueAfterUserConfirmed(
    SpendOffer.fromDetails(_pluginId, details, pluginGeneration: generation)!,
  );
}

Future<GatewayResult<PluginAcquireResult>> _acquire(
  _Lab lab,
  String bookId,
) async => lab.gateway.acquire(
  _pluginId,
  bookId,
  'credit',
  await _confirm(lab, bookId),
);

Future<List<CreditAlert>> _alerts(_Lab lab) =>
    lab.ledger.alerts(pluginId: _pluginId);

// ---------------------------------------------------------------------------
// Entry-point scenarios (PLG-414) on the same lab.

/// Whether the scenario runs on the account lab (the conformance plugin and
/// the mock store) rather than on a scripted plugin.
bool accountLabActive(ScenarioContext ctx) => ctx['acct.lab'] is _Lab;

/// A first-page search on the lab's plugin.
Future<GatewayResult<PluginSearchPage>> accountLabSearch(
  ScenarioContext ctx,
  String text,
) async {
  final lab = await _lab(ctx);
  return lab.gateway.search(_pluginId, PluginSearchQuery(text: text));
}

/// One detail screen of "B001" over the lab: the real acquisition controller
/// and the real [GatewayAcquirePort] over the real gateway, scheduler, fetch
/// service and mock store. Only the controller's details and account ports
/// are thin readers of the gateway (the app's own adapters live in `app/`).
final class _Screen {
  _Screen(this.lab) : clock = core.FakeClock(DateTime.now().toUtc()) {
    issuer = SpendConfirmationIssuer(now: clock.now);
    port = GatewayAcquirePort(lab.gateway, issuer);
    audit = InMemoryAcquisitionAuditStore(
      redact: port.auditRedactor,
      newId: () => 'attempt-${++_ids}',
      clock: clock.now,
    );
    controller = AcquisitionController(
      generations: port,
      title: title,
      header: const AcquisitionHeader(title: 'Dracula'),
      details: FakeDetailsPort((title, cancel) async {
        final details = (await lab.gateway.getDetails(
          _pluginId,
          title.sourceId,
        )).valueOrNull!;
        return AcquisitionDetails.fromPlugin(details);
      }),
      account: FakeAccountPort((title, cancel) async {
        final account = (await lab.gateway.getAccount(_pluginId)).valueOrNull!;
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
      entitlement: port,
      pending: PendingAcquisitions(
        entitlement: port,
        connectivity: FakeConnectivity(),
        clock: clock,
        audit: audit,
      ),
      signIn: FakeSignInPort(),
      newToken: () {
        final token = 'TokenForSpend${tokens.length + 1}'.padRight(22, 'x');
        tokens.add(token);
        return token;
      },
    );
    addTearDown(controller.dispose);
  }

  final _Lab lab;
  final core.FakeClock clock;
  late final SpendConfirmationIssuer issuer;
  late final GatewayAcquirePort port;
  late final InMemoryAcquisitionAuditStore audit;
  late final AcquisitionController controller;

  /// The confirmation tokens the controller minted, in order.
  final tokens = <String>[];
  var _ids = 0;

  PluginTitle get title => const PluginTitle(
    pluginId: _pluginId,
    pluginName: 'Mock Store',
    sourceId: 'B001',
  );

  /// Loads the screen and taps "Use 1 credit": the confirmation opens.
  Future<void> openConfirmation() async {
    await controller.load();
    expect(await controller.tapPrimaryAction(), ActionGate.confirm);
    expect(controller.state, isA<AcquisitionConfirming>());
  }
}

Future<_Screen> _screenOf(ScenarioContext ctx) async {
  final existing = ctx['acct.screen'];
  if (existing is _Screen) return existing;
  final screen = _Screen(await _lab(ctx));
  ctx['acct.screen'] = screen;
  return screen;
}

String _signInDomain(ScenarioContext ctx) =>
    ((ctx['acct.signIn'] as List<String>?) ?? const [_defaultSignInDomain])
        .first;

/// Starts the plugin's `signIn` on its sign-in domain, asking for the
/// scenario's cookie names, and waits until the sheet shows.
Future<_Sig> _startSignIn(ScenarioContext ctx) async {
  final sig = await _sig(ctx);
  sig.pending = _settle(
    sig.runtime.call('signIn', [
      'https://${_signInDomain(ctx)}/login',
      ctx['acct.capture'],
    ]),
  );
  await sig.presenter.waitForSheet();
  return sig;
}

Map<Object?, Object?> _signInResult(ScenarioContext ctx) {
  final result = ctx['acct.signIn.result'];
  expect(result, isA<Map<Object?, Object?>>(), reason: '$result');
  return result! as Map<Object?, Object?>;
}

void _registerEntryPointAccountSteps(StepRegistry registry) {
  registry
    // ----- Sign-in flow.
    ..define('an account plugin with the sign-in domain {string}', (ctx, args) {
      ctx['acct.signIn'] = [args[0]! as String];
    })
    ..define(
      'the user completes sign-in and the page redirects to the callback address with {string}',
      (ctx, args) async {
        final sig = await _startSignIn(ctx);
        final reached = '${sig.presenter.sheets.last.callback.url}${args[0]}';
        ctx['acct.reached'] = reached;
        sig.presenter.complete(reached);
        ctx['acct.signIn.result'] = await sig.pending;
      },
    )
    ..define('the promise resolves with that callback address', (ctx, args) {
      final result = _signInResult(ctx);
      expect(result['ok'], isTrue, reason: '$result');
      expect(result['callbackUrl'], ctx['acct.reached']);
    })
    ..define('the plugin never receives the typed username or password', (
      ctx,
      args,
    ) {
      // All the plugin got back is the address and the (here no) cookies:
      // the sheet's answer has no field for anything typed on the page.
      final result = _signInResult(ctx);
      expect(result.keys.toSet(), {'ok', 'callbackUrl', 'cookies'});
      expect(result['cookies'], isEmpty);
      expect(
        jsonEncode(result),
        jsonEncode({
          'ok': true,
          'callbackUrl': ctx['acct.reached'],
          'cookies': <Object?>[],
        }),
      );
    })
    ..define('the plugin asks to capture the cookie {string}', (ctx, args) {
      ctx['acct.capture'] = [args[0]! as String];
    })
    ..define('sign-in completes on its sign-in domain', (ctx, args) async {
      final sig = await _startSignIn(ctx);
      final domain = _signInDomain(ctx);
      final request = sig.presenter.sheets.last;
      sig.presenter.complete(
        '${request.callback.url}?code=abc',
        cookies: [
          SignInCapturedCookie(
            host: domain,
            name: 'session',
            value: 'session-value-1',
            domain: domain,
          ),
          // A cookie nobody asked for, and the asked one on another site:
          // neither may reach the plugin.
          SignInCapturedCookie(
            host: domain,
            name: 'tracker',
            value: 'tracker-value',
            domain: domain,
          ),
          const SignInCapturedCookie(
            host: 'elsewhere.example',
            name: 'session',
            value: 'other-site-value',
            domain: 'elsewhere.example',
          ),
        ],
      );
      ctx['acct.signIn.result'] = await sig.pending;
    })
    ..define('the result carries only the {string} cookie of that domain', (
      ctx,
      args,
    ) {
      final result = _signInResult(ctx);
      expect(result['ok'], isTrue, reason: '$result');
      final cookies = result['cookies']! as List<Object?>;
      expect(cookies, hasLength(1), reason: '$cookies');
      final cookie = cookies.single! as Map<Object?, Object?>;
      expect(cookie['name'], args[0]);
      expect(cookie['value'], 'session-value-1');
      expect(cookie['domain'], _signInDomain(ctx));
      expect(jsonEncode(result), isNot(contains('tracker')));
      expect(jsonEncode(result), isNot(contains('other-site-value')));
    })
    ..define('the plugin has opened its sign-in sheet', (ctx, args) async {
      await _startSignIn(ctx);
    })
    ..define('the plugin opens a sign-in while it spends a credit', (
      ctx,
      args,
    ) async {
      final sig = await _sig(ctx);
      ctx['acct.signIn.result'] = await sig.runtime.call('acquire', [
        'https://${_signInDomain(ctx)}/login',
      ]);
    })
    ..define('the user closes the sign-in sheet', (ctx, args) async {
      final sig = await _sig(ctx);
      sig.presenter.cancel();
      ctx['acct.signIn.result'] = await sig.pending;
    })
    ..define('the promise rejects with auth-required reason {string}', (
      ctx,
      args,
    ) {
      expect(ctx['acct.signIn.result'], {
        'code': 'auth-required',
        'reason': args[0],
      });
    })
    // ----- Details of a credit book, and an unknown id.
    ..define(
      'an account plugin whose details for {string} have a description, chapters and the acquire method {string}',
      (ctx, args) async {
        final book = mockCatalog.firstWhere((b) => b.id == args[0]);
        expect(book.credits, greaterThan(0));
        expect(args[1], 'credit');
        await _signedInLab(ctx, 3);
      },
    )
    ..define('the host receives the description and the chapter list', (
      ctx,
      args,
    ) {
      final d = _details(ctx);
      expect(d.description, isNotEmpty);
      expect(d.chapters, isNotEmpty);
    })
    ..define('the host receives the acquire methods {string}', (ctx, args) {
      expect([
        for (final m in _details(ctx).acquireMethods) m.wireName,
      ], (args[0]! as String).split(', '));
    })
    ..define('a plugin whose store no longer lists the id {string}', (
      ctx,
      args,
    ) async {
      await _lab(ctx);
      expect(mockCatalog.any((b) => b.id == args[0]), isFalse);
    })
    // ----- Host-confirmed acquisition: dismiss, retry, wrong method, search.
    ..define('the user dismisses the confirmation sheet', (ctx, args) async {
      final screen = await _screenOf(ctx);
      await screen.openConfirmation();
      await screen.controller.cancelConfirmation();
    })
    ..define('acquire is not called', (ctx, args) async {
      final lab = await _lab(ctx);
      final screen = await _screenOf(ctx);
      expect(screen.controller.state, isA<AcquisitionReady>());
      expect(lab.calls.started, isNot(contains('acquire')));
      expect(lab.store.acquireRequests, isEmpty);
      expect(lab.store.charges, isEmpty);
      expect(
        (await screen.audit.list()).single.outcome,
        AcquisitionOutcome.cancelled,
      );
    })
    ..define('an acquire call fails with network', (ctx, args) async {
      final lab = await _lab(ctx);
      final screen = await _screenOf(ctx);
      lab.store.failNext('/v1/books/B001/acquire', 503);
      await screen.openConfirmation();
      final approval = await screen.controller.confirm();
      expect(approval, isNotNull);
      ctx['acct.firstApproval'] = approval;
      final end = await screen.controller.acquire(approval!);
      expect(end, isA<AcquisitionUncertain>());
      expect(lab.calls.started.where((e) => e == 'acquire'), hasLength(1));
      expect(lab.store.charges, isEmpty);
    })
    ..define('the user taps {string}', (ctx, args) async {
      final label = args[0]! as String;
      expect(label, 'Try again', reason: 'only the retry action is driven');
      await (await _screenOf(ctx)).controller.retry();
    })
    ..define('the host shows the confirmation again', (ctx, args) async {
      final state = (await _screenOf(ctx)).controller.state;
      expect(state, isA<AcquisitionConfirming>());
      final sheet = (state as AcquisitionConfirming).sheet;
      expect(sheet.title, 'Dracula');
      expect(sheet.credits, 1);
      // A spend that may have happened is shown with the duplicate warning.
      expect(sheet.warning, isNotNull);
    })
    ..define(
      'the host calls acquire with a new confirmation token, never reusing the spent one',
      (ctx, args) async {
        final lab = await _lab(ctx);
        final screen = await _screenOf(ctx);
        final first = ctx['acct.firstApproval']! as SpendApproval;
        final approval = await screen.controller.confirm();
        expect(approval, isNotNull);
        // The spent approval can no longer be redeemed, by anyone.
        expect(
          screen.controller.redeemApproval(
            first,
            pluginId: _pluginId,
            sourceId: 'B001',
            credits: 1,
          ),
          isA<ApprovalRefused>(),
        );
        final end = await screen.controller.acquire(approval!);
        expect(end, isA<AcquisitionEntitled>());
        expect(screen.tokens, hasLength(2));
        expect(screen.tokens[1], isNot(screen.tokens[0]));
        expect(lab.calls.started.where((e) => e == 'acquire'), hasLength(2));
        // The only acquire the store saw carries the second token.
        expect(lab.store.acquireRequests.single.key, screen.tokens[1]);
        expect(lab.store.charges.single.bookId, 'B001');
      },
    )
    ..define(
      'the host attempts acquire with the id {string} and the method {string}',
      (ctx, args) async {
        final lab = await _lab(ctx);
        final id = args[0]! as String;
        final result = await lab.gateway.acquire(
          _pluginId,
          id,
          args[1]! as String,
          await _confirm(lab, id),
        );
        ctx['acct.acquire'] = result;
        ctx['ep.last'] = result;
      },
    )
    ..define('the call is rejected as a plugin-fault', (ctx, args) {
      final result = ctx['acct.acquire']! as GatewayResult<PluginAcquireResult>;
      expect(result, isA<GatewayFailure<PluginAcquireResult>>());
      expect(result.errorOrNull!.code, GatewayErrorCode.pluginFault);
      expect(result.errorOrNull!.reason, 'invalid-method');
    })
    ..define('no spend is recorded', (ctx, args) async {
      final lab = await _lab(ctx);
      expect(lab.calls.started, isNot(contains('acquire')));
      expect(lab.store.acquireRequests, isEmpty);
      expect(lab.store.charges, isEmpty);
      expect(lab.store.credits, 3);
      expect(await _alerts(lab), isEmpty);
    })
    ..define(
      'an account plugin {string} whose search claims {string} became owned although it was not owned before',
      (ctx, args) async {
        ctx['acct.name'] = args[0]! as String;
        final lab = await _signedInLab(ctx, 3);
        final book = mockCatalog.firstWhere((b) => b.title == args[1]);
        expect(lab.store.owned, isNot(contains(book.id)));
        lab.store.searchClaimsOwned.add(book.id);
        ctx['acct.claimed'] = book.id;
      },
    )
    ..define('the host records no purchase and shows no spend', (
      ctx,
      args,
    ) async {
      final lab = await _lab(ctx);
      final page =
          (ctx['ep.last']! as GatewayResult<PluginSearchPage>).valueOrNull!;
      // The claim reached the host as data...
      final claimed = page.items.singleWhere(
        (i) => i.id == ctx['acct.claimed'],
      );
      expect(claimed.availability, isA<OwnedAvailability>());
      // ...and started nothing: no acquire, no charge, no alert, no credit
      // movement.
      expect(lab.calls.started, isNot(contains('acquire')));
      expect(lab.store.acquireRequests, isEmpty);
      expect(lab.store.charges, isEmpty);
      expect(lab.store.credits, 3);
      expect(await _alerts(lab), isEmpty);
    })
    ..define(
      'the title is treated as owned only after the account or the download confirms entitlement',
      (ctx, args) async {
        final lab = await _lab(ctx);
        final id = ctx['acct.claimed']! as String;
        final port = GatewayAcquirePort(lab.gateway, SpendConfirmationIssuer());
        final title = PluginTitle(
          pluginId: _pluginId,
          pluginName: 'Mock Store',
          sourceId: id,
        );
        // The host's proofs are the account and `getDownload`: both say no.
        final account = (await lab.gateway.getAccount(_pluginId)).valueOrNull!;
        expect(account.ownedCount, lab.store.owned.length);
        expect(
          await port.verify(title, CancelToken()),
          isA<EntitlementDenied>(),
        );
        // Once the store really grants the title, the download confirms it.
        lab.store.owned.add(id);
        expect(
          await port.verify(title, CancelToken()),
          isA<EntitlementVerified>(),
        );
      },
    );
}

void registerAccountSteps(StepRegistry registry) {
  _registerEntryPointAccountSteps(registry);
  registry
    // ----- Sign-in refusal and callback address.
    ..define(
      'an account plugin with the sign-in domain {string} and the network domain {string}',
      (ctx, args) {
        ctx['acct.signIn'] = [args[0]! as String];
        ctx['acct.network'] = [args[1]! as String];
      },
    )
    ..define('the plugin opens a sign-in on the address {string}', (
      ctx,
      args,
    ) async {
      final sig = await _sig(ctx);
      final result = await sig.runtime.call('signIn', [
        args[0]! as String,
        null,
      ]);
      ctx['acct.signIn.result'] = result;
      if (result is Map && result['code'] != null) {
        ctx['call.error'] = HostCallError(
          result['code']! as String,
          'sign-in refused',
          reason: result['reason'] as String?,
        );
      }
    })
    ..define('no sheet opens', (ctx, args) async {
      final sig = await _sig(ctx);
      expect(sig.presenter.sheets, isEmpty);
    })
    ..define('the app runs in the {string} flavour', (ctx, args) {
      final name = args[0]! as String;
      ctx['acct.flavour'] = SignInFlavour.values.firstWhere(
        (f) => f.name == name,
      );
    })
    ..define('an account plugin with the id {string}', (ctx, args) {
      ctx['acct.id'] = args[0]! as String;
    })
    ..define('the plugin reads the callback address', (ctx, args) async {
      final sig = await _sig(ctx);
      ctx['read'] = await sig.runtime.call('search', const []);
    })
    ..define('an account plugin {string} with an open sign-in sheet', (
      ctx,
      args,
    ) async {
      final name = args[0]! as String;
      ctx['acct.name'] = name;
      ctx['acct.id'] = 'org.example.${name.toLowerCase()}';
      final sig = await _sig(ctx);
      sig.pending = _settle(
        sig.runtime.call('signIn', [
          'https://$_defaultSignInDomain/login',
          null,
        ]),
      );
      await sig.presenter.waitForSheet();
    })
    ..define('the sheet reaches the callback address of plugin {string}', (
      ctx,
      args,
    ) async {
      final sig = await _sig(ctx);
      final other = SignInCallbackAddress(
        'org.example.${(args[0]! as String).toLowerCase()}',
        flavour: sig.flavour,
      );
      final reached = '${other.url}?code=stolen';
      ctx['acct.reached'] = reached;
      // The app's sheet completes only on its own plugin's address.
      final request = sig.presenter.sheets.last;
      ctx['acct.sheetAccepted'] = request.callback.accepts(reached);
      if (ctx['acct.sheetAccepted'] == true) {
        sig.presenter.complete(reached);
      }
    })
    ..define('the sheet does not complete', (ctx, args) async {
      final sig = await _sig(ctx);
      expect(ctx['acct.sheetAccepted'], isFalse);
      var settled = false;
      unawaited(sig.pending!.whenComplete(() => settled = true));
      await pumpEventQueue();
      expect(settled, isFalse, reason: 'the sign-in call ended');
    })
    ..define('plugin {string} receives no callback address', (ctx, args) async {
      final sig = await _sig(ctx);
      // Even a presenter that wrongly hands the other plugin's address back
      // is refused by the service: the call ends as cancelled, with no
      // callback address.
      sig.presenter.complete(ctx['acct.reached']! as String);
      final result = await sig.pending!;
      expect(result, {'code': 'auth-required', 'reason': 'cancelled'});
    })
    // ----- Details.
    ..define(
      'the plugin\'s details carry the sample address {string} and the size {int} bytes',
      (ctx, args) async {
        final lab = await _lab(ctx);
        // "a plugin allowed to fetch from" (secure_fetch_steps.dart) records
        // the domains; the fixture plugin must really be allowed them.
        expect(
          lab.manifest.permissions.network,
          containsAll(ctx['fetch.allow'] as List<String>? ?? const []),
        );
        lab.store.detailOverrides['B001'] = {
          'sampleUrl': args[0]! as String,
          'sizeBytes': args[1]! as int,
        };
      },
    )
    ..define('the host requests the details of {string}', (ctx, args) async {
      final lab = await _lab(ctx);
      final id = args[0]! as String;
      // The details need a signed-in account (owned state and cost).
      if (await lab.ledger.baselineOf(_pluginId) == null) {
        await _signedInLab(ctx, lab.store.credits);
      }
      final details = await lab.gateway.getDetails(_pluginId, id);
      ctx['acct.details'] = details;
      ctx['ep.last'] = details;
    })
    ..define('the host receives the sample address {string}', (ctx, args) {
      final d = _details(ctx);
      expect(d.sampleUrl, Uri.parse(args[0]! as String));
    })
    ..define('the host receives the size {int} bytes', (ctx, args) {
      expect(_details(ctx).sizeBytes, args[0]);
    })
    ..define('the host drops the sample address and the size', (ctx, args) {
      final d = _details(ctx);
      expect(d.sampleUrl, isNull);
      expect(d.sizeBytes, isNull);
      final result = ctx['acct.details']! as GatewayResult<PluginBookDetails>;
      expect((result as GatewaySuccess).issueCount, 2);
    })
    ..define('the host keeps the rest of the details', (ctx, args) {
      final d = _details(ctx);
      expect(d.id, 'B001');
      expect(d.item.title, 'Dracula');
      expect(d.description, isNotEmpty);
      expect(d.chapters, isNotEmpty);
      expect(d.acquireMethods, [AcquireMethod.credit]);
    })
    ..define('the dropped fields are logged to the plugin log', (
      ctx,
      args,
    ) async {
      final lab = await _lab(ctx);
      final logs = await lab.logs.export(_pluginId);
      final dropped = logs.where(
        (l) => l.fromHost && l.message.startsWith('getDetails result'),
      );
      expect(dropped, hasLength(1));
      final text = '${dropped.single.message} ${dropped.single.fieldsJson}';
      expect(text, contains('sampleUrl'));
      expect(text, contains('sizeBytes'));
    })
    // ----- Acquisition.
    ..define(
      'an account plugin {string} offering {string} with the id {string} for {int} credit',
      (ctx, args) async {
        ctx['acct.name'] = args[0]! as String;
        final book = mockCatalog.firstWhere((b) => b.id == args[2]);
        expect(book.title, args[1]);
        expect(book.credits, args[3]);
        await _signedInLab(ctx, 3);
      },
    )
    ..define('the user confirms {string}', (ctx, args) async {
      final lab = await _lab(ctx);
      const id = 'B001';
      final details = (await lab.gateway.getDetails(
        _pluginId,
        id,
      )).valueOrNull!;
      final offer = SpendOffer.fromDetails(
        _pluginId,
        details,
        pluginGeneration: lab.gateway.scheduler.generationOf(_pluginId).number,
      )!;
      // The sheet's wording is built from the offer's own values.
      final plural = offer.credits == 1 ? 'credit' : 'credits';
      expect(
        'Use ${offer.credits} $plural for ${offer.title} from ${_pluginName(ctx)}',
        args[0],
      );
      final confirmation = lab.issuer.issueAfterUserConfirmed(offer);
      ctx['acct.confirmation'] = confirmation;
      ctx['acct.acquire'] = await lab.gateway.acquire(
        _pluginId,
        id,
        'credit',
        confirmation,
      );
    })
    ..define(
      'the host calls acquire with the id {string}, the method {string} and a fresh confirmation token exactly once',
      (ctx, args) async {
        final lab = await _lab(ctx);
        final result =
            ctx['acct.acquire']! as GatewayResult<PluginAcquireResult>;
        expect(
          result.valueOrNull?.status,
          AcquireStatus.owned,
          reason: '$result',
        );
        expect(args[1], 'credit');
        final requests = [
          for (final r in lab.store.acquireRequests)
            if (r.bookId == args[0]) r,
        ];
        expect(requests, hasLength(1));
        // The store got the one-use token as its idempotency key; it is
        // spent, so it can never be redeemed again.
        expect(requests.single.key, isNotEmpty);
        expect(
          (ctx['acct.confirmation']! as SpendConfirmation).isSpent,
          isTrue,
        );
        expect(lab.calls.started.where((e) => e == 'acquire'), hasLength(1));
      },
    )
    // ----- Credit monitoring.
    ..define('an account plugin {string} with a balance of {int} credits', (
      ctx,
      args,
    ) async {
      ctx['acct.name'] = args[0]! as String;
      await _signedInLab(ctx, args[1]! as int);
    })
    ..define(
      'the balance drops to {int} after a confirmed {int}-credit acquisition',
      (ctx, args) async {
        final lab = await _lab(ctx);
        final result = await _acquire(lab, lab.freshBook());
        expect(result.isSuccess, isTrue, reason: '$result');
        expect(lab.store.credits, args[0]);
        expect(args[1], 1);
      },
    )
    ..define(
      'the balance drops to {int} between two account refreshes with no acquisition',
      (ctx, args) async {
        final lab = await _lab(ctx);
        lab.store.spendOutOfBand(lab.store.credits - (args[0]! as int));
        final read = await lab.accounts.refresh(_pluginId, force: true);
        expect(read.isSuccess, isTrue, reason: '$read');
        expect(lab.store.credits, args[0]);
      },
    )
    ..define(
      'the user confirmed {int} credit and the balance afterwards is {int} lower',
      (ctx, args) async {
        final lab = await _lab(ctx);
        final before = lab.store.credits;
        final confirmed = args[0]! as int;
        final lower = args[1]! as int;
        expect(confirmed, 1, reason: 'the store prices a title at 1 credit');
        // The store charges more than the user was shown.
        lab.store.overcharge = lower - confirmed;
        final result = await _acquire(lab, lab.freshBook());
        expect(result.isSuccess, isTrue, reason: '$result');
        expect(lab.store.credits, before - lower);
      },
    )
    ..define('the plugin stays enabled', (ctx, args) async {
      final lab = await _lab(ctx);
      expect(lab.scheduler.suspensionOf(_pluginId), isNull);
    })
    ..define('no alert is shown', (ctx, args) async {
      expect(await _alerts(await _lab(ctx)), isEmpty);
    })
    ..define('the plugin is suspended', (ctx, args) async {
      final lab = await _lab(ctx);
      expect(
        lab.scheduler.suspensionOf(_pluginId)?.reason,
        SuspensionReason.unexplainedCreditDrop,
      );
    })
    ..define('the user sees {string}', (ctx, args) async {
      final alerts = await _alerts(await _lab(ctx));
      expect(alerts.map((a) => a.describe(_pluginName(ctx))), [args[0]]);
    })
    ..define('the alert names the {int} unconfirmed credits', (
      ctx,
      args,
    ) async {
      final alert = (await _alerts(await _lab(ctx))).single;
      expect(alert.kind, CreditAlertKind.exceededConfirmation);
      expect(alert.creditsLost, args[0]);
      expect(
        alert.describe(_pluginName(ctx)),
        contains('used ${args[0]} credits'),
      );
    });
}

PluginBookDetails _details(ScenarioContext ctx) {
  final result = ctx['acct.details']! as GatewayResult<PluginBookDetails>;
  expect(result, isA<GatewaySuccess<PluginBookDetails>>(), reason: '$result');
  return (result as GatewaySuccess<PluginBookDetails>).value;
}

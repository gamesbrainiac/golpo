/// Step definitions for the `book-acquisition` domain features. A step that
/// still calls `_pending` throws until the task named by its scenario's `@wip`
/// tag implements it. The fake account plugins are the declarative
/// fixtures in `test/fixtures/fake_plugins` (see its README).
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import 'downloads_debrid_steps.dart' show preparingWorldOrNull;
import 'library_storage_steps.dart' show deviceOfflineKey;
import 'registry.dart';

Never _pending(String step) => throw UnimplementedError(step);

/// The queue the scenario's acquisition enqueued into (the search-to-listen
/// journey hands its requests to a real download manager).
FakeDownloadSink acquisitionDownloadSink(ScenarioContext ctx) =>
    _CostWorld.of(ctx).downloadSink;

/// Registers the steps of `features/book-acquisition` tagged `@domain`.
void registerBookAcquisitionSteps(StepRegistry registry) {
  _registerAuditSteps(registry);
  _registerCostSteps(registry);
  _registerAcquireSteps(registry);
  _registerSignInSteps(registry);
  registry
    ..define(
      'a confirmed acquire call fails without an answer the host records an unknown',
      (ctx, args) => _pending(
        'a confirmed acquire call fails without an answer the host records an unknown',
      ),
    )
    ..define('entitlement checking of {string} continues in the background', (
      ctx,
      args,
    ) {
      final world = _CostWorld.of(ctx);
      final watch = world.pendingService!.watches.singleWhere(
        (w) => w.bookTitle == args.single,
      );
      // The screen's controller is gone; the shared watch is not.
      expect(watch.phase, PendingPhase.waiting);
      expect(world.pendingService!.find(watch.title), same(watch));
    })
    ..define('the Downloads list shows {string} as {string}', (
      ctx,
      args,
    ) async {
      final items = await _CostWorld.of(ctx).downloadsList!.list();
      final item = items.singleWhere((i) => i.bookTitle == args[0]);
      expect(item.status, PendingStatus.waiting);
      expect(AcquisitionStrings.waitingForConfirmation, args[1]);
    })
    ..define('the user leaves the details screen', (ctx, args) {
      _CostWorld.of(ctx).opened.dispose();
    });
}

/// The library database and audit store of one scenario. The fake plugin
/// registry is the `plugin_installs` table, which the plugin host also keeps
/// in this database; removing a plugin deletes its rows there. Scenarios
/// that need the acquisition flow itself (a later task) are not served here:
/// these steps drive the store with the data the scenario states.
final class _AuditWorld {
  _AuditWorld() : db = LibraryDatabase(NativeDatabase.memory()) {
    addTearDown(db.close);
    store = DriftAcquisitionAuditStore(
      db,
      redact: (_, text) => text,
      newId: () => 'attempt-${++_counter}',
      clock: () => time,
    );
  }

  static Future<_AuditWorld> of(ScenarioContext ctx) async {
    final existing = ctx.state['auditWorld'];
    if (existing != null) return existing as _AuditWorld;
    final world = _AuditWorld();
    await world.db.customStatement(
      'CREATE TABLE plugin_installs (plugin_id TEXT NOT NULL PRIMARY KEY, '
      'name TEXT NOT NULL)',
    );
    ctx.state['auditWorld'] = world;
    return world;
  }

  final LibraryDatabase db;
  late final DriftAcquisitionAuditStore store;
  final time = DateTime.utc(2026, 3, 5, 10);
  final pluginIds = <String, String>{};
  final secrets = <String>[];
  String exported = '';
  var _counter = 0;

  String idOf(String name) =>
      pluginIds[name] ?? (throw StateError('Plugin $name is not enabled'));

  Future<AcquisitionAttempt> start(String title, String plugin, int cost) =>
      store.start(
        pluginId: idOf(plugin),
        pluginName: plugin,
        sourceId: title.toLowerCase(),
        title: title,
        creditCost: cost,
      );

  Future<AcquisitionAttempt> complete(
    String title,
    String plugin,
    int cost,
  ) async {
    final attempt = await start(title, plugin, cost);
    return store.complete(attempt.id, libraryBookId: 'book-${attempt.id}');
  }
}

String _capitalised(String s) => s[0].toUpperCase() + s.substring(1);

String _costText(int credits) => credits == 1 ? '1 credit' : '$credits credits';

void _registerAuditSteps(StepRegistry registry) {
  registry
    ..define('the enabled account plugin {string} using the fixture {string}', (
      ctx,
      args,
    ) async {
      final world = await _AuditWorld.of(ctx);
      final name = args[0]! as String;
      final fixture = File(
        '${findRepoRoot().path}/packages/golpo_core/test/fixtures/'
        'fake_plugins/${args[1]}.json',
      ).readAsStringSync();
      final id = (jsonDecode(fixture) as Map<String, Object?>)['id']! as String;
      world.pluginIds[name] = id;
      ctx.state['costFixture:$name'] = jsonDecode(fixture);
      await world.db.customInsert(
        'INSERT INTO plugin_installs (plugin_id, name) VALUES (?, ?)',
        variables: [Variable<String>(id), Variable<String>(name)],
      );
    })
    ..define(
      'a credit acquisition of {string} from {string} for {int} credit completes',
      (ctx, args) async => (await _AuditWorld.of(ctx))
          .complete(args[0]! as String, args[1]! as String, args[2]! as int),
    )
    ..define(
      'a credit acquisition of {string} from {string} for {int} credit completed',
      (ctx, args) async => (await _AuditWorld.of(ctx))
          .complete(args[0]! as String, args[1]! as String, args[2]! as int),
    )
    ..define(
      'a credit acquisition of {string} from {string} for {int} credit completed with the confirmation token {string}',
      (ctx, args) async {
        final world = await _AuditWorld.of(ctx);
        // The store has no place for a token; the step keeps it only to look
        // for it in the records afterwards.
        world.secrets.add(args[3]! as String);
        await world.complete(
          args[0]! as String,
          args[1]! as String,
          args[2]! as int,
        );
      },
    )
    ..define('the acquisition of {string} from {string} fails with {string}', (
      ctx,
      args,
    ) async {
      final world = await _AuditWorld.of(ctx);
      final attempt = await world.start(
        args[0]! as String,
        args[1]! as String,
        1,
      );
      await world.store.fail(attempt.id, errorCode: args[2]! as String);
    })
    ..define(
      'the audit log holds a record with the time, {string}, {string}, {string} and {string}',
      (ctx, args) async {
        final world = await _AuditWorld.of(ctx);
        final [title, cost, kind, outcome] = [
          for (final a in args) a! as String,
        ];
        final matches = [
          for (final a in await world.store.list())
            if (a.title == title &&
                _costText(a.creditCost) == cost &&
                _capitalised(a.confirmationKind) == kind &&
                _capitalised(a.outcome.name) == outcome)
              a,
        ];
        expect(matches, hasLength(1));
        expect(matches.single.startedAt, world.time);
        expect(matches.single.finishedAt, isNotNull);
      },
    )
    ..define(
      'the audit log holds a record for {string} with the outcome {string} and the code {string}',
      (ctx, args) async {
        final world = await _AuditWorld.of(ctx);
        final matches = [
          for (final a in await world.store.list())
            if (a.title == args[0] &&
                _capitalised(a.outcome.name) == args[1] &&
                a.errorCode == args[2])
              a,
        ];
        expect(matches, hasLength(1));
      },
    )
    ..define('the audit records are exported and logged', (ctx, args) async {
      final world = await _AuditWorld.of(ctx);
      // Everything stored (every column of every row) and the text a log
      // line about each record would carry.
      final rows = await world.db
          .customSelect('SELECT * FROM acquisition_attempts')
          .get();
      final attempts = await world.store.list();
      world.exported = [
        jsonEncode([for (final r in rows) r.data]),
        for (final a in attempts) a.toString(),
      ].join('\n');
      expect(rows, isNotEmpty);
    })
    ..define(
      'they contain no confirmation token, cookie or secure-storage value',
      (ctx, args) async {
        final world = await _AuditWorld.of(ctx);
        expect(world.secrets, isNotEmpty);
        for (final secret in world.secrets) {
          expect(world.exported, isNot(contains(secret)));
        }
        final columns = [
          for (final r
              in await world.db
                  .customSelect('PRAGMA table_info(acquisition_attempts)')
                  .get())
            r.read<String>('name'),
        ];
        for (final column in columns) {
          for (final word in ['token', 'cookie', 'secret', 'authorization']) {
            expect(column, isNot(contains(word)));
          }
        }
      },
    )
    ..define('the plugin {string} is removed', (ctx, args) async {
      final world = await _AuditWorld.of(ctx);
      await world.db.customUpdate(
        'DELETE FROM plugin_installs WHERE plugin_id = ?',
        variables: [Variable<String>(world.idOf(args.single! as String))],
        updates: {},
      );
      expect(
        await world.db.customSelect('SELECT * FROM plugin_installs').get(),
        isEmpty,
      );
    })
    ..define('the acquisition history still lists {string} from {string}', (
      ctx,
      args,
    ) async {
      final world = await _AuditWorld.of(ctx);
      final kept = await world.store.list(
        pluginId: world.idOf(args[1]! as String),
      );
      expect([
        for (final a in kept) (a.title, a.pluginName),
      ], contains((args[0], args[1])));
    });
}

const _libraryKey = 'book-acquisition.library';

/// What the cost-authority scenarios state about one title: the details
/// (starting from the fixture's), the account and the library. The steps
/// feed these values to the [CostAuthority] directly; the details fetch, the
/// confirmation sheet and the acquire call belong to later tasks.
final class _CostWorld {
  _CostWorld(this.ctx);

  static _CostWorld of(ScenarioContext ctx) =>
      (ctx.state['costWorld'] ??= _CostWorld(ctx)) as _CostWorld;

  final ScenarioContext ctx;
  final methods = <String, List<String>>{};
  final credits = <String, Object?>{};
  final prices = <String, String>{};
  final balances = <String, int>{};
  final owned = <String>{};
  final detailsErrors = <String, AcquisitionCallError>{};
  final accountErrors = <String, AcquisitionCallError>{};
  final lastKnown = <String, KnownBalance>{};
  final clock = FakeClock(DateTime.utc(2026, 3, 5, 12));
  AcquisitionController? controller;
  FakeDetailsPort? detailsPort;
  ActionGate? gate;

  /// What the acquire and getDownload calls answer, by plugin name, when a
  /// scenario says so (otherwise the fixture's `fake.acquire` and
  /// `fake.getDownload`).
  final acquireAnswers = <String, AcquireAnswer>{};
  final downloadAnswers = <String, EntitlementAnswer>{};

  /// What the download step's `getDownload` answers by plugin name when a
  /// scenario scripts a failure of that call (the entitlement probe of the
  /// spend was fine: the title is owned); otherwise a valid descriptor.
  final descriptorAnswers = <String, StartDescriptorResult>{};

  /// A `getDownload` that says `not-entitled` until this long after the
  /// scenario started, by plugin name.
  final deniedUntil = <String, DateTime>{};
  final downloadSink = FakeDownloadSink();
  final validDescriptor = DownloadDescriptor(
    files: [
      DownloadFile(
        url: Uri.https('files.example', '/dracula/0.mp3'),
        sizeBytes: 1000,
        mimeType: 'audio/mpeg',
      ),
    ],
  );
  FakeDownloadDescriptorPort? descriptorPort;
  AcquisitionEnqueuer? enqueuer;

  /// How the next sign-in of a plugin ends (default: success), and the
  /// plugins signed in so far.
  final signInResults = <String, SignInResult>{};
  final signedIn = <String>{};
  FakeSignInPort? signInPort;

  /// The balance an account refresh reports once `acquire` was called.
  final balanceAfter = <String, int>{};

  /// `acquire` and `getDownload:<source id>`, in call order.
  final events = <String>[];

  /// Every token an `acquire` call received before the current step.
  final usedTokens = <String>{};
  FakeAcquirePort? acquirePort;
  final generations = FakePluginGenerations();
  FakeAccountPort? accountPort;
  FakeEntitlementPort? entitlementPort;
  PendingAcquisitions? pendingService;
  PendingDownloads? downloadsList;

  /// Account refreshes made before the first `acquire` call.
  int? accountCallsAtAcquire;

  /// The approval of "a confirmation token was minted", and what presenting
  /// it for another title gave.
  SpendApproval? minted;
  ApprovalRedemption? presented;
  CostDecision? decision;
  AcquireMethodVerdict? verdict;

  /// Opens the details through the real controller, with ports answering
  /// from the fixture and the overrides the scenario stated. The device is
  /// offline whenever the shared `the device is offline` step has run, even
  /// after the details were opened.
  Future<void> open(String title, String plugin) async {
    final fixture = _fixtureDetails(title, plugin);
    final pluginId =
        ((ctx.state['costFixture:$plugin']! as Map<String, Object?>)['id']!)
            as String;
    final account = FakeAccountPort((_, _) async {
      final error = accountErrors[plugin];
      if (error != null) throw error;
      return AccountSnapshot(
        account: this.account(title, plugin),
        updatedAt: clock.now(),
      );
    }, known: lastKnown[plugin]);
    final details = FakeDetailsPort((_, _) async {
      final error = detailsErrors[plugin];
      if (error != null) throw error;
      return this.details(title, plugin);
    });
    detailsPort = details;
    accountPort = account;
    final acquirer = acquirePort = FakeAcquirePort((call) async {
      events.add('acquire');
      accountCallsAtAcquire ??= account.calls;
      return acquireAnswers[plugin] ?? _fixtureAcquire(plugin);
    }, generations: generations);
    final entitlement = entitlementPort = FakeEntitlementPort((t) async {
      events.add('getDownload:${t.sourceId}');
      final until = deniedUntil[plugin];
      if (until != null && clock.now().isBefore(until)) {
        return const EntitlementDenied();
      }
      return downloadAnswers[plugin] ?? _fixtureDownload(plugin);
    });
    descriptorPort = FakeDownloadDescriptorPort((t) async {
      events.add('getDownload:${t.sourceId}');
      return descriptorAnswers[plugin] ??
          StartDescriptorFetched(validDescriptor);
    });
    final connectivity = _StepConnectivity(ctx);
    final signIn = signInPort = FakeSignInPort((_) async {
      final result = signInResults[plugin] ?? const SignInSucceeded();
      if (result is SignInSucceeded) signedIn.add(plugin);
      return result;
    });
    final pending = PendingAcquisitions(
      entitlement: entitlement,
      connectivity: connectivity,
      clock: clock,
      audit: (await _AuditWorld.of(ctx)).store,
    );
    addTearDown(pending.dispose);
    pendingService = pending;
    final list = downloadsList = PendingDownloads(
      audit: (await _AuditWorld.of(ctx)).store,
      pending: pending,
      clock: clock,
    );
    addTearDown(list.dispose);
    final starter = enqueuer = AcquisitionEnqueuer(
      descriptors: descriptorPort!,
      manager: downloadSink,
      onEnqueued: pending.forget,
    );
    pending.downloads = starter;
    addTearDown(starter.dispose);
    final built = AcquisitionController(
      generations: generations,
      title: PluginTitle(
        pluginId: pluginId,
        pluginName: plugin,
        sourceId: (fixture?['id'] as String?) ?? title,
      ),
      header: AcquisitionHeader(
        title: title,
        authors: [for (final a in fixture?['authors'] as List? ?? []) '$a'],
      ),
      details: details,
      account: account,
      library: FakeLibraryLookup({
        if (inLibrary(title, plugin)) (fixture?['id'] as String?) ?? title,
      }),
      connectivity: connectivity,
      clock: clock,
      audit: (await _AuditWorld.of(ctx)).store,
      acquirer: acquirer,
      entitlement: entitlement,
      pending: pending,
      signIn: signIn,
      downloads: starter,
      searchBadge: badge(title),
    );
    addTearDown(built.dispose);
    controller = built;
    await built.load();
    final state = built.state;
    if (state is AcquisitionReady) {
      decision = state.decision;
      // The search badge never changes the action.
      final unhinted = const CostAuthority().derive(
        details: state.details,
        account: state.account,
        inLibrary: inLibrary(title, plugin),
      );
      expect(state.decision.action.label, unhinted.action.label);
    }
  }

  AcquisitionController get opened =>
      controller ?? (throw StateError('The details were not opened'));

  AcquisitionReady get ready {
    final state = opened.state;
    if (state is! AcquisitionReady) {
      throw StateError('The detail state is ${state.name}, not ready');
    }
    return state;
  }

  static String key(String title, String plugin) => '$plugin|$title';

  Map<String, Object?> _fixture(String plugin) {
    final f = ctx.state['costFixture:$plugin'];
    if (f == null) throw StateError('Plugin $plugin is not enabled');
    return ((f as Map<String, Object?>)['fake']! as Map<String, Object?>);
  }

  Map<String, Object?>? _fixtureDetails(String title, String plugin) {
    final list = _fixture(plugin)['details'] as List? ?? const [];
    for (final d in list) {
      if ((d as Map<String, Object?>)['title'] == title) return d;
    }
    return null;
  }

  AcquisitionDetails details(String title, String plugin) {
    final k = key(title, plugin);
    final f = _fixtureDetails(title, plugin);
    return AcquisitionDetails(
      methods:
          methods[k] ??
          [for (final m in f?['acquireMethods'] as List? ?? []) '$m'],
      credits: credits.containsKey(k) ? credits[k] : f?['credits'],
      hasPrice: prices.containsKey(k) || (f?['price'] != null),
    );
  }

  AcquisitionAccount account(String title, String plugin) {
    final a = _fixture(plugin)['account'] as Map<String, Object?>?;
    if (a == null) return const AcquisitionAccount.none();
    if (a['signedIn'] != true) {
      if (!signedIn.contains(plugin)) {
        return const AcquisitionAccount.signedOut();
      }
      // Signed in from the screen: the account the fixture has afterwards.
      final after = (a['afterSignIn'] as Map<String, Object?>?) ?? const {};
      return AcquisitionAccount.signedIn(
        balance: balances[plugin] ?? after['balance'] as int?,
      );
    }
    final f = _fixtureDetails(title, plugin);
    final acquired = acquirePort?.calls.isNotEmpty ?? false;
    return AcquisitionAccount.signedIn(
      balance:
          (acquired ? balanceAfter[plugin] : null) ??
          balances[plugin] ??
          a['balance'] as int?,
      ownsTitle:
          owned.contains(key(title, plugin)) ||
          ((a['ownedIds'] as List?) ?? const []).contains(f?['id']),
    );
  }

  SearchBadge? badge(String title) {
    final rows = (ctx['unified-search.rows'] as List?) ?? const [];
    for (final r in rows) {
      if (r is SearchResultVm && r.title == title) return r.badge;
    }
    return null;
  }

  bool inLibrary(String title, String plugin) =>
      ((ctx[_libraryKey] as Set<String>?) ?? const {}).contains(
        key(title, plugin),
      );

  CostDecision get shown =>
      decision ?? (throw StateError('The details were not opened'));

  /// Taps the primary action, which must read [label] ("Try again" retries).
  Future<void> tap(String label) async {
    if (label == 'Try again') {
      await opened.retry();
      return;
    }
    expect(ready.decision.action.label, label);
    gate = await opened.tapPrimaryAction();
    // A free or owned title downloads at once, as the screen does.
    if (gate == ActionGate.proceed) await opened.startDownload();
  }

  /// What the host confirmation sheet shows now.
  ConfirmationSheet get sheet {
    final state = opened.state;
    if (state is! AcquisitionConfirming) {
      throw StateError('No confirmation is shown (state ${state.name})');
    }
    return state.sheet;
  }

  int get detailsCalls => detailsPort?.calls ?? 0;

  /// Hands [approval] to the real acquire step, as the screen does after
  /// Confirm. Tokens already sent are remembered first.
  Future<void> acquire(SpendApproval? approval) async {
    usedTokens.addAll(tokens);
    if (approval != null) await opened.acquire(approval);
  }

  /// The user confirms the open sheet and the acquire step runs.
  Future<void> confirmAndAcquire() async {
    expect(opened.state, isA<AcquisitionConfirming>());
    final approval = await opened.confirm();
    expect(approval, isNotNull);
    await acquire(approval);
  }

  /// The tokens the fake plugins received, in order.
  List<String> get tokens => [
    for (final c in acquirePort?.calls ?? const <FakeAcquireCall>[]) c.token,
  ];

  int acquireCallsTo(String plugin) => [
    for (final c in acquirePort?.calls ?? const <FakeAcquireCall>[])
      if (c.title.pluginName == plugin) c,
  ].length;

  AcquireAnswer _fixtureAcquire(String plugin) {
    final a = _fixture(plugin)['acquire'] as Map<String, Object?>? ?? const {};
    final error = a['error'] as Map<String, Object?>? ?? const {};
    return switch (a['outcome']) {
      'owned' => const AcquireAccepted(pending: false),
      'pending' => const AcquireAccepted(pending: true),
      'reject' => acquireFailure(
        error['code'] as String? ?? 'not-entitled',
        reason: error['reason'] as String?,
      ),
      // "never": the gateway's deadline ends it.
      _ => const AcquireNoAnswer('plugin-fault', reason: 'timeout'),
    };
  }

  EntitlementAnswer _fixtureDownload(String plugin) {
    final d =
        _fixture(plugin)['getDownload'] as Map<String, Object?>? ?? const {};
    if (d['outcome'] == 'descriptor') return const EntitlementVerified();
    final error = d['error'] as Map<String, Object?>? ?? const {};
    return downloadFailure(error['code'] as String? ?? 'not-entitled');
  }
}

/// A plugin's `acquire` rejection as the host adapter classifies it: the
/// three clean refusals are answers; anything else came back from a call
/// that was sent, so its outcome is unknown.
AcquireAnswer acquireFailure(String code, {String? reason}) => switch (code) {
  'not-entitled' ||
  'auth-required' ||
  'rate-limited' => AcquireRejected(code, reason: reason),
  _ => AcquireNoAnswer(code, reason: reason),
};

/// A `getDownload` rejection as an entitlement answer.
EntitlementAnswer downloadFailure(String code) => code == 'not-entitled'
    ? const EntitlementDenied()
    : EntitlementUnknown(code);

void _registerCostSteps(StepRegistry registry) {
  void listCredits(ScenarioContext ctx, List<Object?> args) {
    final world = _CostWorld.of(ctx);
    final k = _CostWorld.key(args[0]! as String, args[1]! as String);
    world.credits[k] = args[2];
    world.methods[k] = [args[3]! as String];
  }

  registry
    ..define(
      'the details of {string} from {string} list the acquire methods {string}',
      (ctx, args) {
        _CostWorld.of(ctx).methods[_CostWorld.key(
          args[0]! as String,
          args[1]! as String,
        )] = (args[2]! as String)
            .split(',')
            .map((m) => m.trim())
            .toList();
      },
    )
    ..define(
      'the details of {string} from {string} list {int} credit for the method {string}',
      listCredits,
    )
    ..define(
      'the details of {string} from {string} list {int} credits for the method {string}',
      listCredits,
    )
    ..define(
      'the details of {string} from {string} include the price {string}',
      (ctx, args) =>
          _CostWorld.of(ctx).prices[_CostWorld.key(
                args[0]! as String,
                args[1]! as String,
              )] =
              args[2]! as String,
    )
    ..define(
      'the account of {string} has a balance of {int} credits',
      (ctx, args) =>
          _CostWorld.of(ctx).balances[args[0]! as String] = args[1]! as int,
    )
    ..define(
      'the account of {string} reports the title {string} as owned',
      (ctx, args) =>
          _CostWorld.of(ctx).owned
              .add(_CostWorld.key(args[1]! as String, args[0]! as String)),
    )
    ..define(
      'the user opens the details of {string} from {string}',
      (ctx, args) =>
          _CostWorld.of(ctx).open(args[0]! as String, args[1]! as String),
    )
    ..define(
      'the user opened the details of {string} from {string}',
      (ctx, args) =>
          _CostWorld.of(ctx).open(args[0]! as String, args[1]! as String),
    )
    ..define(
      'the details call of {string} rejects with {string} and the reason {string}',
      (ctx, args) => _CostWorld.of(ctx).detailsErrors[args[0]! as String] =
          AcquisitionCallError(args[1]! as String, reason: args[2]! as String),
    )
    ..define(
      'the account call of {string} rejects with {string}',
      (ctx, args) => _CostWorld.of(ctx).accountErrors[args[0]! as String] =
          AcquisitionCallError(args[1]! as String),
    )
    ..define(
      'the last known balance of {string} is {int} credits, updated yesterday',
      (ctx, args) {
        final world = _CostWorld.of(ctx);
        world.lastKnown[args[0]! as String] = KnownBalance(
          credits: args[1]! as int,
          updatedAt: world.clock.now().subtract(const Duration(days: 1)),
        );
      },
    )
    ..define('the detail state is {string} with the message {string}', (
      ctx,
      args,
    ) {
      final state = _CostWorld.of(ctx).opened.state;
      expect(state.name, args[0]);
      expect(state.message, args[1]);
    })
    ..define('the detail message reads {string} with the action {string}', (
      ctx,
      args,
    ) {
      final state = _CostWorld.of(ctx).opened.state;
      expect(state.message, args[0]);
      // The primary action of the details, or the one a state offers itself
      // (for example "Check again" while a pending acquisition is unconfirmed).
      expect(
        state is AcquisitionReady
            ? state.decision.action.label
            : state.actionLabel,
        args[1],
      );
    })
    ..define('the detail message reads {string}', (ctx, args) {
      expect(_CostWorld.of(ctx).opened.state.message, args.single);
    })
    ..define('the header still shows {string} and {string}', (ctx, args) {
      final header = _CostWorld.of(ctx).opened.header;
      expect(header.title, args[0]);
      expect(header.authors, contains(args[1]));
    })
    ..define('the balance label reads {string}', (ctx, args) {
      expect(_CostWorld.of(ctx).ready.balanceLabel, args.single);
    })
    ..define('no acquisition action is offered', (ctx, args) async {
      final world = _CostWorld.of(ctx);
      final state = world.opened.state;
      if (state is AcquisitionReady) {
        expect(state.decision.action.isButton, isFalse);
      }
      expect(await world.opened.tapPrimaryAction(), ActionGate.unavailable);
    })
    ..define(
      'the user taps {string}',
      (ctx, args) => _CostWorld.of(ctx).tap(args.single! as String),
    )
    ..define(
      'the user tapped {string}',
      (ctx, args) => _CostWorld.of(ctx).tap(args.single! as String),
    )
    ..define('no confirmation is shown', (ctx, args) {
      final world = _CostWorld.of(ctx);
      expect(world.gate, isNot(ActionGate.confirm));
      expect(world.opened.state, isNot(isA<AcquisitionConfirming>()));
    })
    ..define('the acquisition audit log has no attempt for {string}', (
      ctx,
      args,
    ) async {
      final attempts = await (await _AuditWorld.of(ctx)).store.list();
      expect([
        for (final a in attempts)
          if (a.title == args.single) a,
      ], isEmpty);
    })
    ..define('the primary action is {string}', (ctx, args) {
      expect(_CostWorld.of(ctx).shown.action.label, args.single);
    })
    ..define('the primary action explanation is {string}', (ctx, args) {
      final action = _CostWorld.of(ctx).shown.action;
      expect(action.isButton, isFalse);
      expect(action.label, args.single);
    })
    ..define('no spend action is offered', (ctx, args) {
      expect(_CostWorld.of(ctx).shown.action.spends, isFalse);
    })
    ..define('no download or acquisition action is offered', (ctx, args) {
      final action = _CostWorld.of(ctx).shown.action;
      expect(action, isA<PlayAction>());
      expect(action.spends, isFalse);
    })
    ..define('no purchase action is offered', (ctx, args) {
      final state = _CostWorld.of(ctx).opened.state;
      if (state is AcquisitionRefused) {
        // After a refused spend nothing is offered: no spend, no route.
        expect(state.canRetry, isFalse);
        expect(
          RegExp(
            r'[\$€£¥]|price|buy',
            caseSensitive: false,
          ).hasMatch('${state.message} ${state.detail ?? ''}'),
          isFalse,
        );
        return;
      }
      final d = _CostWorld.of(ctx).shown;
      expect(d.action.isButton, isFalse);
      expect(d.action.spends, isFalse);
      expect(d.creditCost, isNull);
    })
    ..define('no price is shown', (ctx, args) {
      final d = _CostWorld.of(ctx).shown;
      final money = RegExp(
        r'[\$€£¥]|\d\.\d\d|price|USD|EUR',
        caseSensitive: false,
      );
      for (final text in d.texts) {
        expect(money.hasMatch(text), isFalse, reason: text);
      }
    })
    ..define('the host treats the details as invalid and shows an error', (
      ctx,
      args,
    ) {
      final action = _CostWorld.of(ctx).shown.action;
      expect(action, isA<UnavailableAction>());
      expect(
        (action as UnavailableAction).reason,
        UnavailableReason.invalidCost,
      );
    })
    ..define('only the method {string} is offered', (ctx, args) {
      final d = _CostWorld.of(ctx).shown;
      expect(d.action, isA<UseCreditsAction>());
      expect(d.creditCost, isNotNull);
      expect(d.ignoredMethodCount, 2);
    })
    ..define('no acquisition has started', (ctx, args) async {
      expect(_CostWorld.of(ctx).shown.action.spends, isTrue);
      expect(await (await _AuditWorld.of(ctx)).store.list(), isEmpty);
    })
    ..define(
      'the host is asked to acquire {string} from {string} with the method {string}',
      (ctx, args) => _CostWorld.of(ctx).verdict = const CostAuthority()
          .checkAcquireMethod(args[2]! as String),
    )
    ..define('the host rejects it as a plugin fault', (ctx, args) {
      expect(_CostWorld.of(ctx).verdict, AcquireMethodVerdict.rejected);
    })
    ..define('nothing is recorded as spent', (ctx, args) async {
      expect(await (await _AuditWorld.of(ctx)).store.list(), isEmpty);
    })
    ..define('the user cancels the confirmation', (ctx, args) async {
      final world = _CostWorld.of(ctx);
      expect(world.opened.state, isA<AcquisitionConfirming>());
      await world.opened.cancelConfirmation();
      expect(world.opened.state, isA<AcquisitionReady>());
    })
    ..define('{int} seconds pass on the acquisition clock', (ctx, args) async {
      // One second at a time, letting the controller's checks finish in
      // between, so a timer-driven check sees the time it was due.
      final prepare = preparingWorldOrNull(ctx);
      if (prepare != null) {
        await prepare.pass(
          Duration(seconds: args.single! as int),
          step: const Duration(seconds: 10),
        );
        return;
      }
      final clock = _CostWorld.of(ctx).clock;
      for (var i = 0; i < (args.single! as int); i++) {
        clock.advance(const Duration(seconds: 1));
        for (var j = 0; j < 20; j++) {
          await Future<void>.delayed(Duration.zero);
        }
      }
    })
    ..define(
      'the details of {string} from {string} now list {int} credits for the method {string}',
      listCredits,
    )
    ..define(
      'the plugin {string} receives a second details call for {string}',
      (ctx, args) {
        final world = _CostWorld.of(ctx);
        expect(world.opened.title.pluginName, args[0]);
        expect(world.detailsCalls, 2);
      },
    )
    ..define('the confirmation shows the refreshed cost of {int} credit', (
      ctx,
      args,
    ) {
      final sheet = _CostWorld.of(ctx).sheet;
      expect(sheet.credits, args.single);
      expect(sheet.costChanged, isFalse);
      expect(sheet.notice, isNull);
    })
    ..define(
      'the confirmation shows the cost of {int} credits with the notice {string}',
      (ctx, args) {
        final world = _CostWorld.of(ctx);
        final sheet = world.sheet;
        expect(sheet.credits, args[0]);
        expect(sheet.notice, args[1]);
        expect(world.opened.state.message, args[1]);
        expect(sheet.question, contains(creditsText(args[0]! as int)));
      },
    )
    ..define(
      'the confirmation is shown for {string} from {string} costing {int} credit',
      (ctx, args) {
        final sheet = _CostWorld.of(ctx).sheet;
        final credits = args[2]! as int;
        expect(sheet.title, args[0]);
        expect(sheet.pluginName, args[1]);
        expect(sheet.credits, credits);
        expect(
          sheet.question,
          'Use ${creditsText(credits)} for ${args[0]} from ${args[1]}?',
        );
      },
    )
    ..define('the plugin {string} receives no acquire call', (ctx, args) {
      expect(_CostWorld.of(ctx).acquireCallsTo(args.single! as String), 0);
    })
    ..define('the plugin {string} receives exactly {int} acquire call', (
      ctx,
      args,
    ) {
      expect(_CostWorld.of(ctx).acquireCallsTo(args[0]! as String), args[1]);
    })
    ..define(
      'the plugin {string} receives no acquire call until the user confirms',
      (ctx, args) async {
        final world = _CostWorld.of(ctx);
        final plugin = args.single! as String;
        expect(world.acquireCallsTo(plugin), 0);
        await world.confirmAndAcquire();
        expect(world.acquireCallsTo(plugin), 1);
      },
    )
    ..define('the user double-taps Confirm', (ctx, args) async {
      final world = _CostWorld.of(ctx);
      final both = await Future.wait([
        world.opened.confirm(),
        world.opened.confirm(),
      ]);
      // Whatever came back reaches the acquire step, twice each, at once.
      await Future.wait([
        for (final approval in both) ...[
          world.acquire(approval),
          world.acquire(approval),
        ],
      ]);
    })
    ..define('the acquisition audit log records {string} for {string}', (
      ctx,
      args,
    ) async {
      final attempts = await (await _AuditWorld.of(ctx)).store.list();
      expect([
        for (final a in attempts)
          if (a.title == args[1] && a.outcome.name == args[0]) a,
      ], hasLength(1));
    });
}

/// The device is offline once the shared `the device is offline` step ran
/// (it sets this key), checked at every call so the order of steps is free.
final class _StepConnectivity implements ConnectivityPort {
  const _StepConnectivity(this.ctx);
  final ScenarioContext ctx;

  @override
  bool get isOnline => ctx.state[deviceOfflineKey] != true;
}

/// The acquire step (task SRD-206): the scenario's plugin answers, the real
/// controller's `acquire`, and what reached the fake plugin.
void _registerAcquireSteps(StepRegistry registry) {
  Future<void> tapAndConfirm(ScenarioContext ctx, List<Object?> args) async {
    final world = _CostWorld.of(ctx);
    await world.tap(args.single! as String);
    await world.confirmAndAcquire();
  }

  registry
    ..define(
      'the acquire call of {string} exceeds its deadline',
      (ctx, args) => _CostWorld.of(ctx).acquireAnswers[args.single! as String] =
          const AcquireNoAnswer('plugin-fault', reason: 'timeout'),
    )
    // The answer of the host port for it, which `spend_generation_test.dart`
    // of golpo_plugin_host proves with the real sandbox.
    ..define(
      '{string} is turned off while its acquire call runs',
      (ctx, args) => _CostWorld.of(ctx).acquireAnswers[args.single! as String] =
          const AcquireNoAnswer('disabled'),
    )
    ..define(
      'the acquire call of {string} rejects with {string}',
      (ctx, args) => _CostWorld.of(ctx).acquireAnswers[args[0]! as String] =
          acquireFailure(args[1]! as String),
    )
    ..define(
      'the acquire call of {string} rejects with {string} and asks to wait {int} seconds',
      (ctx, args) =>
          _CostWorld.of(ctx)
              .acquireAnswers[args[0]! as String] = AcquireRejected(
            args[1]! as String,
            retryAfterSeconds: args[2]! as int,
          ),
    )
    ..define('the refusal asks to wait {int} seconds', (ctx, args) {
      final state = _CostWorld.of(ctx).opened.state;
      expect(state, isA<AcquisitionRefused>());
      expect((state as AcquisitionRefused).retryAfterSeconds, args.single);
    })
    ..define('the refusal asks to wait no time', (ctx, args) {
      final state = _CostWorld.of(ctx).opened.state;
      expect(state, isA<AcquisitionRefused>());
      expect((state as AcquisitionRefused).retryAfterSeconds, isNull);
    })
    ..define(
      'the acquire call of {string} rejects with {string} and the reason {string}',
      (ctx, args) => _CostWorld.of(ctx).acquireAnswers[args[0]! as String] =
          acquireFailure(args[1]! as String, reason: args[2]! as String),
    )
    ..define(
      'the acquire call of {string} rejects with {string} and a reason of {int} characters',
      (ctx, args) {
        final length = args[2]! as int;
        // Markup and a long tail: shown as characters, cut by the host.
        final reason = '<i>Region</i> ${'r' * length}'.substring(0, length);
        ctx.state['acquireReason'] = reason;
        _CostWorld.of(ctx).acquireAnswers[args[0]! as String] = acquireFailure(
          args[1]! as String,
          reason: reason,
        );
      },
    )
    ..define(
      'the acquire call of {string} resolves with the status {string}',
      (ctx, args) => _CostWorld.of(ctx).acquireAnswers[args[0]! as String] =
          AcquireAccepted(pending: args[1] == 'pending'),
    )
    ..define('the getDownload call of {string} rejects with {string}', (
      ctx,
      args,
    ) {
      final world = _CostWorld.of(ctx);
      final plugin = args[0]! as String;
      final code = args[1]! as String;
      if (code == 'not-entitled') {
        world.downloadAnswers[plugin] = downloadFailure(code);
      } else {
        // A failure of the download request itself: the spend's entitlement
        // check (an earlier call) is not scripted to fail.
        world.descriptorAnswers[plugin] = StartDescriptorFailed(code);
      }
    })
    ..define(
      'the getDownload call of {string} rejects with {string} until {int} seconds have passed',
      (ctx, args) {
        final world = _CostWorld.of(ctx);
        world.deniedUntil[args[0]! as String] = world.clock.now().add(
          Duration(seconds: args[2]! as int),
        );
      },
    )
    ..define(
      'the getDownload call of {string} returns an invalid descriptor',
      (ctx, args) =>
          _CostWorld.of(ctx).descriptorAnswers[args.single!
              as String] = const StartDescriptorFailed(
            'plugin-fault',
            reason: 'invalid-descriptor',
          ),
    )
    ..define(
      'a download of {string} is enqueued with the validated descriptor',
      (ctx, args) {
        final world = _CostWorld.of(ctx);
        final requests = world.downloadSink.requests;
        expect(requests, hasLength(1));
        expect(requests.single.title, args.single);
        expect(requests.single.descriptor, same(world.validDescriptor));
        expect(world.downloadSink.entries, hasLength(1));
      },
    )
    ..define('the download of {string} is enqueued', (ctx, args) {
      final world = _CostWorld.of(ctx);
      expect(world.downloadSink.entries, hasLength(1));
      expect(world.downloadSink.entries.single.title, args.single);
    })
    ..define('no download is enqueued', (ctx, args) {
      final world = _CostWorld.of(ctx);
      expect(world.downloadSink.requests, isEmpty);
      expect(world.downloadSink.entries, isEmpty);
    })
    ..define('the error is attributed to {string}', (ctx, args) {
      final state = _CostWorld.of(ctx).opened.state;
      expect(state, isA<AcquisitionDownload>());
      expect((state as AcquisitionDownload).pluginName, args.single);
      expect(state.outcome, isA<DownloadDescriptorRejected>());
    })
    ..define('no spend confirmation is offered again', (ctx, args) async {
      final world = _CostWorld.of(ctx);
      expect(world.acquireCallsTo(world.opened.title.pluginName), 1);
      expect(world.opened.state, isNot(isA<AcquisitionConfirming>()));
      expect(await world.opened.tapPrimaryAction(), ActionGate.unavailable);
    })
    ..define('no spend confirmation is shown', (ctx, args) {
      final world = _CostWorld.of(ctx);
      expect(world.gate, isNot(ActionGate.confirm));
      expect(world.opened.state, isNot(isA<AcquisitionConfirming>()));
      expect(world.acquireCallsTo(world.opened.title.pluginName), 0);
    })
    ..define(
      'the getDownload call of {string} succeeds with a valid descriptor',
      (ctx, args) =>
          _CostWorld.of(ctx).downloadAnswers[args.single! as String] =
              const EntitlementVerified(),
    )
    ..define(
      'the balance of {string} is {int} credits before the user opened {string}',
      (ctx, args) =>
          _CostWorld.of(ctx).balances[args[0]! as String] = args[1]! as int,
    )
    ..define(
      'the refreshed balance of {string} is {int} credits',
      (ctx, args) =>
          _CostWorld.of(ctx).balanceAfter[args[0]! as String] = args[1]! as int,
    )
    ..define('the user taps {string} and confirms', tapAndConfirm)
    ..define('the user tapped {string} and confirmed', tapAndConfirm)
    ..define(
      'the user confirms the confirmation',
      (ctx, args) => _CostWorld.of(ctx).confirmAndAcquire(),
    )
    ..define(
      'the host calls acquire on {string} exactly once with a token that was not used before',
      (ctx, args) {
        final world = _CostWorld.of(ctx);
        expect(world.acquireCallsTo(args.single! as String), 1);
        final token = world.tokens.single;
        expect(world.usedTokens, isNot(contains(token)));
        // 128 random bits, base64url: never predictable or repeated.
        expect(token, matches(RegExp(r'^[A-Za-z0-9_-]{22}$')));
      },
    )
    ..define('the next acquire call uses a different token than the first', (
      ctx,
      args,
    ) async {
      final world = _CostWorld.of(ctx);
      final first = world.tokens.single;
      await world.confirmAndAcquire();
      expect(world.tokens, hasLength(2));
      expect(world.tokens.last, isNot(first));
    })
    ..define('a confirmation token was minted for {string} from {string}', (
      ctx,
      args,
    ) async {
      final world = _CostWorld.of(ctx);
      await world.open(args[0]! as String, args[1]! as String);
      await world.tap(world.ready.decision.action.label);
      world.minted = await world.opened.confirm();
      expect(world.minted, isNotNull);
    })
    ..define('{string} is updated between Confirm and the spend', (
      ctx,
      args,
    ) async {
      final world = _CostWorld.of(ctx);
      final approval = await world.opened.confirm();
      world.generations.raise(
        world.opened.title.pluginId,
        PluginGenerationCause.updated,
      );
      await world.acquire(approval);
      await pumpEventQueue();
    })
    ..define(
      'another account with {int} credits signs in to {string} between Confirm and the spend',
      (ctx, args) async {
        final world = _CostWorld.of(ctx);
        final approval = await world.opened.confirm();
        world.balances[args[1]! as String] = args[0]! as int;
        world.generations.raise(
          world.opened.title.pluginId,
          PluginGenerationCause.account,
        );
        await world.acquire(approval);
        await pumpEventQueue();
      },
    )
    ..define('no attempt for {string} is recorded as spent', (ctx, args) async {
      final attempts = await (await _AuditWorld.of(ctx)).store.list();
      final outcomes = {
        for (final a in attempts)
          if (a.title == args.single) a.outcome,
      };
      expect(outcomes, isNotEmpty);
      expect({
        AcquisitionOutcome.failed,
        AcquisitionOutcome.cancelled,
      }, containsAll(outcomes));
    })
    ..define(
      'the user must confirm {string} again before the plugin {string} is called',
      (ctx, args) async {
        final world = _CostWorld.of(ctx);
        final plugin = args[1]! as String;
        expect(world.opened.state, isA<AcquisitionReady>());
        expect(world.ready.message, startsWith('Nothing was spent: '));
        await world.tap(args[0]! as String);
        expect(world.acquireCallsTo(plugin), 0);
        await world.confirmAndAcquire();
        expect(world.acquireCallsTo(plugin), 1);
      },
    )
    ..define(
      'the balance shown is {string}',
      (ctx, args) => expect(_CostWorld.of(ctx).ready.balanceLabel, args.single),
    )
    ..define('that token is presented for {string} from {string}', (
      ctx,
      args,
    ) async {
      final world = _CostWorld.of(ctx);
      final approval = world.minted!;
      final other = world._fixtureDetails(
        args[0]! as String,
        args[1]! as String,
      );
      final pluginId =
          ((ctx.state['costFixture:${args[1]}']!
                  as Map<String, Object?>)['id']!)
              as String;
      // What the acquire step asks before anything is sent.
      final redemption = world.presented = world.opened.redeemApproval(
        approval,
        pluginId: pluginId,
        sourceId: (other?['id'] as String?) ?? args[0]! as String,
        credits: approval.credits,
      );
      if (redemption is ApprovalRedeemed) {
        await world.acquirePort!.acquire(
          PluginTitle(
            pluginId: pluginId,
            pluginName: args[1]! as String,
            sourceId: redemption.sourceId,
          ),
          redemption.credits,
          redemption,
        );
      }
    })
    ..define('the host refuses the call', (ctx, args) {
      final presented = _CostWorld.of(ctx).presented;
      expect(presented, isA<ApprovalRefused>());
      expect(
        (presented! as ApprovalRefused).refusal,
        ApprovalRefusal.otherTitle,
      );
    })
    ..define('the balance of {string} is refreshed', (ctx, args) {
      final world = _CostWorld.of(ctx);
      expect(world.opened.title.pluginName, args.single);
      final before = world.accountCallsAtAcquire;
      expect(before, isNotNull, reason: 'acquire was not called');
      expect(world.accountPort!.calls, greaterThan(before!));
    })
    ..define('the confirmation adds the warning {string}', (ctx, args) {
      final sheet = _CostWorld.of(ctx).sheet;
      expect(sheet.warning, args.single);
      expect(sheet.texts, contains(args.single));
    })
    ..define('the host verifies {string} with getDownload on {string}', (
      ctx,
      args,
    ) {
      final world = _CostWorld.of(ctx);
      expect(world.opened.title.pluginName, args[1]);
      expect(world.opened.header.title, args[0]);
      final probe = 'getDownload:${world.opened.title.sourceId}';
      expect(world.events, contains(probe));
      expect(
        world.events.indexOf(probe),
        greaterThan(world.events.indexOf('acquire')),
      );
      expect(
        world.opened.state,
        anyOf(isA<AcquisitionEntitled>(), isA<AcquisitionDownload>()),
      );
    })
    ..define('the download of {string} starts without a second spend', (
      ctx,
      args,
    ) {
      final world = _CostWorld.of(ctx);
      expect(world.opened.header.title, args.single);
      // Verified ownership is the hand-off point: the download can start
      // and is queued. One acquire call only.
      final state = world.opened.state;
      expect(state, isA<AcquisitionDownload>());
      expect((state as AcquisitionDownload).outcome, isA<DownloadStarted>());
      expect(world.acquireCallsTo(world.opened.title.pluginName), 1);
      expect(world.opened.state.canRetry, isFalse);
    })
    ..define('the host treats {string} as owned', (ctx, args) async {
      final world = _CostWorld.of(ctx);
      expect(world.opened.header.title, args.single);
      expect(
        world.opened.state,
        anyOf(isA<AcquisitionEntitled>(), isA<AcquisitionDownload>()),
      );
      final attempts = await (await _AuditWorld.of(ctx)).store.list();
      expect(
        [
          for (final a in attempts)
            if (a.title == args.single) a.outcome,
        ],
        [AcquisitionOutcome.completed],
      );
    })
    ..define(
      'the reason text is shown as plain text truncated to {int} characters',
      (ctx, args) {
        final state = _CostWorld.of(ctx).opened.state;
        expect(state, isA<AcquisitionRefused>());
        final reason = ctx.state['acquireReason']! as String;
        final max = args.single! as int;
        expect(reason.length, greaterThan(max));
        expect((state as AcquisitionRefused).detail, reason.substring(0, max));
      },
    )
    ..define('no purchase is recorded for {string}', (ctx, args) async {
      final world = _CostWorld.of(ctx);
      final attempts = await (await _AuditWorld.of(ctx)).store.list();
      expect([
        for (final a in attempts)
          if (a.title == args.single &&
              a.outcome != AcquisitionOutcome.cancelled &&
              a.outcome != AcquisitionOutcome.failed)
            a,
      ], isEmpty);
      expect(world.acquireCallsTo(world.opened.title.pluginName), 0);
      // Nothing from the search badge reached an ownership check.
      expect(world.entitlementPort!.calls, isEmpty);
    });
}

/// The sign-in hand-off (task SRD-208): the real controller's `startSignIn`
/// over a fake sign-in port, and what the screen state shows afterwards.
void _registerSignInSteps(StepRegistry registry) {
  registry
    ..define('the user signs in to {string} successfully', (ctx, args) async {
      final world = _CostWorld.of(ctx);
      world.signInResults[args.single! as String] = const SignInSucceeded();
      await world.opened.startSignIn();
      expect(world.signInPort!.calls, 1);
    })
    ..define('the user cancels the sign-in of {string}', (ctx, args) async {
      final world = _CostWorld.of(ctx);
      world.signInResults[args.single! as String] = const SignInCancelled();
      await world.opened.startSignIn();
      expect(world.signInPort!.calls, 1);
    })
    ..define('the account of {string} stays signed out', (ctx, args) {
      final world = _CostWorld.of(ctx);
      expect(world.opened.title.pluginName, args.single);
      expect(world.signedIn, isNot(contains(args.single)));
      final state = world.opened.state;
      if (state is AcquisitionReady) {
        expect(state.account.signedIn, isFalse);
      } else {
        expect(state, isA<AcquisitionSignInRequired>());
      }
    })
    ..define('the action {string} is available', (ctx, args) {
      final state = _CostWorld.of(ctx).opened.state;
      expect(
        state is AcquisitionReady
            ? state.decision.action.label
            : state.actionLabel,
        args.single,
      );
    })
    ..define('no error dialog is shown', (ctx, args) {
      // The screen shows an error dialog only for the failure states.
      final state = _CostWorld.of(ctx).opened.state;
      expect(
        state,
        isNot(anyOf(isA<AcquisitionFailed>(), isA<AcquisitionRefused>())),
      );
      expect(state.message, anyOf(isNull, contains('Sign in')));
    })
    ..define(
      'the details of {string} from {string} are shown with a refreshed balance',
      (ctx, args) {
        final world = _CostWorld.of(ctx);
        expect(world.opened.header.title, args[0]);
        expect(world.opened.title.pluginName, args[1]);
        final ready = world.ready;
        expect(ready.details.title ?? args[0], args[0]);
        expect(ready.account.signedIn, isTrue);
        expect(ready.balanceLabel, isNotNull);
        expect(ready.balanceLabel, isNot(AcquisitionStrings.balanceUnknown));
        // Details and account were asked again after the sign-in.
        expect(world.detailsCalls, greaterThanOrEqualTo(2));
        expect(world.accountPort!.calls, greaterThanOrEqualTo(2));
      },
    )
    ..define(
      'the plugin {string} receives no acquire call until the user taps the action again',
      (ctx, args) async {
        final world = _CostWorld.of(ctx);
        final plugin = args.single! as String;
        expect(world.acquireCallsTo(plugin), 0);
        // Nothing is confirmed or in flight: only a new tap and a new
        // confirmation reach the plugin.
        expect(world.opened.state, isA<AcquisitionReady>());
        await world.tap(world.ready.decision.action.label);
        expect(world.acquireCallsTo(plugin), 0);
        await world.confirmAndAcquire();
        expect(world.acquireCallsTo(plugin), 1);
      },
    )
    ..define(
      'the acquisition audit log records no completed spend for {string}',
      (ctx, args) async {
        final attempts = await (await _AuditWorld.of(ctx)).store.list();
        expect([
          for (final a in attempts)
            if (a.title == args.single &&
                a.outcome == AcquisitionOutcome.completed)
              a,
        ], isEmpty);
      },
    );
}

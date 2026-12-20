/// Step definitions for the `book-acquisition` domain features. A step that
/// still calls `_pending` throws until the task named by its scenario's `@wip`
/// tag (SRD-206 to SRD-208 and SRD-214) implements it. The fake account plugins are the declarative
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
import 'library_storage_steps.dart' show deviceOfflineKey;
import 'registry.dart';

Never _pending(String step) => throw UnimplementedError(step);

/// Registers the steps of `features/book-acquisition` tagged `@domain`.
void registerBookAcquisitionSteps(StepRegistry registry) {
  _registerAuditSteps(registry);
  _registerCostSteps(registry);
  registry
    ..define(
      'a confirmation token was minted for {string} from {string}',
      (ctx, args) => _pending(
        'a confirmation token was minted for {string} from {string}',
      ),
    )
    ..define(
      'a confirmed acquire call fails without an answer the host records an unknown',
      (ctx, args) => _pending(
        'a confirmed acquire call fails without an answer the host records an unknown',
      ),
    )
    ..define(
      'a download of {string} is enqueued with the validated descriptor',
      (ctx, args) => _pending(
        'a download of {string} is enqueued with the validated descriptor',
      ),
    )
    ..define(
      'entitlement checking of {string} continues in the background',
      (ctx, args) => _pending(
        'entitlement checking of {string} continues in the background',
      ),
    )
    ..define(
      'no download is enqueued',
      (ctx, args) => _pending('no download is enqueued'),
    )
    ..define(
      'no error dialog is shown',
      (ctx, args) => _pending('no error dialog is shown'),
    )
    ..define(
      'no purchase is recorded for {string}',
      (ctx, args) => _pending('no purchase is recorded for {string}'),
    )
    ..define(
      'no spend confirmation is offered again',
      (ctx, args) => _pending('no spend confirmation is offered again'),
    )
    ..define(
      'no spend confirmation is shown',
      (ctx, args) => _pending('no spend confirmation is shown'),
    )
    ..define(
      'that token is presented for {string} from {string}',
      (ctx, args) =>
          _pending('that token is presented for {string} from {string}'),
    )
    ..define(
      'the Downloads list shows {string} as {string}',
      (ctx, args) => _pending('the Downloads list shows {string} as {string}'),
    )
    ..define(
      'the account of {string} stays signed out',
      (ctx, args) => _pending('the account of {string} stays signed out'),
    )
    ..define(
      'the acquire call of {string} exceeds its deadline',
      (ctx, args) =>
          _pending('the acquire call of {string} exceeds its deadline'),
    )
    ..define(
      'the acquire call of {string} rejects with {string}',
      (ctx, args) =>
          _pending('the acquire call of {string} rejects with {string}'),
    )
    ..define(
      'the acquire call of {string} rejects with {string} and a reason of {int} characters',
      (ctx, args) => _pending(
        'the acquire call of {string} rejects with {string} and a reason of {int} characters',
      ),
    )
    ..define(
      'the acquire call of {string} rejects with {string} and the reason {string}',
      (ctx, args) => _pending(
        'the acquire call of {string} rejects with {string} and the reason {string}',
      ),
    )
    ..define(
      'the acquire call of {string} resolves with the status {string}',
      (ctx, args) => _pending(
        'the acquire call of {string} resolves with the status {string}',
      ),
    )
    ..define(
      'the acquisition audit log records no completed spend for {string}',
      (ctx, args) => _pending(
        'the acquisition audit log records no completed spend for {string}',
      ),
    )
    ..define(
      'the action {string} is available',
      (ctx, args) => _pending('the action {string} is available'),
    )
    ..define(
      'the balance of {string} is refreshed',
      (ctx, args) => _pending('the balance of {string} is refreshed'),
    )
    ..define(
      'the balance of {string} is {int} credits before the user opened {string}',
      (ctx, args) => _pending(
        'the balance of {string} is {int} credits before the user opened {string}',
      ),
    )
    ..define(
      'the confirmation adds the warning {string}',
      (ctx, args) => _pending('the confirmation adds the warning {string}'),
    )
    ..define(
      'the detail message reads {string} with the action {string}',
      (ctx, args) => _pending(
        'the detail message reads {string} with the action {string}',
      ),
    )
    ..define(
      'the details of {string} from {string} are shown with a refreshed balance',
      (ctx, args) => _pending(
        'the details of {string} from {string} are shown with a refreshed balance',
      ),
    )
    ..define(
      'the download of {string} is enqueued',
      (ctx, args) => _pending('the download of {string} is enqueued'),
    )
    ..define(
      'the download of {string} starts without a second spend',
      (ctx, args) =>
          _pending('the download of {string} starts without a second spend'),
    )
    ..define(
      'the error is attributed to {string}',
      (ctx, args) => _pending('the error is attributed to {string}'),
    )
    ..define(
      'the getDownload call of {string} rejects with {string}',
      (ctx, args) =>
          _pending('the getDownload call of {string} rejects with {string}'),
    )
    ..define(
      'the getDownload call of {string} rejects with {string} until {int} seconds have passed',
      (ctx, args) => _pending(
        'the getDownload call of {string} rejects with {string} until {int} seconds have passed',
      ),
    )
    ..define(
      'the getDownload call of {string} returns an invalid descriptor',
      (ctx, args) => _pending(
        'the getDownload call of {string} returns an invalid descriptor',
      ),
    )
    ..define(
      'the getDownload call of {string} succeeds with a valid descriptor',
      (ctx, args) => _pending(
        'the getDownload call of {string} succeeds with a valid descriptor',
      ),
    )
    ..define(
      'the host calls acquire on {string} exactly once with a token that was not used before',
      (ctx, args) => _pending(
        'the host calls acquire on {string} exactly once with a token that was not used before',
      ),
    )
    ..define(
      'the host refuses the call',
      (ctx, args) => _pending('the host refuses the call'),
    )
    ..define(
      'the host treats {string} as owned',
      (ctx, args) => _pending('the host treats {string} as owned'),
    )
    ..define(
      'the host verifies {string} with getDownload on {string}',
      (ctx, args) =>
          _pending('the host verifies {string} with getDownload on {string}'),
    )
    ..define(
      'the next acquire call uses a different token than the first',
      (ctx, args) => _pending(
        'the next acquire call uses a different token than the first',
      ),
    )
    ..define(
      'the plugin {string} receives no acquire call until the user taps the action again',
      (ctx, args) => _pending(
        'the plugin {string} receives no acquire call until the user taps the action again',
      ),
    )
    ..define(
      'the reason text is shown as plain text truncated to {int} characters',
      (ctx, args) => _pending(
        'the reason text is shown as plain text truncated to {int} characters',
      ),
    )
    ..define(
      'the refreshed balance of {string} is {int} credits',
      (ctx, args) =>
          _pending('the refreshed balance of {string} is {int} credits'),
    )
    ..define(
      'the user cancels the sign-in of {string}',
      (ctx, args) => _pending('the user cancels the sign-in of {string}'),
    )
    ..define(
      'the user confirms the confirmation',
      (ctx, args) => _pending('the user confirms the confirmation'),
    )
    ..define(
      'the user leaves the details screen',
      (ctx, args) => _pending('the user leaves the details screen'),
    )
    ..define(
      'the user signs in to {string} successfully',
      (ctx, args) => _pending('the user signs in to {string} successfully'),
    )
    ..define(
      'the user tapped {string} and confirmed',
      (ctx, args) => _pending('the user tapped {string} and confirmed'),
    )
    ..define(
      'the user taps {string} and confirms',
      (ctx, args) => _pending('the user taps {string} and confirms'),
    );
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

  /// Acquire calls the fake plugins received, by plugin name. Until the
  /// acquire step exists (task SRD-206) this stands in for it: an approval
  /// reaches a plugin only through [AcquisitionController.redeemApproval].
  final acquireCalls = <String, int>{};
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
    final built = AcquisitionController(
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
      connectivity: _StepConnectivity(ctx),
      clock: clock,
      audit: (await _AuditWorld.of(ctx)).store,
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
    if (a['signedIn'] != true) return const AcquisitionAccount.signedOut();
    final f = _fixtureDetails(title, plugin);
    return AcquisitionAccount.signedIn(
      balance: balances[plugin] ?? a['balance'] as int?,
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

  /// What the acquire step does with [approval] before calling the plugin:
  /// redeem it, and call the plugin only when it covers this title.
  void acquire(SpendApproval? approval) {
    if (approval == null) return;
    final redemption = opened.redeemApproval(
      approval,
      pluginId: opened.title.pluginId,
      sourceId: opened.title.sourceId,
      credits: approval.credits,
    );
    if (redemption is ApprovalRedeemed) {
      final plugin = opened.title.pluginName;
      acquireCalls[plugin] = (acquireCalls[plugin] ?? 0) + 1;
    }
  }

  int acquireCallsTo(String plugin) => acquireCalls[plugin] ?? 0;
}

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
    ..define(
      '{int} seconds pass on the acquisition clock',
      (ctx, args) =>
          _CostWorld.of(ctx).clock
              .advance(Duration(seconds: args.single! as int)),
    )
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
        expect(world.opened.state, isA<AcquisitionConfirming>());
        world.acquire(await world.opened.confirm());
        expect(world.acquireCallsTo(plugin), 1);
      },
    )
    ..define('the user double-taps Confirm', (ctx, args) async {
      final world = _CostWorld.of(ctx);
      final both = await Future.wait([
        world.opened.confirm(),
        world.opened.confirm(),
      ]);
      // Whatever came back reaches the acquire step, twice each.
      for (final approval in both) {
        world
          ..acquire(approval)
          ..acquire(approval);
      }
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

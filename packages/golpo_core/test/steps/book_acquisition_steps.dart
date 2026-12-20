/// Step definitions for the `book-acquisition` domain features. Every step
/// throws until the task named by its scenario's `@wip` tag (SRD-202 to SRD-208
/// and SRD-214) implements it. The fake account plugins are the declarative
/// fixtures in `test/fixtures/fake_plugins` (see its README).
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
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
      'no acquisition action is offered',
      (ctx, args) => _pending('no acquisition action is offered'),
    )
    ..define(
      'no confirmation is shown',
      (ctx, args) => _pending('no confirmation is shown'),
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
      'the account call of {string} rejects with {string}',
      (ctx, args) =>
          _pending('the account call of {string} rejects with {string}'),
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
      'the acquisition audit log has no attempt for {string}',
      (ctx, args) =>
          _pending('the acquisition audit log has no attempt for {string}'),
    )
    ..define(
      'the acquisition audit log records no completed spend for {string}',
      (ctx, args) => _pending(
        'the acquisition audit log records no completed spend for {string}',
      ),
    )
    ..define(
      'the acquisition audit log records {string} for {string}',
      (ctx, args) =>
          _pending('the acquisition audit log records {string} for {string}'),
    )
    ..define(
      'the action {string} is available',
      (ctx, args) => _pending('the action {string} is available'),
    )
    ..define(
      'the balance label reads {string}',
      (ctx, args) => _pending('the balance label reads {string}'),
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
      'the confirmation is shown for {string} from {string} costing {int} credit',
      (ctx, args) => _pending(
        'the confirmation is shown for {string} from {string} costing {int} credit',
      ),
    )
    ..define(
      'the confirmation shows the cost of {int} credits with the notice {string}',
      (ctx, args) => _pending(
        'the confirmation shows the cost of {int} credits with the notice {string}',
      ),
    )
    ..define(
      'the confirmation shows the refreshed cost of {int} credit',
      (ctx, args) =>
          _pending('the confirmation shows the refreshed cost of {int} credit'),
    )
    ..define(
      'the detail message reads {string}',
      (ctx, args) => _pending('the detail message reads {string}'),
    )
    ..define(
      'the detail message reads {string} with the action {string}',
      (ctx, args) => _pending(
        'the detail message reads {string} with the action {string}',
      ),
    )
    ..define(
      'the detail state is {string} with the message {string}',
      (ctx, args) =>
          _pending('the detail state is {string} with the message {string}'),
    )
    ..define(
      'the details call of {string} rejects with {string} and the reason {string}',
      (ctx, args) => _pending(
        'the details call of {string} rejects with {string} and the reason {string}',
      ),
    )
    ..define(
      'the details of {string} from {string} are shown with a refreshed balance',
      (ctx, args) => _pending(
        'the details of {string} from {string} are shown with a refreshed balance',
      ),
    )
    ..define(
      'the details of {string} from {string} now list {int} credits for the method {string}',
      (ctx, args) => _pending(
        'the details of {string} from {string} now list {int} credits for the method {string}',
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
      'the header still shows {string} and {string}',
      (ctx, args) => _pending('the header still shows {string} and {string}'),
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
      'the last known balance of {string} is {int} credits, updated yesterday',
      (ctx, args) => _pending(
        'the last known balance of {string} is {int} credits, updated yesterday',
      ),
    )
    ..define(
      'the next acquire call uses a different token than the first',
      (ctx, args) => _pending(
        'the next acquire call uses a different token than the first',
      ),
    )
    ..define(
      'the plugin {string} receives a second details call for {string}',
      (ctx, args) => _pending(
        'the plugin {string} receives a second details call for {string}',
      ),
    )
    ..define(
      'the plugin {string} receives exactly {int} acquire call',
      (ctx, args) =>
          _pending('the plugin {string} receives exactly {int} acquire call'),
    )
    ..define(
      'the plugin {string} receives no acquire call',
      (ctx, args) => _pending('the plugin {string} receives no acquire call'),
    )
    ..define(
      'the plugin {string} receives no acquire call until the user confirms',
      (ctx, args) => _pending(
        'the plugin {string} receives no acquire call until the user confirms',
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
      'the user cancels the confirmation',
      (ctx, args) => _pending('the user cancels the confirmation'),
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
      'the user double-taps Confirm',
      (ctx, args) => _pending('the user double-taps Confirm'),
    )
    ..define(
      'the user leaves the details screen',
      (ctx, args) => _pending('the user leaves the details screen'),
    )
    ..define(
      'the user opened the details of {string} from {string}',
      (ctx, args) =>
          _pending('the user opened the details of {string} from {string}'),
    )
    ..define(
      'the user signs in to {string} successfully',
      (ctx, args) => _pending('the user signs in to {string} successfully'),
    )
    ..define(
      'the user tapped {string}',
      (ctx, args) => _pending('the user tapped {string}'),
    )
    ..define(
      'the user tapped {string} and confirmed',
      (ctx, args) => _pending('the user tapped {string} and confirmed'),
    )
    ..define(
      'the user taps {string}',
      (ctx, args) => _pending('the user taps {string}'),
    )
    ..define(
      'the user taps {string} and confirms',
      (ctx, args) => _pending('the user taps {string} and confirms'),
    )
    ..define(
      '{int} seconds pass on the acquisition clock',
      (ctx, args) => _pending('{int} seconds pass on the acquisition clock'),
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
  CostDecision? decision;
  AcquireMethodVerdict? verdict;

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
    ..define('the user opens the details of {string} from {string}', (
      ctx,
      args,
    ) {
      final world = _CostWorld.of(ctx);
      final title = args[0]! as String;
      final plugin = args[1]! as String;
      world.decision = const CostAuthority().derive(
        details: world.details(title, plugin),
        account: world.account(title, plugin),
        inLibrary: world.inLibrary(title, plugin),
        searchBadge: world.badge(title),
      );
      // The search badge never changes the action.
      final unhinted = const CostAuthority().derive(
        details: world.details(title, plugin),
        account: world.account(title, plugin),
        inLibrary: world.inLibrary(title, plugin),
      );
      expect(world.decision!.action.label, unhinted.action.label);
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
    });
}

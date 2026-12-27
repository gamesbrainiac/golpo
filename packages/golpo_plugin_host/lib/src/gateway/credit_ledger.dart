/// Credit balance monitoring (task 4.22 of add-plugin-runtime; design D16;
/// plugin-host-api spec, "Credit balance monitoring"; threat T4).
///
/// The host cannot see inside a store, but it sees the balance the plugin
/// reports. [CreditLedger] keeps, per plugin, the last reported
/// `creditBalance` (the baseline) and the confirmed spends not yet seen as a
/// drop (allowances). Every balance read is reconciled against them:
///
/// | situation | outcome |
/// | --- | --- |
/// | first balance, or first after a sign-in or sign-out | becomes the baseline |
/// | same balance | nothing |
/// | higher balance (refund, monthly grant) | new baseline, info entry, never an alert |
/// | drop covered by confirmed spends | allowances consumed, info entry |
/// | drop smaller than the confirmed spend | the rest stays allowed for [creditLateBillingWindow] (late billing), then expires |
/// | drop with no confirmed spend | suspend, audit entry, alert [CreditAlertKind.unconfirmedSpend] |
/// | drop larger than the confirmed spends | suspend, audit entry, alert [CreditAlertKind.exceededConfirmation] for the excess |
/// | signed out, or no balance reported | not compared; the baseline stays |
/// | read failed or timed out | not a read at all (never zero); the baseline and allowances stay for the next read |
///
/// Decisions where D16 is silent (the safer option, documented here):
/// - **Unexplained drop** between two reads suspends, as D16 says, even
///   though the user may have spent on the store's website or another
///   device: the alert says so ([CreditAlert.hint]) and the user turns the
///   plugin back on.
/// - **Late billing**: a confirmed spend not (fully) seen right after the
///   `acquire` stays as an allowance that a later drop may consume, for
///   [creditLateBillingWindow] after the confirmation was used. Allowances
///   are consumed oldest first and each credit only once.
/// - **Account identity**: the summary has no account id (only a display
///   name the plugin controls), so the baseline is reset only by what the
///   host itself sees: a sign-in or sign-out through the gateway
///   ([signedIn], [signedOut]). A plugin that reports "signed out" or a new
///   display name does not reset it, so it cannot hide a drop that way.
///   Sign-out also drops the allowances (they belong to the old session).
/// - **Persistence**: baseline, allowances and alerts survive a restart
///   ([LibraryCreditLedgerStore], tables `plugin_credit_ledger` and
///   `plugin_credit_alerts`), like the credit-drop suspension itself.
///
/// What this control cannot do (T4 residual risk): the balance is the
/// plugin's word. A lying plugin can report a constant (or any) balance
/// while it spends through `fetch`, and the ledger sees nothing. What bounds
/// that is outside the balances: the plugin gets no spend token without the
/// user's confirmation, an honest store's idempotency key stops replays of
/// one confirmation, and the user's purchase history at the store shows
/// every charge. The ledger catches an honest-reporting plugin (or store)
/// that spends more than the user confirmed, not a dishonest one.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import '../runtime/host_bridge.dart';
import '../runtime/plugin_scheduler.dart' show CallCancellation;
import '../runtime/runtime_errors.dart';

/// What kind of credit drop an alert reports.
enum CreditAlertKind {
  /// The balance dropped and no confirmed spend explains it ("spent outside
  /// Golpo?").
  unconfirmedSpend('unconfirmed-spend'),

  /// The balance dropped by more than the user confirmed ("the plugin spent
  /// more than you confirmed").
  exceededConfirmation('exceeded-confirmation');

  const CreditAlertKind(this.wireName);

  final String wireName;

  static CreditAlertKind? fromWireName(String name) {
    for (final k in values) {
      if (k.wireName == name) return k;
    }
    return null;
  }
}

/// A host alert about credits a plugin used without the user's confirmation.
/// Every field is host-made (numbers, the host's ids and the item ids the
/// app confirmed); no plugin text.
final class CreditAlert {
  const CreditAlert({
    required this.id,
    required this.pluginId,
    required this.kind,
    required this.creditsLost,
    required this.balanceBefore,
    required this.balanceAfter,
    required this.confirmedCredits,
    required this.itemIds,
    required this.raisedAt,
    this.previousReadAt,
    this.acknowledgedAt,
  });

  /// Unique per store, increasing.
  final int id;
  final String pluginId;
  final CreditAlertKind kind;

  /// The credits no confirmation explains.
  final int creditsLost;

  /// The baseline the drop was measured from.
  final int balanceBefore;

  /// The balance that showed the drop.
  final int balanceAfter;

  /// The confirmed credits that were still expected when the drop was seen
  /// (0 for [CreditAlertKind.unconfirmedSpend]).
  final int confirmedCredits;

  /// The titles of those confirmed spends.
  final List<String> itemIds;

  /// When the drop was seen.
  final DateTime raisedAt;

  /// When the baseline was read, if known.
  final DateTime? previousReadAt;

  /// When the user acknowledged the alert; null while it is open.
  final DateTime? acknowledgedAt;

  bool get acknowledged => acknowledgedAt != null;

  /// The alert's headline, naming the plugin ([pluginName] is the installed
  /// plugin's display name) and the credits lost, for example "Mock Store
  /// used 2 credits without your confirmation".
  String describe(String pluginName) {
    final credits = creditsLost == 1 ? '1 credit' : '$creditsLost credits';
    return switch (kind) {
      CreditAlertKind.unconfirmedSpend =>
        '$pluginName used $credits without your confirmation',
      CreditAlertKind.exceededConfirmation =>
        '$pluginName used $credits more than you confirmed',
    };
  }

  /// The line under the headline: what the user can do.
  String get hint => switch (kind) {
    CreditAlertKind.unconfirmedSpend =>
      'Did you spend them yourself on the store\'s website or another '
          'device? Then you can turn the plugin back on. Otherwise check '
          'your purchase history at the store.',
    CreditAlertKind.exceededConfirmation =>
      'Check your purchase history at the store. The plugin stays paused '
          'until you turn it back on.',
  };

  CreditAlert _acknowledgedAt(DateTime at) => CreditAlert(
    id: id,
    pluginId: pluginId,
    kind: kind,
    creditsLost: creditsLost,
    balanceBefore: balanceBefore,
    balanceAfter: balanceAfter,
    confirmedCredits: confirmedCredits,
    itemIds: itemIds,
    raisedAt: raisedAt,
    previousReadAt: previousReadAt,
    acknowledgedAt: at,
  );

  CreditAlert _withId(int id) => CreditAlert(
    id: id,
    pluginId: pluginId,
    kind: kind,
    creditsLost: creditsLost,
    balanceBefore: balanceBefore,
    balanceAfter: balanceAfter,
    confirmedCredits: confirmedCredits,
    itemIds: itemIds,
    raisedAt: raisedAt,
    previousReadAt: previousReadAt,
    acknowledgedAt: acknowledgedAt,
  );

  @override
  String toString() =>
      'CreditAlert($id, $pluginId, ${kind.wireName}, $creditsLost lost'
      '${acknowledged ? ', acknowledged' : ''})';
}

/// A confirmed spend not yet (fully) seen as a drop.
final class CreditAllowance {
  const CreditAllowance({
    required this.credits,
    required this.remaining,
    required this.itemId,
    required this.since,
    required this.expiresAt,
  });

  /// What the user confirmed.
  final int credits;

  /// What a later drop may still consume.
  final int remaining;
  final String itemId;

  /// When the confirmation was used.
  final DateTime since;

  /// The first instant it no longer explains a drop.
  final DateTime expiresAt;

  CreditAllowance _consumed(int n) => CreditAllowance(
    credits: credits,
    remaining: remaining - n,
    itemId: itemId,
    since: since,
    expiresAt: expiresAt,
  );

  Map<String, Object?> _toJson() => {
    'credits': credits,
    'remaining': remaining,
    'item': itemId,
    'sinceUs': since.toUtc().microsecondsSinceEpoch,
    'expiresUs': expiresAt.toUtc().microsecondsSinceEpoch,
  };

  static CreditAllowance? _fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final credits = json['credits'];
    final remaining = json['remaining'];
    final item = json['item'];
    final since = json['sinceUs'];
    final expires = json['expiresUs'];
    if (credits is! int ||
        remaining is! int ||
        item is! String ||
        since is! int ||
        expires is! int) {
      return null;
    }
    return CreditAllowance(
      credits: credits,
      remaining: remaining,
      itemId: item,
      since: DateTime.fromMicrosecondsSinceEpoch(since, isUtc: true),
      expiresAt: DateTime.fromMicrosecondsSinceEpoch(expires, isUtc: true),
    );
  }
}

/// The stored state of one plugin's ledger.
final class CreditLedgerRecord {
  const CreditLedgerRecord({
    required this.pluginId,
    this.balance,
    this.observedAt,
    this.allowances = const [],
  });

  final String pluginId;

  /// The baseline; null when none is known (never read, or reset).
  final int? balance;

  /// When [balance] was read.
  final DateTime? observedAt;

  /// Oldest first.
  final List<CreditAllowance> allowances;
}

/// Where the ledger keeps its state and alerts. [LibraryCreditLedgerStore]
/// is the database one; [InMemoryCreditLedgerStore] serves tests.
abstract interface class CreditLedgerStore {
  Future<CreditLedgerRecord?> load(String pluginId);

  Future<void> save(CreditLedgerRecord record);

  /// Every alert, oldest first.
  Future<List<CreditAlert>> loadAlerts();

  /// Stores [alert] (its id is ignored) and returns its new id. Keeps at
  /// most [maxCreditAlertsPerPlugin] alerts of its plugin, dropping the
  /// oldest.
  Future<int> addAlert(CreditAlert alert);

  Future<void> acknowledge(int id, DateTime at);

  /// Forgets the state and every alert of [pluginId] (removal).
  Future<void> deleteForPlugin(String pluginId);
}

/// A [CreditLedgerStore] that lasts as long as the object.
final class InMemoryCreditLedgerStore implements CreditLedgerStore {
  final _records = <String, CreditLedgerRecord>{};
  final _alerts = <CreditAlert>[];
  var _nextId = 1;

  @override
  Future<CreditLedgerRecord?> load(String pluginId) async => _records[pluginId];

  @override
  Future<void> save(CreditLedgerRecord record) async =>
      _records[record.pluginId] = record;

  @override
  Future<List<CreditAlert>> loadAlerts() async => List.of(_alerts);

  @override
  Future<int> addAlert(CreditAlert alert) async {
    final id = _nextId++;
    _alerts.add(alert._withId(id));
    final mine = [
      for (final a in _alerts)
        if (a.pluginId == alert.pluginId) a,
    ];
    final excess = mine.length - maxCreditAlertsPerPlugin;
    if (excess > 0) {
      final drop = mine.take(excess).map((a) => a.id).toSet();
      _alerts.removeWhere((a) => drop.contains(a.id));
    }
    return id;
  }

  @override
  Future<void> acknowledge(int id, DateTime at) async {
    final i = _alerts.indexWhere((a) => a.id == id);
    if (i >= 0) _alerts[i] = _alerts[i]._acknowledgedAt(at);
  }

  @override
  Future<void> deleteForPlugin(String pluginId) async {
    _records.remove(pluginId);
    _alerts.removeWhere((a) => a.pluginId == pluginId);
  }
}

/// `CREATE TABLE plugin_credit_ledger`: one row per plugin, the baseline
/// and the allowances as JSON.
const String createCreditLedgerTableSql =
    'CREATE TABLE plugin_credit_ledger ('
    'plugin_id TEXT NOT NULL PRIMARY KEY, '
    'balance INTEGER, '
    'observed_us INTEGER, '
    'allowances TEXT NOT NULL'
    ') WITHOUT ROWID';

/// `CREATE TABLE plugin_credit_alerts`: one row per alert.
const String createCreditAlertsTableSql =
    'CREATE TABLE plugin_credit_alerts ('
    'id INTEGER PRIMARY KEY AUTOINCREMENT, '
    'plugin_id TEXT NOT NULL, '
    'kind TEXT NOT NULL, '
    'credits_lost INTEGER NOT NULL, '
    'balance_before INTEGER NOT NULL, '
    'balance_after INTEGER NOT NULL, '
    'confirmed_credits INTEGER NOT NULL, '
    'item_ids TEXT NOT NULL, '
    'previous_read_us INTEGER, '
    'raised_us INTEGER NOT NULL, '
    'acknowledged_us INTEGER)';

/// The [CreditLedgerStore] in the library database (feature `plugin`,
/// version [pluginCreditLedgerVersion]).
final class LibraryCreditLedgerStore implements CreditLedgerStore {
  LibraryCreditLedgerStore(this._db);

  final LibraryDatabase _db;

  static int _us(DateTime t) => t.toUtc().microsecondsSinceEpoch;

  static DateTime? _time(int? us) =>
      us == null ? null : DateTime.fromMicrosecondsSinceEpoch(us, isUtc: true);

  @override
  Future<CreditLedgerRecord?> load(String pluginId) async {
    final rows = await _db
        .customSelect(
          'SELECT balance, observed_us, allowances FROM plugin_credit_ledger '
          'WHERE plugin_id = ?',
          variables: [Variable<String>(pluginId)],
        )
        .get();
    if (rows.isEmpty) return null;
    final r = rows.single;
    final allowances = <CreditAllowance>[];
    try {
      final list = jsonDecode(r.read<String>('allowances'));
      if (list is List<Object?>) {
        for (final item in list) {
          final a = CreditAllowance._fromJson(item);
          if (a != null) allowances.add(a);
        }
      }
    } on FormatException {
      // An unreadable list allows nothing: the safe side.
    }
    return CreditLedgerRecord(
      pluginId: pluginId,
      balance: r.readNullable<int>('balance'),
      observedAt: _time(r.readNullable<int>('observed_us')),
      allowances: allowances,
    );
  }

  @override
  Future<void> save(CreditLedgerRecord record) => _db.customInsert(
    'INSERT OR REPLACE INTO plugin_credit_ledger '
    '(plugin_id, balance, observed_us, allowances) VALUES (?, ?, ?, ?)',
    variables: [
      Variable<String>(record.pluginId),
      Variable<int>(record.balance),
      Variable<int>(record.observedAt == null ? null : _us(record.observedAt!)),
      Variable<String>(
        jsonEncode([for (final a in record.allowances) a._toJson()]),
      ),
    ],
    updates: const {},
  );

  @override
  Future<List<CreditAlert>> loadAlerts() async {
    final rows = await _db
        .customSelect('SELECT * FROM plugin_credit_alerts ORDER BY id')
        .get();
    final out = <CreditAlert>[];
    for (final r in rows) {
      final kind = CreditAlertKind.fromWireName(r.read<String>('kind'));
      if (kind == null) continue;
      var items = const <String>[];
      try {
        final decoded = jsonDecode(r.read<String>('item_ids'));
        if (decoded is List<Object?>) {
          items = decoded.whereType<String>().toList();
        }
      } on FormatException {
        // Keep the alert without its titles.
      }
      out.add(
        CreditAlert(
          id: r.read<int>('id'),
          pluginId: r.read<String>('plugin_id'),
          kind: kind,
          creditsLost: r.read<int>('credits_lost'),
          balanceBefore: r.read<int>('balance_before'),
          balanceAfter: r.read<int>('balance_after'),
          confirmedCredits: r.read<int>('confirmed_credits'),
          itemIds: List.unmodifiable(items),
          previousReadAt: _time(r.readNullable<int>('previous_read_us')),
          raisedAt: _time(r.read<int>('raised_us'))!,
          acknowledgedAt: _time(r.readNullable<int>('acknowledged_us')),
        ),
      );
    }
    return out;
  }

  @override
  Future<int> addAlert(CreditAlert alert) async {
    final id = await _db.customInsert(
      'INSERT INTO plugin_credit_alerts (plugin_id, kind, credits_lost, '
      'balance_before, balance_after, confirmed_credits, item_ids, '
      'previous_read_us, raised_us, acknowledged_us) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      variables: [
        Variable<String>(alert.pluginId),
        Variable<String>(alert.kind.wireName),
        Variable<int>(alert.creditsLost),
        Variable<int>(alert.balanceBefore),
        Variable<int>(alert.balanceAfter),
        Variable<int>(alert.confirmedCredits),
        Variable<String>(jsonEncode(alert.itemIds)),
        Variable<int>(
          alert.previousReadAt == null ? null : _us(alert.previousReadAt!),
        ),
        Variable<int>(_us(alert.raisedAt)),
        Variable<int>(
          alert.acknowledgedAt == null ? null : _us(alert.acknowledgedAt!),
        ),
      ],
      updates: const {},
    );
    await _db.customStatement(
      'DELETE FROM plugin_credit_alerts WHERE plugin_id = ? AND id NOT IN '
      '(SELECT id FROM plugin_credit_alerts WHERE plugin_id = ? '
      'ORDER BY id DESC LIMIT ?)',
      [alert.pluginId, alert.pluginId, maxCreditAlertsPerPlugin],
    );
    return id;
  }

  @override
  Future<void> acknowledge(int id, DateTime at) => _db.customStatement(
    'UPDATE plugin_credit_alerts SET acknowledged_us = ? '
    'WHERE id = ? AND acknowledged_us IS NULL',
    [_us(at), id],
  );

  @override
  Future<void> deleteForPlugin(String pluginId) async {
    await _db.customStatement(
      'DELETE FROM plugin_credit_ledger WHERE plugin_id = ?',
      [pluginId],
    );
    await _db.customStatement(
      'DELETE FROM plugin_credit_alerts WHERE plugin_id = ?',
      [pluginId],
    );
  }
}

/// What reconciling one balance read found.
enum CreditCheckOutcome {
  /// No balance to compare: signed out, or none reported.
  notCompared,

  /// The first balance (or the first after a reset) became the baseline.
  baselineSet,

  /// Same as the baseline.
  unchanged,

  /// Higher than the baseline (refund, grant).
  increased,

  /// A drop that confirmed spends explain.
  confirmedSpend,

  /// A drop no confirmation explains: the plugin was suspended and an
  /// alert raised.
  violation,
}

/// The result of [CreditLedger.observe].
final class CreditCheck {
  const CreditCheck(this.outcome, {this.alert});

  final CreditCheckOutcome outcome;

  /// The alert raised, for [CreditCheckOutcome.violation].
  final CreditAlert? alert;

  @override
  String toString() => 'CreditCheck(${outcome.name})';
}

/// Suspends a plugin (the app passes `PluginScheduler.suspend`).
typedef CreditSuspender = Future<void> Function(
  String pluginId,
  SuspensionReason reason,
);

/// The credit ledger of every account plugin. See the library comment for
/// the rules. `PluginGateway` feeds it every `getAccount` result and
/// brackets every `acquire` with fresh reads inside [exclusive].
final class CreditLedger {
  /// [suspender] takes a plugin out of service (`PluginScheduler.suspend`);
  /// [logSink] receives the audit and info entries (the plugin log); [now] is
  /// the clock.
  CreditLedger({
    required CreditSuspender suspender,
    CreditLedgerStore? store,
    PluginLogSink? logSink,
    DateTime Function()? now,
  }) : _suspend = suspender,
       _store = store ?? InMemoryCreditLedgerStore(),
       _log = logSink,
       _now = now ?? DateTime.now;

  final CreditSuspender _suspend;
  final CreditLedgerStore _store;
  final PluginLogSink? _log;
  final DateTime Function() _now;

  final _records = <String, Future<CreditLedgerRecord>>{};
  final _tails = <String, Future<void>>{};
  final _changes = StreamController<CreditAlert>.broadcast();
  Future<List<CreditAlert>>? _alerts;
  bool _disposed = false;

  /// Every alert raised or acknowledged, as it is now.
  Stream<CreditAlert> get changes => _changes.stream;

  /// Runs [body] after every earlier [exclusive] body of [pluginId] ended,
  /// so that an `acquire` and its before and after reads form one sequence
  /// that no other balance read of the plugin interleaves with. When
  /// [cancellation] fires while waiting, [body] starts at once (it is
  /// expected to fail fast on the cancelled token); later bodies still wait
  /// for the earlier ones.
  Future<T> exclusive<T>(
    String pluginId,
    Future<T> Function() body, {
    CallCancellation? cancellation,
  }) async {
    final previous = _tails[pluginId] ?? Future<void>.value();
    final done = Completer<void>();
    final tail = Future.wait([previous, done.future]);
    _tails[pluginId] = tail;
    try {
      if (cancellation == null) {
        await previous;
      } else {
        await Future.any([previous, cancellation.whenCancelled]);
      }
      return await body();
    } finally {
      done.complete();
      unawaited(
        tail.then((_) {
          if (identical(_tails[pluginId], tail)) _tails.remove(pluginId);
        }),
      );
    }
  }

  /// The baseline of [pluginId], or null.
  Future<int?> baselineOf(String pluginId) async =>
      (await _record(pluginId)).balance;

  /// The open allowances of [pluginId] at the clock's now, oldest first.
  Future<List<CreditAllowance>> allowancesOf(String pluginId) async {
    final now = _now();
    return [
      for (final a in (await _record(pluginId)).allowances)
        if (now.isBefore(a.expiresAt)) a,
    ];
  }

  /// Reconciles one balance read of [pluginId] (see the library comment).
  /// [entryPoint] names the call that read it, for the audit entry.
  Future<CreditCheck> observe(
    String pluginId,
    PluginAccountSummary summary, {
    String entryPoint = 'getAccount',
  }) async {
    final record = await _record(pluginId);
    final balance = summary.creditBalance;
    if (!summary.signedIn || balance == null) {
      return const CreditCheck(CreditCheckOutcome.notCompared);
    }
    final now = _now();
    final open = [
      for (final a in record.allowances)
        if (now.isBefore(a.expiresAt)) a,
    ];
    final base = record.balance;
    if (base == null) {
      await _save(pluginId, record, balance, now, open);
      return const CreditCheck(CreditCheckOutcome.baselineSet);
    }
    if (balance >= base) {
      await _save(pluginId, record, balance, now, open);
      if (balance == base) {
        return const CreditCheck(CreditCheckOutcome.unchanged);
      }
      _info(
        pluginId,
        entryPoint,
        'credit balance rose by ${balance - base} (refund or grant)',
        {'balanceBefore': base, 'balanceAfter': balance},
      );
      return const CreditCheck(CreditCheckOutcome.increased);
    }
    final drop = base - balance;
    var explained = 0;
    final expected = open.fold<int>(0, (n, a) => n + a.remaining);
    final items = [for (final a in open) a.itemId];
    final left = <CreditAllowance>[];
    for (final a in open) {
      final take = min(drop - explained, a.remaining);
      explained += take;
      if (a.remaining - take > 0) left.add(a._consumed(take));
    }
    final unexplained = drop - explained;
    await _save(pluginId, record, balance, now, left);
    if (unexplained == 0) {
      _info(pluginId, entryPoint, 'confirmed spend of $drop credit(s) seen', {
        'balanceBefore': base,
        'balanceAfter': balance,
        'items': items,
        'stillExpected': expected - drop,
      });
      return const CreditCheck(CreditCheckOutcome.confirmedSpend);
    }
    final kind = expected > 0
        ? CreditAlertKind.exceededConfirmation
        : CreditAlertKind.unconfirmedSpend;
    final alert = await _raise(
      CreditAlert(
        id: 0,
        pluginId: pluginId,
        kind: kind,
        creditsLost: unexplained,
        balanceBefore: base,
        balanceAfter: balance,
        confirmedCredits: expected,
        itemIds: List.unmodifiable(items),
        previousReadAt: record.observedAt,
        raisedAt: now,
      ),
      entryPoint,
    );
    return CreditCheck(CreditCheckOutcome.violation, alert: alert);
  }

  /// Records that the user's confirmation of [credits] credits for
  /// [itemId] was used for an `acquire` of [pluginId]: a later drop of up to
  /// [credits] is explained, until [creditLateBillingWindow] from now.
  Future<CreditAllowance?> confirmedSpend(
    String pluginId, {
    required int credits,
    required String itemId,
  }) async {
    if (credits <= 0) return null;
    final record = await _record(pluginId);
    final now = _now();
    final allowance = CreditAllowance(
      credits: credits,
      remaining: credits,
      itemId: itemId,
      since: now,
      expiresAt: now.add(creditLateBillingWindow),
    );
    await _put(
      CreditLedgerRecord(
        pluginId: pluginId,
        balance: record.balance,
        observedAt: record.observedAt,
        allowances: [
          for (final a in record.allowances)
            if (now.isBefore(a.expiresAt)) a,
          allowance,
        ],
      ),
    );
    return allowance;
  }

  /// Takes back the [allowance] of a [confirmedSpend] that was refused before
  /// the plugin was called.
  Future<void> withdrawSpend(
    String pluginId,
    CreditAllowance? allowance,
  ) async {
    if (allowance == null) return;
    final record = await _record(pluginId);
    await _put(
      CreditLedgerRecord(
        pluginId: pluginId,
        balance: record.balance,
        observedAt: record.observedAt,
        allowances: [
          for (final a in record.allowances)
            if (!identical(a, allowance)) a,
        ],
      ),
    );
  }

  /// Writes a host info entry that a read around an `acquire` of [pluginId]
  /// gave no usable balance ([stage] `before` or `after` the call
  /// [entryPoint]; [why] host-made).
  void noteUnverified(
    String pluginId,
    String entryPoint,
    String stage,
    String why,
  ) => _info(
    pluginId,
    entryPoint,
    'credit balance $stage acquire not available ($why); '
    'checked at the next balance read',
    {'stage': stage, 'why': why},
  );

  /// The user signed in through the host: the account may be another one,
  /// so the baseline is forgotten (the allowances stay: a late bill of the
  /// same account may still come).
  Future<void> signedIn(String pluginId) async {
    final record = await _record(pluginId);
    await _put(
      CreditLedgerRecord(pluginId: pluginId, allowances: record.allowances),
    );
  }

  /// The user signed out through the host: baseline and allowances are
  /// forgotten.
  Future<void> signedOut(String pluginId) async {
    await _put(CreditLedgerRecord(pluginId: pluginId));
  }

  /// Alerts, oldest first: of [pluginId] when given, open ones only unless
  /// [includeAcknowledged].
  Future<List<CreditAlert>> alerts({
    String? pluginId,
    bool includeAcknowledged = false,
  }) async => [
    for (final a in await _loadAlerts())
      if ((pluginId == null || a.pluginId == pluginId) &&
          (includeAcknowledged || !a.acknowledged))
        a,
  ];

  /// Marks alert [id] acknowledged (the user saw it). Returns false for an
  /// unknown or already acknowledged id. Acknowledging does not resume the
  /// plugin: that is the user's separate switch.
  Future<bool> acknowledge(int id) async {
    final all = await _loadAlerts();
    final i = all.indexWhere((a) => a.id == id);
    if (i < 0 || all[i].acknowledged) return false;
    final at = _now();
    await _store.acknowledge(id, at);
    final updated = all[i]._acknowledgedAt(at);
    all[i] = updated;
    if (!_disposed) _changes.add(updated);
    return true;
  }

  /// Forgets everything about [pluginId] (removal): state and alerts.
  Future<void> forget(String pluginId) async {
    _records.remove(pluginId)?.ignore();
    final all = await _loadAlerts();
    all.removeWhere((a) => a.pluginId == pluginId);
    await _store.deleteForPlugin(pluginId);
  }

  /// Closes [changes].
  Future<void> dispose() async {
    _disposed = true;
    await _changes.close();
  }

  // -------------------------------------------------------------------------

  Future<CreditLedgerRecord> _record(String pluginId) =>
      _records[pluginId] ??= () async {
        try {
          return await _store.load(pluginId) ??
              CreditLedgerRecord(pluginId: pluginId);
        } on Object {
          // An unreadable record is no baseline: the next read sets one.
          return CreditLedgerRecord(pluginId: pluginId);
        }
      }();

  Future<List<CreditAlert>> _loadAlerts() => _alerts ??= () async {
    try {
      return await _store.loadAlerts();
    } on Object {
      return <CreditAlert>[];
    }
  }();

  Future<void> _save(
    String pluginId,
    CreditLedgerRecord record,
    int balance,
    DateTime at,
    List<CreditAllowance> allowances,
  ) => _put(
    CreditLedgerRecord(
      pluginId: pluginId,
      balance: balance,
      observedAt: at,
      allowances: allowances,
    ),
  );

  /// Makes [record] current at once (so a following read sees it) and
  /// stores it.
  Future<void> _put(CreditLedgerRecord record) async {
    _records[record.pluginId] = Future.value(record);
    try {
      await _store.save(record);
    } on Object {
      // The memory copy holds; the store catches up at the next save.
    }
  }

  Future<CreditAlert> _raise(CreditAlert draft, String entryPoint) async {
    final pluginId = draft.pluginId;
    // Suspend first: nothing else matters as much as stopping further spends.
    await _suspend(pluginId, SuspensionReason.unexplainedCreditDrop);
    _log?.add(
      PluginLogEntry(
        pluginId: pluginId,
        time: draft.raisedAt,
        level: PluginLogLevel.error,
        message:
            'credit audit: ${draft.creditsLost} credit(s) used without '
            'confirmation (${draft.kind.wireName}); plugin suspended',
        fields: {
          'audit': 'credit-drop',
          'kind': draft.kind.wireName,
          'balanceBefore': draft.balanceBefore,
          'balanceAfter': draft.balanceAfter,
          'drop': draft.balanceBefore - draft.balanceAfter,
          'confirmed': draft.confirmedCredits,
          'unconfirmed': draft.creditsLost,
          'items': draft.itemIds,
          'method': AcquireMethod.credit.wireName,
          'previousReadAt': draft.previousReadAt?.toUtc().toIso8601String(),
          'seenAt': draft.raisedAt.toUtc().toIso8601String(),
          'suspension': SuspensionReason.unexplainedCreditDrop.wireName,
        },
        entryPoint: entryPoint,
        fromHost: true,
      ),
    );
    final all = await _loadAlerts();
    var alert = draft;
    try {
      alert = draft._withId(await _store.addAlert(draft));
    } on Object {
      // Not stored: shown for this run only, with a local id.
      final top = all.fold<int>(0, (n, a) => a.id > n ? a.id : n);
      alert = draft._withId(top + 1);
    }
    all.add(alert);
    final mine = all.where((a) => a.pluginId == pluginId).toList();
    final excess = mine.length - maxCreditAlertsPerPlugin;
    if (excess > 0) {
      final drop = mine.take(excess).map((a) => a.id).toSet();
      all.removeWhere((a) => drop.contains(a.id));
    }
    if (!_disposed) _changes.add(alert);
    return alert;
  }

  void _info(
    String pluginId,
    String entryPoint,
    String message,
    Map<String, Object?> fields,
  ) => _log?.add(
    PluginLogEntry(
      pluginId: pluginId,
      time: _now(),
      level: PluginLogLevel.info,
      message: 'credit ledger: $message',
      fields: fields,
      entryPoint: entryPoint,
      fromHost: true,
    ),
  );
}

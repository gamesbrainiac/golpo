/// Account orchestration over the gateway (task 4.7 of add-plugin-runtime;
/// plugin-host-api spec, "Account contract" and "Error taxonomy").
///
/// What it adds to [PluginGateway]'s `signIn`, `signOut` and `getAccount`:
/// a cached account summary with its last-updated time, the wipe of the
/// plugin's session data after sign-out (which happens whatever the plugin
/// does), the `auth-required` rule, and one queue per plugin so that a
/// sign-out racing a refresh cannot bring a signed-in summary back.
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import '../runtime/plugin_scheduler.dart';
import 'gateway_result.dart';
import 'plugin_gateway.dart';

/// What the app knows about a plugin's account.
enum PluginAccountState {
  /// Nothing has been read yet and nothing is cached.
  unknown,

  /// The account is signed out (the plugin said so, or the user signed out).
  signedOut,

  /// The plugin reported a signed-in account.
  signedIn,

  /// A call failed with `auth-required`: the session is gone and the UI
  /// offers "Sign in again". The last summary is kept, with its old time.
  authRequired,
}

/// The cached account of one plugin.
final class PluginAccountSnapshot {
  const PluginAccountSnapshot({
    required this.state,
    this.summary,
    this.updatedAt,
  });

  /// Nothing known.
  static const unknown = PluginAccountSnapshot(
    state: PluginAccountState.unknown,
  );

  final PluginAccountState state;

  /// The last summary the plugin reported (kept while [state] is
  /// [PluginAccountState.authRequired]; null when signed out by the user and
  /// when nothing was read).
  final PluginAccountSummary? summary;

  /// When the host last learned the account state from the plugin or from
  /// the user's sign-out; null when [state] is unknown.
  final DateTime? updatedAt;

  @override
  bool operator ==(Object other) =>
      other is PluginAccountSnapshot &&
      other.state == state &&
      other.summary == summary &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(state, summary, updatedAt);

  @override
  String toString() => 'PluginAccountSnapshot(${state.name}, $updatedAt)';
}

/// A change of one plugin's [PluginAccountSnapshot].
final class PluginAccountChange {
  const PluginAccountChange(this.pluginId, this.snapshot);

  final String pluginId;
  final PluginAccountSnapshot snapshot;
}

/// Where cached snapshots survive an app restart. The app wires a database
/// table behind it; [InMemoryPluginAccountCache] is the plain one. Failures
/// of a cache never fail an account operation.
abstract interface class PluginAccountCache {
  Future<PluginAccountSnapshot?> load(String pluginId);

  Future<void> save(String pluginId, PluginAccountSnapshot snapshot);

  Future<void> remove(String pluginId);
}

/// A [PluginAccountCache] that forgets everything when the process ends.
final class InMemoryPluginAccountCache implements PluginAccountCache {
  final _snapshots = <String, PluginAccountSnapshot>{};

  @override
  Future<PluginAccountSnapshot?> load(String pluginId) async =>
      _snapshots[pluginId];

  @override
  Future<void> save(String pluginId, PluginAccountSnapshot snapshot) async =>
      _snapshots[pluginId] = snapshot;

  @override
  Future<void> remove(String pluginId) async => _snapshots.remove(pluginId);
}

/// One thing sign-out wipes for a plugin: secure storage, the cookie jar.
/// [name] is host-made and shown in reports; [wipe] may throw.
final class PluginSessionWiper {
  const PluginSessionWiper(this.name, this.wipe);

  final String name;
  final Future<void> Function(String pluginId) wipe;
}

/// What [PluginAccountService.signOut] did.
final class PluginSignOutResult {
  const PluginSignOutResult({
    required this.snapshot,
    this.pluginError,
    this.failedWipes = const [],
  });

  /// The account after sign-out: always signed out.
  final PluginAccountSnapshot snapshot;

  /// Why the plugin's own `signOut` did not complete (it may not have
  /// revoked the tokens at its store); null when it did. The wipe ran anyway.
  final GatewayError? pluginError;

  /// Names of the [PluginSessionWiper]s that threw. Their data may still be
  /// on the device; signing out again retries them.
  final List<String> failedWipes;

  /// Whether every wipe ran.
  bool get wiped => failedWipes.isEmpty;

  /// Whether the plugin's `signOut` completed and everything was wiped.
  bool get complete => pluginError == null && wiped;
}

/// Account orchestration for every account plugin.
///
/// Rules (decisions on points the spec leaves open are marked "decided"):
/// - Sign-out wipes after the plugin's `signOut` however that call ended
///   (error, timeout, suspended, entry point missing, plugin gone); the
///   account becomes signed out and the cached summary is dropped. Wiped:
///   everything in [wipers] (secure storage, cookie jar). Plain plugin
///   storage and settings are kept (spec: wiped on removal only).
/// - `auth-required` marks the account [PluginAccountState.authRequired]
///   once per outage and wipes nothing: a plugin cannot cause a destructive
///   wipe by claiming it. The cached summary is kept (decided).
/// - Every operation of a plugin runs after the previous one; sign-out
///   cancels the running sign-in or refresh and discards its result.
final class PluginAccountService {
  PluginAccountService({
    required this.gateway,
    this.wipers = const [],
    PluginAccountCache? cache,
    DateTime Function()? now,
    this.minRefreshInterval = accountMinRefreshInterval,
  }) : _cache = cache ?? InMemoryPluginAccountCache(),
       _now = now ?? DateTime.now;

  final PluginGateway gateway;

  /// What sign-out wipes, in order. Each runs even if an earlier one threw.
  final List<PluginSessionWiper> wipers;

  /// A refresh within this long of the last known state answers from the
  /// cache without calling the plugin (unless forced).
  final Duration minRefreshInterval;

  final PluginAccountCache _cache;
  final DateTime Function() _now;
  final _entries = <String, _Entry>{};
  final _changes = StreamController<PluginAccountChange>.broadcast();
  bool _disposed = false;

  /// Every change of any plugin's account snapshot.
  Stream<PluginAccountChange> get changes => _changes.stream;

  /// The cached account of [pluginId] (loaded from the cache the first
  /// time); [PluginAccountSnapshot.unknown] when nothing is known.
  Future<PluginAccountSnapshot> account(String pluginId) async {
    final entry = await _entry(pluginId);
    return entry.snapshot;
  }

  /// Signs in through the plugin. On success the snapshot is the account the
  /// plugin reported, or (when `signIn` resolves to nothing) the result of a
  /// `getAccount` read right after; if that read fails the state is
  /// [PluginAccountState.unknown] (signed in, not confirmed). On failure,
  /// including the user cancelling, the previous snapshot stays.
  Future<GatewayResult<PluginAccountSnapshot>> signIn(String pluginId) {
    return _queued<GatewayResult<PluginAccountSnapshot>>(pluginId, (
      entry,
      epoch,
      cancellation,
    ) async {
      final result = await gateway.signIn(pluginId, cancellation: cancellation);
      switch (result) {
        case GatewayFailure(:final error):
          return GatewayFailure(error);
        case GatewaySuccess(:final value):
          if (value != null) {
            final snap = _fromSummary(value);
            await _apply(pluginId, entry, epoch, snap);
            return GatewaySuccess(snap);
          }
      }
      final read = await gateway.getAccount(
        pluginId,
        cancellation: cancellation,
      );
      final snap = switch (read) {
        GatewaySuccess(:final value) => _fromSummary(value),
        GatewayFailure(:final error)
            when error.code == GatewayErrorCode.authRequired =>
          _authRequired(entry.snapshot),
        GatewayFailure() => PluginAccountSnapshot(
          state: PluginAccountState.unknown,
          summary: entry.snapshot.summary,
          updatedAt: entry.snapshot.updatedAt,
        ),
      };
      await _apply(pluginId, entry, epoch, snap);
      return GatewaySuccess(snap);
    });
  }

  /// Signs out: calls the plugin's `signOut`, then runs every wiper, and
  /// leaves the account signed out. Never throws for a plugin or wipe
  /// failure; see [PluginSignOutResult].
  Future<PluginSignOutResult> signOut(String pluginId) {
    return _queued<PluginSignOutResult>(pluginId, supersede: true, (
      entry,
      epoch,
      cancellation,
    ) async {
      GatewayError? pluginError;
      try {
        final result = await gateway.signOut(pluginId);
        pluginError = result.errorOrNull;
      } on Object {
        pluginError = GatewayError(
          code: GatewayErrorCode.pluginFault,
          pluginId: pluginId,
          entryPoint: 'signOut',
        );
      }
      final failed = <String>[];
      for (final wiper in wipers) {
        try {
          await wiper.wipe(pluginId);
        } on Object {
          failed.add(wiper.name);
        }
      }
      // Also when the plugin's own signOut could not run.
      gateway.noteAccountChanged(pluginId);
      final snap = PluginAccountSnapshot(
        state: PluginAccountState.signedOut,
        updatedAt: _now(),
      );
      await _apply(pluginId, entry, epoch, snap);
      return PluginSignOutResult(
        snapshot: snap,
        pluginError: pluginError,
        failedWipes: failed,
      );
    });
  }

  /// Reads the account with `getAccount`. Within [minRefreshInterval] of the
  /// last known state (signed in or signed out) it answers from the cache
  /// unless [force]. A failure keeps the old snapshot and its old time
  /// (offline shows the last known values), except `auth-required`, which
  /// marks the account [PluginAccountState.authRequired].
  Future<GatewayResult<PluginAccountSnapshot>> refresh(
    String pluginId, {
    bool force = false,
  }) {
    return _queued<GatewayResult<PluginAccountSnapshot>>(pluginId, (
      entry,
      epoch,
      cancellation,
    ) async {
      final current = entry.snapshot;
      final at = current.updatedAt;
      final fresh =
          !force &&
          at != null &&
          (current.state == PluginAccountState.signedIn ||
              current.state == PluginAccountState.signedOut) &&
          _now().difference(at) < minRefreshInterval;
      if (fresh) return GatewaySuccess(current);
      final result = await gateway.getAccount(
        pluginId,
        cancellation: cancellation,
      );
      switch (result) {
        case GatewaySuccess(:final value):
          final snap = _fromSummary(value);
          await _apply(pluginId, entry, epoch, snap);
          return GatewaySuccess(entry.epoch == epoch ? snap : entry.snapshot);
        case GatewayFailure(:final error):
          if (error.code == GatewayErrorCode.authRequired) {
            await _markAuthRequired(pluginId, entry, epoch);
          }
          return GatewayFailure(error);
      }
    });
  }

  /// Tells the service a call of [pluginId] failed with `auth-required`
  /// (or, through [observe], any result). Marks the account
  /// [PluginAccountState.authRequired] once: further calls while it is
  /// marked change nothing and emit nothing. A signed-out account stays
  /// signed out. Nothing is wiped.
  Future<void> noteAuthRequired(String pluginId) {
    return _queued<void>(
      pluginId,
      (entry, epoch, _) => _markAuthRequired(pluginId, entry, epoch),
    );
  }

  /// Passes any gateway [result] of [pluginId] through: an `auth-required`
  /// failure is noted, everything else is ignored. Returns [result].
  Future<GatewayResult<T>> observe<T>(
    String pluginId,
    GatewayResult<T> result,
  ) async {
    if (result.errorOrNull?.code == GatewayErrorCode.authRequired) {
      await noteAuthRequired(pluginId);
    }
    return result;
  }

  /// Forgets everything about [pluginId] (the plugin was removed): the
  /// cached snapshot, queued results. Wiping its data is the removal's job.
  Future<void> forget(String pluginId) async {
    final entry = _entries.remove(pluginId);
    if (entry != null) {
      entry.epoch++;
      entry.removed = true;
      entry.running?.cancel();
    }
    try {
      await _cache.remove(pluginId);
    } on Object {
      // A cache that cannot forget must not block removal.
    }
  }

  /// Closes [changes].
  Future<void> dispose() async {
    _disposed = true;
    await _changes.close();
  }

  // -------------------------------------------------------------------------

  PluginAccountSnapshot _fromSummary(PluginAccountSummary summary) =>
      PluginAccountSnapshot(
        state: summary.signedIn
            ? PluginAccountState.signedIn
            : PluginAccountState.signedOut,
        summary: summary,
        updatedAt: _now(),
      );

  PluginAccountSnapshot _authRequired(PluginAccountSnapshot from) =>
      PluginAccountSnapshot(
        state: PluginAccountState.authRequired,
        summary: from.summary,
        updatedAt: from.updatedAt ?? _now(),
      );

  Future<void> _markAuthRequired(String pluginId, _Entry entry, int epoch) {
    final current = entry.snapshot.state;
    if (current == PluginAccountState.authRequired ||
        current == PluginAccountState.signedOut ||
        gateway.plugins.plugin(pluginId) == null) {
      return Future<void>.value();
    }
    return _apply(pluginId, entry, epoch, _authRequired(entry.snapshot));
  }

  Future<_Entry> _entry(String pluginId) async {
    final existing = _entries[pluginId];
    if (existing != null) {
      await existing.loaded;
      return existing;
    }
    final entry = _Entry();
    _entries[pluginId] = entry;
    entry.loaded = () async {
      try {
        final cached = await _cache.load(pluginId);
        if (cached != null && entry.snapshot == PluginAccountSnapshot.unknown) {
          entry.snapshot = cached;
        }
      } on Object {
        // An unreadable cache is an empty one.
      }
    }();
    await entry.loaded;
    return entry;
  }

  /// Runs [body] after the plugin's previous operation. [body] gets the
  /// entry, the epoch it starts in and a cancellation that sign-out and
  /// [forget] trigger.
  Future<T> _queued<T>(
    String pluginId,
    Future<T> Function(_Entry entry, int epoch, CallCancellation cancellation)
    body, {
    bool supersede = false,
  }) async {
    final entry = await _entry(pluginId);
    if (supersede) {
      // Whatever is running is moot; its result must not land.
      entry.epoch++;
      entry.running?.cancel();
    }
    final previous = entry.tail;
    final done = Completer<void>();
    entry.tail = done.future;
    await previous;
    final cancellation = CallCancellation();
    entry.running = cancellation;
    try {
      return await body(entry, entry.epoch, cancellation);
    } finally {
      if (identical(entry.running, cancellation)) entry.running = null;
      done.complete();
    }
  }

  /// Stores [snap] unless the entry was reset (sign-out, forget) since the
  /// operation began; emits only when it differs from the current one.
  Future<void> _apply(
    String pluginId,
    _Entry entry,
    int epoch,
    PluginAccountSnapshot snap,
  ) async {
    if (entry.epoch != epoch || entry.removed) return;
    if (entry.snapshot == snap) return;
    entry.snapshot = snap;
    if (!_disposed) _changes.add(PluginAccountChange(pluginId, snap));
    try {
      await _cache.save(pluginId, snap);
    } on Object {
      // The cache is best effort.
    }
  }
}

final class _Entry {
  PluginAccountSnapshot snapshot = PluginAccountSnapshot.unknown;
  Future<void> loaded = Future<void>.value();
  Future<void> tail = Future<void>.value();
  CallCancellation? running;
  int epoch = 0;
  bool removed = false;
}

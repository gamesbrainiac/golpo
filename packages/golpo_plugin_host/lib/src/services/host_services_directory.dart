/// The per-plugin host services directory (task 8.3 of add-plugin-runtime;
/// design "App wiring", W7): the one [HostDispatcher] the app gives the
/// `PluginScheduler`.
///
/// **Routing.** Every request is routed on [HostRequest.pluginId], the
/// verified manifest id the runtime was created with (design D6). Nothing a
/// plugin passes as an argument ever selects a plugin, a service, an
/// allowlist or a cookie jar.
///
/// **Per-plugin services.** `fetch` is served by a [PluginFetchService]
/// built for one plugin from its install record (the allowlist in force,
/// `InstalledPlugin.allowlist`, through the client factory) with that plugin's cookie jar as its per-hop hooks. It is built on the plugin's
/// first `fetch`; concurrent first uses share one build. Every other member
/// (storage, secure storage, settings, crypto, auth) is forwarded unchanged
/// to the shared dispatcher, whose services namespace by the same verified
/// id. `host.log.*` never reaches a dispatcher (the worker sends it to the
/// log sink).
///
/// **Who may call.** Before anything else, and again after a build, the
/// plugin must be known to the [GatewayPluginDirectory] (the app passes the
/// `PluginStateService`) and enabled there, and its install record must
/// exist, carry the same id and be switched on. Otherwise the request fails
/// as `plugin-fault` with reason [notInstalledReason] or [disabledReason].
/// These are host-internal reasons (host API section 5): a request of a
/// plugin that is not installed or not enabled can only come from a
/// runtime that is being torn down, whose results the runtime discards.
///
/// **Dropping.** On every change the state service publishes for a plugin
/// (an update, a disable, a removal, a lock, the user's choice of any
/// website), and on [forget] (the
/// remover's `unpublish`), the plugin's services are dropped and its fetch
/// requests in flight are aborted, so no request ever runs again on an old
/// allowlist; the next `fetch` builds anew from the current record. When
/// the plugin is no longer installed or no longer enabled, every request of
/// it in flight through this directory (shared members included) also
/// fails at once with the reason above. A build that was running when a
/// drop happened is discarded and done again, so a stale record is never
/// kept.
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';

import '../gateway/gateway_plugins.dart';
import '../install/installed_plugins.dart';
import '../install/plugin_state.dart';
import '../logging/request_log.dart';
import '../logging/secret_registry.dart';
import '../runtime/host_bridge.dart';
import 'plugin_cookie_jar.dart';
import 'plugin_fetch_service.dart';
import 'secure_http_client.dart';

/// The install record of [pluginId], or null when it is not installed (the
/// app passes `InstalledPluginStore.byId`).
typedef InstallRecordLookup = Future<InstalledPlugin?> Function(
  String pluginId,
);

/// Builds the HTTP client of one plugin, limited to [allowlist] (the app
/// keeps the default: system resolver and pinned connector).
typedef PluginHttpClientFactory = SecureHttpClient Function(
  DomainAllowlist allowlist,
);

/// The `reason` of a request from a plugin that is not installed.
const String notInstalledReason = 'not-installed';

/// The `reason` of a request from a plugin that is installed but may not
/// run (switched off, locked, damaged or needing an update).
const String disabledReason = 'disabled';

/// The `reason` of a request made after [HostServicesDirectory.dispose].
const String directoryClosedReason = 'unavailable';

/// The host members served per plugin; everything else is shared.
const Set<String> perPluginHostMembers = {'fetch'};

HostCallError _refusal(String reason) => HostCallError(
  'plugin-fault',
  'the plugin cannot use the host now',
  reason: reason,
);

// The client under `host.fetch` is the one that applies the development
// hosts of add-reference-plugins D9; that has no effect without the build
// define `GOLPO_DEV_HOSTS` (see `dev_hosts.dart`).
SecureHttpClient _systemClient(DomainAllowlist allowlist) =>
    SecureHttpClient(allowlist: allowlist, developmentHosts: true);

/// The per-plugin host services directory. See the library comment.
final class HostServicesDirectory implements HostDispatcher {
  HostServicesDirectory({
    required this._plugins,
    required this._records,
    required Stream<PluginStateChange> changes,
    required this._shared,
    required this._appVersion,
    this._cookies,
    this._clientFor = _systemClient,
    this._connectivity = const AlwaysOnline(),
    this._secrets,
    this._requests,
  }) {
    _subscription = changes.listen(_changed);
  }

  final GatewayPluginDirectory _plugins;
  final InstallRecordLookup _records;
  final HostDispatcher _shared;
  final String _appVersion;
  final PluginCookieStore? _cookies;
  final PluginHttpClientFactory _clientFor;
  final ConnectivityProbe _connectivity;
  final SecretRegistry? _secrets;
  final PluginRequestLog? _requests;
  late final StreamSubscription<PluginStateChange> _subscription;

  /// Built services by plugin id.
  final _ready = <String, _Services>{};

  /// Builds running, by plugin id (one per id at a time).
  final _pending = <String, Future<_Services?>>{};

  /// Bumped on every drop, so a build that straddles one is not kept.
  final _generation = <String, int>{};

  /// Requests in flight through this directory, by plugin id.
  final _flights = <String, Set<_Flight>>{};

  /// Plugins [forget] removed and no change has brought back.
  final _removed = <String>{};

  /// The service work behind each request, by plugin id, until it ends
  /// (it may outlive the request's own future, which a drop fails at once).
  final _work = <String, Set<Future<void>>>{};

  var _closed = false;

  /// Whether [pluginId]'s per-plugin services are built now.
  bool hasServices(String pluginId) => _ready.containsKey(pluginId);

  @override
  Future<Object?> dispatch(HostRequest request) {
    final id = request.pluginId;
    final refusal = _closed ? _refusal(directoryClosedReason) : _gate(id);
    if (refusal != null) return Future.error(refusal);
    final flight = _Flight();
    (_flights[id] ??= {}).add(flight);
    final work = perPluginHostMembers.contains(request.member)
        ? _perPlugin(request, flight)
        : Future.sync(() => _shared.dispatch(request));
    unawaited(work.then(flight.complete, onError: flight.fail));
    final settled = work.then<void>((_) {}, onError: (Object _) {});
    (_work[id] ??= {}).add(settled);
    unawaited(
      settled.whenComplete(() {
        final set = _work[id];
        set?.remove(settled);
        if (set != null && set.isEmpty) _work.remove(id);
      }),
    );
    return flight.done.future.whenComplete(() {
      final set = _flights[id];
      set?.remove(flight);
      if (set != null && set.isEmpty) _flights.remove(id);
    });
  }

  /// Drops [pluginId]'s services because it was removed (pass this as the
  /// remover's `unpublish`): its requests in flight fail with
  /// [notInstalledReason], and later ones fail while it has no record.
  /// It stays refused, whatever the plugin directory still says, until the
  /// state service publishes it again (a new install).
  void forget(String pluginId) {
    _removed.add(pluginId);
    _drop(pluginId, failWith: _refusal(notInstalledReason));
  }

  /// Completes when the service work of every request [pluginId] made
  /// through this directory so far has ended, whatever its outcome. A
  /// dropped request fails at once, but a shared service may still be
  /// writing for it: the host waits for this after [forget] and before the
  /// removal wipes, so no write of a removed plugin lands after its data
  /// was wiped. Requests made after [forget] are refused and never tracked.
  Future<void> settled(String pluginId) async {
    final work = _work[pluginId];
    if (work == null) return;
    await Future.wait(work.toList());
  }

  /// Stops listening for changes, drops every plugin's services and fails
  /// every request in flight; later requests fail with
  /// [directoryClosedReason]. The shared services are the caller's.
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    for (final id in {..._ready.keys, ..._pending.keys, ..._flights.keys}) {
      _drop(id, failWith: _refusal(directoryClosedReason));
    }
    await _subscription.cancel();
  }

  // -------------------------------------------------------------------------

  /// Why [pluginId] may not use the host now, or null when it may.
  HostCallError? _gate(String pluginId) {
    if (_removed.contains(pluginId)) return _refusal(notInstalledReason);
    final plugin = _plugins.plugin(pluginId);
    if (plugin == null || plugin.pluginId != pluginId) {
      return _refusal(notInstalledReason);
    }
    if (!plugin.enabled) return _refusal(disabledReason);
    return null;
  }

  Future<Object?> _perPlugin(HostRequest request, _Flight flight) async {
    final services = await _servicesFor(request.pluginId);
    final refusal = _closed
        ? _refusal(directoryClosedReason)
        : _gate(request.pluginId);
    if (refusal != null) throw refusal;
    // Failed while the services were built (dropped): nothing to start.
    if (flight.done.isCompleted) return null;
    // The fetch stops when the runtime no longer wants it or when these
    // services are dropped (an update must not finish on the old allowlist).
    final cancellation = HostCallCancellation();
    unawaited(
      request.cancellation.whenCancelled.then((_) {
        cancellation.cancel();
      }),
    );
    if (!services.attach(cancellation)) cancellation.cancel();
    flight.linked = cancellation;
    try {
      return await services.fetch.fetchForBridge(
        request.args,
        cancellation,
        origin: request,
      );
    } finally {
      services.detach(cancellation);
    }
  }

  Future<_Services> _servicesFor(String id) async {
    while (true) {
      final ready = _ready[id];
      if (ready != null) return ready;
      final generation = _generation[id] ?? 0;
      final pending = _pending[id] ??= _build(id, generation);
      try {
        final services = await pending;
        if (services != null) return services;
      } on HostCallError {
        if ((_generation[id] ?? 0) == generation) rethrow;
      } finally {
        if (identical(_pending[id], pending)) unawaited(_pending.remove(id));
      }
      if (_closed) throw _refusal(directoryClosedReason);
      // Dropped while building: build again from the current record.
    }
  }

  /// Builds [id]'s services from its record; null when a drop happened
  /// meanwhile (nothing is built from a record that may be stale).
  Future<_Services?> _build(String id, int generation) async {
    final record = await _records(id);
    if (_closed) throw _refusal(directoryClosedReason);
    if ((_generation[id] ?? 0) != generation) return null;
    if (record == null || record.pluginId != id || record.manifest.id != id) {
      throw _refusal(notInstalledReason);
    }
    if (!record.enabled) throw _refusal(disabledReason);
    return _ready[id] = _Services(
      PluginFetchService(
        pluginId: id,
        client: _clientFor(record.allowlist),
        appVersion: _appVersion,
        connectivity: _connectivity,
        secrets: _secrets,
        hooks: _cookies?.jarFor(id),
        requests: _requests,
      ),
    );
  }

  void _changed(PluginStateChange change) {
    final status = change.status;
    if (status != null) _removed.remove(change.pluginId);
    _drop(
      change.pluginId,
      failWith: status == null
          ? _refusal(notInstalledReason)
          : status.state is PluginEnabled
          ? null
          : _refusal(disabledReason),
    );
  }

  /// Drops [id]'s services and aborts their fetches; with [failWith], every
  /// request of [id] in flight fails with it.
  void _drop(String id, {HostCallError? failWith}) {
    _generation[id] = (_generation[id] ?? 0) + 1;
    _pending.remove(id);
    _ready.remove(id)?.close();
    if (failWith == null) return;
    final flights = _flights.remove(id);
    if (flights == null) return;
    for (final flight in flights) {
      flight.fail(failWith);
    }
  }

  @override
  String toString() => 'HostServicesDirectory(${_ready.length} built)';
}

/// The per-plugin services of one plugin, from one install record.
final class _Services {
  _Services(this.fetch);

  final PluginFetchService fetch;
  final _live = <HostCallCancellation>{};
  var _closed = false;

  /// Tracks [c]; false when these services were already dropped.
  bool attach(HostCallCancellation c) {
    if (_closed) return false;
    _live.add(c);
    return true;
  }

  void detach(HostCallCancellation c) => _live.remove(c);

  /// Aborts every fetch running on these services.
  void close() {
    _closed = true;
    for (final c in [..._live]) {
      c.cancel();
    }
    _live.clear();
  }
}

/// One request in flight through the directory.
final class _Flight {
  final done = Completer<Object?>();

  /// The cancellation the per-plugin service runs under, once it runs.
  HostCallCancellation? linked;

  void complete(Object? value) {
    if (!done.isCompleted) done.complete(value);
  }

  void fail(Object error, [StackTrace? stack]) {
    if (done.isCompleted) return;
    done.completeError(error, stack);
    linked?.cancel();
  }
}

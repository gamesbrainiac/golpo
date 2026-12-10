/// The per-plugin persistent cookie jar behind `host.fetch` (task 3.5 of
/// add-plugin-runtime; plugin-host-api spec, "Fetch limits and isolation":
/// "Cookies SHALL be kept in a jar private to the plugin and wiped with
/// it"). Cookies are users' store sessions: they are stored in the
/// `plugin_cookies` table of the library database (design D6; there is no
/// backup section, so the library backup never contains them), never shown
/// to plugin code, never logged.
///
/// **Isolation.** A [PluginCookieJar] belongs to one plugin id, fixed when
/// it is made; its every query and write is keyed by that id, and nothing
/// takes a plugin id as a call argument. [PluginCookieStore] hands out one
/// jar per plugin id (two jars on one id would not see each other's
/// cookies until reloaded, so make jars only through the store).
///
/// **Use by fetch.** The jar is a [HopHooks]: pass it as
/// `PluginFetchService(hooks: jar)`. `headersFor` adds one `Cookie` header
/// for every hop (redirects included) with the cookies matching that hop's
/// host and path; the client joins it after a plugin-set `Cookie` header
/// and drops from the jar's part any name the plugin set itself (the plugin
/// wins; see `joinCookieHeaders`). On a cross-host redirect the client
/// drops the plugin's own header and the jar supplies what matches the new
/// host. `onResponse` stores the `Set-Cookie` headers of every hop before
/// the next hop starts, so a redirect after login carries the new cookie.
/// The fetch service never shows `Set-Cookie` to plugin code.
///
/// **State.** Each jar keeps its plugin's cookies in memory (bounded by
/// the limits below) and that copy is the truth: a mutation is applied
/// synchronously, so two concurrent responses setting the same cookie leave
/// one consistent winner (the later `onResponse`), and the next request sees
/// it at once. Writes to the database are queued behind each other in
/// order, so the database ends up equal to the memory; a failed write does
/// not fail the request (the cookie is then lost at the next restart).
///
/// **Lifetime.** Cookies with `Expires` or `Max-Age` live until then, at
/// most [cookieMaxLifetime]. Session cookies persist across restarts for
/// [cookieSessionLifetime]. Expired cookies are dropped when seen.
///
/// **Limits** ([CookieLimits], defaults in the policy file): per host (or
/// `Domain`), per plugin and total bytes. A new cookie that goes over a
/// limit evicts first expired cookies, then the least recently used ones
/// (never the cookie just stored), so a hostile server cannot grow the table
/// without bound.
///
/// **Sign-in and sign-out.** [setFromSignIn] is the seam of the sign-in
/// sheet (task 4.8): it stores captured cookies through the same
/// validation as `Set-Cookie`. [clear] with a host removes the cookies of
/// that site (sign-out); without one, all of them. [PluginCookieStore.
/// deleteForPlugin] wipes a plugin's cookies (uninstall).
///
/// **Secrets.** Every cookie value stored or attached is registered with
/// the [SecretRegistry] (the value, and the whole `Cookie` header value
/// sent), so logs hide it. `toString` of jar types never shows values.
library;

import 'dart:async';

import 'package:drift/drift.dart';
import 'package:golpo_core/golpo_core.dart';

import '../logging/secret_registry.dart';
import '../policy.dart';
import 'cookie_rules.dart';
import 'secure_http_client.dart';

/// The limits of one plugin's jar.
final class CookieLimits {
  const CookieLimits({
    this.perHost = cookieMaxPerHost,
    this.perPlugin = cookieMaxPerPlugin,
    this.maxBytes = cookieMaxBytesPerPlugin,
  });

  final int perHost;
  final int perPlugin;
  final int maxBytes;
}

/// A cookie as the host may read it (sign-in capture, diagnostics). Plugins
/// never get one.
final class JarCookie {
  const JarCookie({
    required this.name,
    required this.value,
    required this.domain,
    required this.hostOnly,
    required this.path,
    required this.expires,
    required this.session,
    required this.secure,
    required this.httpOnly,
    required this.sameSite,
  });

  final String name;
  final String value;
  final String domain;
  final bool hostOnly;
  final String path;
  final DateTime expires;
  final bool session;
  final bool secure;
  final bool httpOnly;
  final String? sameSite;

  /// Names and hosts only, never the value.
  @override
  String toString() => 'JarCookie($name; $domain$path)';
}

/// A cookie captured by the sign-in sheet (task 4.8), which sees cookies as
/// fields and not as `Set-Cookie` text. Validated like a `Set-Cookie`.
final class CapturedCookie {
  const CapturedCookie({
    required this.name,
    required this.value,
    this.domain,
    this.path,
    this.expires,
    this.secure = false,
    this.httpOnly = false,
    this.sameSite,
  });

  final String name;
  final String value;

  /// The `Domain` attribute; null for a host-only cookie.
  final String? domain;

  /// The `Path` attribute; null for the default path.
  final String? path;

  /// When it expires; null for a session cookie.
  final DateTime? expires;
  final bool secure;
  final bool httpOnly;
  final String? sameSite;

  /// Names only, never the value.
  @override
  String toString() => 'CapturedCookie($name)';
}

/// The jars of every plugin over one library database.
final class PluginCookieStore {
  PluginCookieStore(
    this._db, {
    DateTime Function()? clock,
    this.secrets,
    this.limits = const CookieLimits(),
  }) : _clock = clock ?? DateTime.now;

  final LibraryDatabase _db;
  final DateTime Function() _clock;

  /// Where cookie values are registered for log redaction.
  final SecretRegistry? secrets;
  final CookieLimits limits;
  final Map<String, PluginCookieJar> _jars = {};

  /// The jar of [pluginId] (the verified manifest id), made on first use.
  PluginCookieJar jarFor(String pluginId) => _jars.putIfAbsent(
    pluginId,
    () => PluginCookieJar(
      pluginId: pluginId,
      database: _db,
      clock: _clock,
      secrets: secrets,
      limits: limits,
    ),
  );

  /// Wipes every cookie of [pluginId] (plugin removal); returns how many
  /// went. Updates and restarts never call this.
  Future<int> deleteForPlugin(String pluginId) =>
      jarFor(pluginId).clearForPlugin();

  /// Never shows a cookie.
  @override
  String toString() => 'PluginCookieStore(${_jars.length} jars)';
}

/// The cookie jar of one plugin. See the library comment.
final class PluginCookieJar implements HopHooks {
  PluginCookieJar({
    required this.pluginId,
    required LibraryDatabase database,
    DateTime Function()? clock,
    this.secrets,
    this.limits = const CookieLimits(),
  }) : _db = database,
       _clock = clock ?? DateTime.now;

  /// The verified manifest id this jar belongs to.
  final String pluginId;
  final LibraryDatabase _db;
  final DateTime Function() _clock;
  final SecretRegistry? secrets;
  final CookieLimits limits;

  final Map<String, StoredCookie> _jar = {};
  Future<void>? _loading;
  var _loaded = false;

  /// Responses received before the jar was loaded, applied in order.
  Future<void> _applyTail = Future.value();
  var _pendingApplies = 0;

  /// Bumped when the jar is wiped, so a load that was already running does
  /// not bring the wiped cookies back.
  var _generation = 0;
  Future<void> _tail = Future.value();

  /// Database writes that failed since this jar was made.
  int writeFailures = 0;

  /// How many cookies the jar holds (expired ones not yet seen included).
  /// Loads the jar first.
  Future<int> count() async {
    await _ensureLoaded();
    return _jar.length;
  }

  // ---- HopHooks -------------------------------------------------------

  @override
  FutureOr<Map<String, String>> headersFor(Uri url) {
    if (!_loaded || _pendingApplies > 0) {
      return _applyTail
          .then((_) => _ensureLoaded())
          .then((_) => _headersFor(url));
    }
    return _headersFor(url);
  }

  @override
  void onResponse(Uri url, int statusCode, Map<String, List<String>> headers) {
    final lines = headers['set-cookie'];
    if (lines == null || lines.isEmpty) return;
    final copy = List<String>.of(lines);
    if (_loaded && _pendingApplies == 0) {
      _applyHeaders(url, copy);
      return;
    }
    // The jar is still loading (or earlier responses wait for it): apply in
    // arrival order once it is.
    _pendingApplies++;
    _applyTail = _applyTail
        .then((_) => _ensureLoaded())
        .then((_) => _applyHeaders(url, copy))
        .whenComplete(() => _pendingApplies--);
  }

  // ---- host API ---------------------------------------------------------

  /// The cookies that would be sent to [url] now, in sending order. For the
  /// host only (sign-in capture, diagnostics); never exposed to plugins.
  Future<List<JarCookie>> readForHost(Uri url) async {
    await _ensureLoaded();
    final host = normalizeHostName(url.host);
    if (host == null) return const [];
    final now = _clock();
    return [
      for (final c in _matching(host, url.path, now))
        JarCookie(
          name: c.name,
          value: c.value,
          domain: c.domain,
          hostOnly: c.hostOnly,
          path: c.path,
          expires: c.expires,
          session: c.session,
          secure: c.secure,
          httpOnly: c.httpOnly,
          sameSite: c.sameSite,
        ),
    ];
  }

  /// Stores [cookies] captured on [url] (the sign-in page; `https` only)
  /// with the validation of `Set-Cookie`; returns how many were kept.
  Future<int> setFromSignIn(Uri url, Iterable<CapturedCookie> cookies) async {
    await _ensureLoaded();
    final now = _clock();
    final ops = _Ops();
    var kept = 0;
    for (final c in cookies.take(cookieMaxPerResponse)) {
      final raw = RawCookie(
        name: c.name,
        value: c.value,
        domainAttribute: c.domain,
        pathAttribute: c.path != null && c.path!.startsWith('/')
            ? c.path
            : null,
        expires: c.expires?.toUtc(),
        secure: c.secure,
        httpOnly: c.httpOnly,
        sameSite: c.sameSite?.toLowerCase(),
      );
      if (_store(raw, url, now, ops)) kept++;
    }
    _finish(ops, now);
    await flush();
    return kept;
  }

  /// Removes the cookies of [host] (sign-out of a store): those that would
  /// be sent to it and those it set for a subdomain; every cookie when
  /// [host] is null. Returns how many went.
  Future<int> clear({String? host}) async {
    await _ensureLoaded();
    final h = host == null ? null : normalizeHostName(host);
    if (host != null && h == null) return 0;
    final ops = _Ops();
    for (final c in List.of(_jar.values)) {
      final related =
          h == null ||
          c.domain == h ||
          c.domain.endsWith('.$h') ||
          (!c.hostOnly && h.endsWith('.${c.domain}'));
      if (related) _remove(c.key, ops);
    }
    _finish(ops, _clock());
    await flush();
    return ops.removed.length;
  }

  /// Wipes every cookie of this plugin from memory and the database
  /// (plugin removal), including rows no load has seen. Returns how many
  /// cookies were in the database or memory.
  Future<int> clearForPlugin() async {
    _generation++;
    _loaded = true;
    _loading = Future.value();
    final inMemory = _jar.length;
    _jar.clear();
    var rows = 0;
    await _enqueue(() async {
      rows = await _db.customUpdate(
        'DELETE FROM plugin_cookies WHERE plugin_id = ?',
        variables: [Variable<String>(pluginId)],
        updates: const {},
      );
    });
    return rows > inMemory ? rows : inMemory;
  }

  /// Completes when every queued database write is done.
  Future<void> flush() async {
    await _applyTail;
    await _enqueue(() async {});
  }

  // ---- internals --------------------------------------------------------

  Map<String, String> _headersFor(Uri url) {
    if (url.scheme != 'https') return const {};
    final host = normalizeHostName(url.host);
    if (host == null) return const {};
    final now = _clock();
    final matched = _matching(host, url.path, now);
    if (matched.isEmpty) return const {};
    final pairs = <String>[];
    final used = <StoredCookie>[];
    var size = 0;
    for (final c in matched) {
      final pair = '${c.name}=${c.value}';
      if (size + pair.length + 2 > cookieMaxHeaderBytes) break;
      size += pair.length + 2;
      pairs.add(pair);
      used.add(c);
    }
    final header = pairs.join('; ');
    final registry = secrets;
    if (registry != null) {
      registry.add(pluginId, header);
      for (final c in used) {
        registry.add(pluginId, c.value);
      }
    }
    final ops = _Ops();
    for (final c in used) {
      if (now.difference(c.lastAccess) >= cookieLastAccessGranularity) {
        c.lastAccess = now;
        ops.dirty.add(c.key);
      }
    }
    _finish(ops, now);
    return {'cookie': header};
  }

  /// The unexpired cookies sent to [host] at [path], in sending order.
  /// Expired cookies met on the way are dropped.
  List<StoredCookie> _matching(String host, String path, DateTime now) {
    final matched = <StoredCookie>[];
    final expired = _Ops();
    for (final c in _jar.values) {
      if (!cookieMatches(c, host, path)) continue;
      if (c.isExpired(now)) {
        expired.removed.add(c.key);
      } else {
        matched.add(c);
      }
    }
    if (expired.removed.isNotEmpty) {
      for (final k in expired.removed) {
        _jar.remove(k);
      }
      _finish(expired, now);
    }
    matched.sort(compareForSending);
    return matched;
  }

  void _applyHeaders(Uri url, List<String> lines) {
    final now = _clock();
    final ops = _Ops();
    for (final line in lines.take(cookieMaxPerResponse)) {
      final raw = parseSetCookie(line);
      if (raw != null) _store(raw, url, now, ops);
    }
    _finish(ops, now);
  }

  /// Validates and applies [raw]; whether it was stored (not deleted or
  /// refused).
  bool _store(RawCookie raw, Uri url, DateTime now, _Ops ops) {
    final cookie = acceptCookie(raw, url, now);
    if (cookie == null) return false;
    if (cookie.isExpired(now)) {
      // A past expiry deletes the cookie of the same key.
      _remove(cookie.key, ops);
      return false;
    }
    final existing = _jar[cookie.key];
    if (existing != null) cookie.created = existing.created;
    _jar[cookie.key] = cookie;
    ops.removed.remove(cookie.key);
    ops.dirty.add(cookie.key);
    ops.protect = cookie.key;
    secrets?.add(pluginId, cookie.value);
    return true;
  }

  void _remove(String key, _Ops ops) {
    if (_jar.remove(key) == null) return;
    ops.dirty.remove(key);
    ops.removed.add(key);
  }

  /// Enforces the limits, then queues the database writes of [ops].
  void _finish(_Ops ops, DateTime now) {
    _enforceLimits(ops, now);
    if (ops.dirty.isEmpty && ops.removed.isEmpty) return;
    final upserts = [
      for (final k in ops.dirty)
        if (_jar[k] != null) _jar[k]!.copy(),
    ];
    final deletes = ops.removed.toList();
    unawaited(_enqueue(() => _write(upserts, deletes)));
  }

  void _enforceLimits(_Ops ops, DateTime now) {
    for (final c in List.of(_jar.values)) {
      if (c.isExpired(now)) _remove(c.key, ops);
    }
    final byHost = <String, List<StoredCookie>>{};
    for (final c in _jar.values) {
      (byHost[c.domain] ??= []).add(c);
    }
    for (final group in byHost.values) {
      if (group.length <= limits.perHost) continue;
      final victims = group.where((c) => c.key != ops.protect).toList()
        ..sort(_lruFirst);
      for (var i = 0; i < group.length - limits.perHost; i++) {
        _remove(victims[i].key, ops);
      }
    }
    if (_jar.length > limits.perPlugin || _overBudget()) {
      final victims = _jar.values.where((c) => c.key != ops.protect).toList()
        ..sort(_lruFirst);
      for (final v in victims) {
        if (_jar.length <= limits.perPlugin && !_overBudget()) break;
        _remove(v.key, ops);
      }
    }
  }

  bool _overBudget() {
    var bytes = 0;
    for (final c in _jar.values) {
      bytes += c.sizeBytes;
    }
    return bytes > limits.maxBytes;
  }

  static int _lruFirst(StoredCookie a, StoredCookie b) {
    final byAccess = a.lastAccess.compareTo(b.lastAccess);
    if (byAccess != 0) return byAccess;
    final byCreation = a.created.compareTo(b.created);
    return byCreation != 0 ? byCreation : a.key.compareTo(b.key);
  }

  Future<void> _ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    final generation = _generation;
    try {
      final rows = await _db
          .customSelect(
            'SELECT * FROM plugin_cookies WHERE plugin_id = ? '
            'ORDER BY created_us, domain, path, name',
            variables: [Variable<String>(pluginId)],
          )
          .get();
      final now = _clock();
      final stale = <String>[];
      for (final r in rows) {
        final c = StoredCookie(
          name: r.read<String>('name'),
          value: r.read<String>('value'),
          domain: r.read<String>('domain'),
          hostOnly: r.read<int>('host_only') != 0,
          path: r.read<String>('path'),
          expires: _time(r.read<int>('expires_us')),
          session: r.read<int>('session') != 0,
          secure: r.read<int>('secure') != 0,
          httpOnly: r.read<int>('http_only') != 0,
          sameSite: r.readNullable<String>('same_site'),
          created: _time(r.read<int>('created_us')),
          lastAccess: _time(r.read<int>('last_access_us')),
        );
        if (generation != _generation) return;
        if (c.isExpired(now)) {
          stale.add(c.key);
        } else {
          _jar[c.key] = c;
        }
      }
      if (stale.isNotEmpty) {
        unawaited(_enqueue(() => _write(const [], stale)));
      }
    } on Object {
      // Unreadable table: work with an empty jar rather than fail fetches.
      writeFailures++;
    }
    _loaded = true;
  }

  Future<void> _enqueue(Future<void> Function() job) {
    final next = _tail.then((_) async {
      try {
        await job();
      } on Object {
        writeFailures++;
      }
    });
    _tail = next;
    return next;
  }

  Future<void> _write(List<StoredCookie> upserts, List<String> deletes) =>
      _db.transaction(() async {
        for (final key in deletes) {
          final parts = key.split('\u0000');
          await _db.customUpdate(
            'DELETE FROM plugin_cookies '
            'WHERE plugin_id = ? AND domain = ? AND path = ? AND name = ?',
            variables: [
              Variable<String>(pluginId),
              Variable<String>(parts[0]),
              Variable<String>(parts[1]),
              Variable<String>(parts[2]),
            ],
            updates: const {},
          );
        }
        for (final c in upserts) {
          await _db.customInsert(
            'INSERT OR REPLACE INTO plugin_cookies '
            '(plugin_id, domain, path, name, value, host_only, secure, '
            'http_only, same_site, session, expires_us, created_us, '
            'last_access_us, size_bytes) '
            'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            variables: [
              Variable<String>(pluginId),
              Variable<String>(c.domain),
              Variable<String>(c.path),
              Variable<String>(c.name),
              Variable<String>(c.value),
              Variable<int>(c.hostOnly ? 1 : 0),
              Variable<int>(c.secure ? 1 : 0),
              Variable<int>(c.httpOnly ? 1 : 0),
              Variable<String>(c.sameSite),
              Variable<int>(c.session ? 1 : 0),
              Variable<int>(c.expires.microsecondsSinceEpoch),
              Variable<int>(c.created.microsecondsSinceEpoch),
              Variable<int>(c.lastAccess.microsecondsSinceEpoch),
              Variable<int>(c.sizeBytes),
            ],
          );
        }
      });

  static DateTime _time(int us) =>
      DateTime.fromMicrosecondsSinceEpoch(us, isUtc: true);

  /// Names and counts only, never a value.
  @override
  String toString() => 'PluginCookieJar($pluginId, ${_jar.length} cookies)';
}

/// The changes of one mutation, to be written together.
final class _Ops {
  final Set<String> dirty = {};
  final Set<String> removed = {};

  /// The key just stored: eviction never picks it.
  String? protect;
}

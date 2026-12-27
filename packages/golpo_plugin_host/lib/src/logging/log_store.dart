/// The bounded per-plugin log store (plugin-sandbox spec, "Per-plugin
/// structured logs"): buffered, redacted, size-bounded, kept in the library
/// database's `plugin_logs` table (see `pluginLibraryFeature`).
library;

import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import '../runtime/host_bridge.dart';
import '../runtime/host_work.dart';
import 'redaction.dart';
import 'request_log.dart';
import 'request_log_detail.dart';
import 'secret_registry.dart';

/// Rewrites an entry. The store applies its built-in [SecretRedactor] to
/// every entry before the entry is buffered (so nothing unredacted is ever
/// held for storage), again when the buffer is written (so a secret
/// registered meanwhile, such as a header value of the descriptor the same
/// call returned after logging it, is hidden in the stored row too), and to
/// every entry read back ([PluginLogStore.query], [PluginLogStore.watch],
/// [PluginLogStore.export]) with the registry as it is then; an extra
/// [LogRedactor] given to the store runs before it and cannot replace it.
///
/// Must be pure and fast. When it throws, the store replaces the entry with a
/// host notice instead of storing the original.
typedef LogRedactor = PluginLogEntry Function(PluginLogEntry entry);

/// A stored log entry as read back.
final class StoredPluginLog {
  const StoredPluginLog({
    required this.id,
    required this.pluginId,
    required this.time,
    required this.level,
    required this.message,
    required this.sizeBytes,
    this.fieldsJson,
    this.callId,
    this.entryPoint,
    this.fromHost = false,
    this.isRequest = false,
  });

  /// Monotonic row id; larger is newer.
  final int id;
  final String pluginId;

  /// UTC, from the store's clock when the entry was added.
  final DateTime time;
  final PluginLogLevel level;
  final String message;

  /// The entry's `fields` as JSON text, or null.
  final String? fieldsJson;

  /// The call, or null for an entry written while the bundle loaded.
  final int? callId;
  final String? entryPoint;
  final bool fromHost;

  /// Whether the host wrote it for a network request of the plugin; read it
  /// with [PluginRequestInfo.of]. Never true for an entry of plugin code,
  /// whatever fields it has.
  final bool isRequest;

  /// The bytes this entry counts toward `maxLogBytesPerPlugin`, or
  /// `maxRequestLogBytesPerPlugin` when [isRequest].
  final int sizeBytes;

  /// The decoded [fieldsJson] (null when absent or unreadable).
  Map<String, Object?>? get fields {
    final text = fieldsJson;
    if (text == null) return null;
    try {
      final value = jsonDecode(text);
      return value is Map<String, Object?> ? value : null;
    } on FormatException {
      return null;
    }
  }
}

/// Entries and bytes a plugin currently has stored.
final class PluginLogStats {
  const PluginLogStats({required this.entries, required this.bytes});
  final int entries;
  final int bytes;
}

/// Stores plugin log entries.
///
/// * [add] is synchronous, never throws and never waits for the database:
///   the entry is redacted, made safe and bounded, and put in a memory
///   buffer holding at most `maxBufferedLogEntries`; beyond that the oldest
///   buffered entries are dropped and the next flush records one host notice
///   per plugin with the count.
/// * The buffer is written in one transaction after `logFlushDelay`, as soon
///   as it holds `logFlushBatchEntries`, on [flush] and on [dispose].
///   Each plugin is trimmed to `maxLogEntriesPerPlugin` entries and
///   `maxLogBytesPerPlugin` bytes (oldest first) in that same transaction,
///   so the bounds hold after every flush. Plugins never evict each other.
/// * Request entries ([addRequest]) have a buffer and bounds of their own
///   (`maxRequestLogEntriesPerPlugin`, `maxRequestLogBytesPerPlugin`), so
///   they and the plugin's messages never push each other out. Equal ones
///   with nothing between them become one row with a count.
/// * A failing database never reaches the caller: the batch is lost and
///   counted in [failedWrites] and [lostEntries].
/// * Redaction runs on [add], again on the buffered rows when they are
///   written, and on every read ([query], [watch], [export]). A row written
///   before a secret was registered keeps it in the database (rows are not
///   rewritten) but never shows it when read. A request is redacted for the
///   first time at the flush, whole and before it is cut: until then it is
///   only in memory, for at most `logFlushDelay` and the flush before it.
final class PluginLogStore implements PluginLogSink {
  /// A store on [db], which must have `pluginLibraryFeature` registered.
  /// [clock] stamps entries and schedules the delayed flush. Every entry is
  /// redacted against [secrets] and the pattern rules of [SecretRedactor]
  /// before it is buffered and again on export; there is no way to turn
  /// that off. [extraRedactor], when given, runs before the built-in one.
  PluginLogStore(
    this.db, {
    required SecretRegistry secrets,
    this._clock = const SystemClock(),
    this._extraRedactor,
    this.flushDelay = logFlushDelay,
    this.flushBatchEntries = logFlushBatchEntries,
    this.maxBufferedEntries = maxBufferedLogEntries,
  }) : _secrets = SecretRedactor(secrets),
       detail = RequestLogDetail(DriftSettingsStore(db), clock: _clock);

  /// The library database.
  final LibraryDatabase db;

  /// Delay between the first buffered entry and its flush.
  final Duration flushDelay;

  /// Buffered entries that trigger an immediate flush.
  final int flushBatchEntries;

  /// Most entries held in memory.
  final int maxBufferedEntries;

  /// The switch of the detailed request log. Wiped with a plugin's log.
  final RequestLogDetail detail;

  final Clock _clock;
  final SecretRedactor _secrets;
  final LogRedactor? _extraRedactor;

  final List<_Row> _buffer = [];
  final Map<String, int> _bufferDropped = {};
  final List<_Pending> _requests = [];
  final Map<String, int> _requestsDropped = {};
  final Map<String, int> _generations = {};

  /// The newest row of each plugin when it is a request, to fold equal ones.
  final Map<String, _Folded> _newest = {};

  /// Numbers the entries of both buffers in the order they came.
  int _order = 0;
  Timer? _timer;
  Future<void> _tail = Future<void>.value();
  bool _disposed = false;
  final StreamController<String> _changes = StreamController<String>.broadcast(
    sync: true,
  );

  int _failedWrites = 0;
  int _lostEntries = 0;
  int _droppedByOverflow = 0;

  /// Flushes that failed with a database error.
  int get failedWrites => _failedWrites;

  /// Entries lost to failed flushes.
  int get lostEntries => _lostEntries;

  /// Entries dropped because the buffer overflowed.
  int get droppedByOverflow => _droppedByOverflow;

  /// Entries waiting for the next flush.
  int get bufferedEntries => _buffer.length + _requests.length;

  /// Changes when [pluginId]'s log is wiped with the plugin. A request notes
  /// it when it starts; see [addRequest].
  int generationOf(String pluginId) => _generations[pluginId] ?? 0;

  /// Adds the entry of a request that ended. Only notes [record]: no
  /// redaction, no encoding and no database work happens here, so the
  /// request it is about is not delayed. Never throws. Dropped when the
  /// plugin was removed since the request started.
  void addRequest(PluginRequestRecord record) {
    if (_disposed) return;
    if (record.generation != generationOf(record.pluginId)) return;
    try {
      _requests.add(_Pending(_order++, _clock.now(), record));
      while (_requests.length > maxBufferedEntries) {
        _countDrop(_requestsDropped, _requests.removeAt(0).record.pluginId);
      }
      _schedule(_requests.length);
    } on Object {
      _lostEntries++;
    }
  }

  void _countDrop(Map<String, int> counts, String pluginId) {
    counts.update(pluginId, (n) => n + 1, ifAbsent: () => 1);
    _droppedByOverflow++;
  }

  void _schedule(int buffered) {
    if (buffered >= flushBatchEntries) {
      // One flush takes the whole buffer; more would only queue up.
      if (_flushAsked) return;
      _flushAsked = true;
      unawaited(flush());
    } else {
      _timer ??= _clock.schedule(flushDelay, () {
        _timer = null;
        unawaited(flush());
      });
    }
  }

  /// Whether a full buffer has asked for a flush that has not begun.
  bool _flushAsked = false;

  @override
  void add(PluginLogEntry entry) {
    if (_disposed) return;
    try {
      _buffer.add(_prepare(entry, _clock.now())..order = _order++);
      while (_buffer.length > maxBufferedEntries) {
        _countDrop(_bufferDropped, _buffer.removeAt(0).pluginId);
      }
      _schedule(_buffer.length);
    } on Object {
      // Logging must never fail a plugin call.
      _lostEntries++;
    }
  }

  /// Writes everything buffered so far. Never throws.
  Future<void> flush() => _tail = _tail.then((_) => _flushOnce());

  /// Flushes what is buffered and stops accepting entries. The database
  /// stays open (the caller owns it).
  Future<void> dispose() async {
    if (_disposed) return;
    _timer?.cancel();
    _timer = null;
    await flush();
    _disposed = true;
    await detail.dispose();
    await _changes.close();
  }

  Future<void> _flushOnce() async {
    _timer?.cancel();
    _timer = null;
    _flushAsked = false;
    final rows = List<_Row>.of(_buffer);
    final requests = List<_Pending>.of(_requests);
    final dropped = Map<String, int>.of(_bufferDropped);
    final requestsDropped = Map<String, int>.of(_requestsDropped);
    _buffer.clear();
    _requests.clear();
    _bufferDropped.clear();
    _requestsDropped.clear();
    if (rows.isEmpty &&
        requests.isEmpty &&
        dropped.isEmpty &&
        requestsDropped.isEmpty) {
      return;
    }
    // Secrets registered after an entry was added (the same call may log a
    // value before returning it in a descriptor) are hidden before storage.
    // A full batch takes a while, so the picture gets its turns in between.
    final share = UiShare();
    for (var i = 0; i < rows.length; i++) {
      share.run(() {
        try {
          rows[i] = _prepare(rows[i].entry, rows[i].time)
            ..order = rows[i].order;
        } on Object {
          // Keep the row as it was redacted when it was added.
        }
      });
    }
    final prepared = <_Row>[];
    for (final pending in requests) {
      share.run(() {
        // The plugin may have been removed since.
        if (pending.record.generation !=
            generationOf(pending.record.pluginId)) {
          return;
        }
        try {
          prepared.add(
            _bounded(
              requestEntryOf(
                pending.record,
                pending.time,
                _secrets,
                detailed: detail.isOn(pending.record.pluginId),
              ),
              pending.record.pluginId,
              pending.time,
              request: true,
            )..order = pending.order,
          );
        } on Object {
          // Nothing of it can be shown safely.
          _lostEntries++;
        }
      });
    }
    if (!share.isIdle) await share.idle;
    final now = _clock.now();
    _Row notice(String pluginId, String message, {required bool request}) =>
        _bounded(
          PluginLogEntry(
            pluginId: pluginId,
            time: now,
            level: PluginLogLevel.warn,
            message: message,
            fromHost: true,
          ),
          pluginId,
          now,
          request: request,
        )..order = _order++;
    final all = [
      ..._folded([...rows, ...prepared]),
      for (final MapEntry(:key, :value) in dropped.entries)
        notice(
          key,
          '$value log entries were dropped before storage '
          '(log buffer full)',
          request: false,
        ),
      // Among the requests, so that a flood of them cannot push out messages.
      for (final MapEntry(:key, :value) in requestsDropped.entries)
        notice(
          key,
          '$value request entries were dropped before storage '
          '(log buffer full)',
          request: true,
        ),
    ];
    try {
      final touched = <String>{};
      await db.transaction(() async {
        for (final row in all) {
          if (!await _foldIntoNewest(row)) await _insert(row);
          touched.add(row.pluginId);
        }
        for (final plugin in touched) {
          await _trim(plugin, requests: false);
          await _trim(plugin, requests: true);
        }
      });
      for (final plugin in touched) {
        if (!_changes.isClosed) _changes.add(plugin);
      }
    } on Object {
      _newest.clear();
      _failedWrites++;
      _lostEntries += all.length;
    }
  }

  /// [rows] in the order they came, with equal requests in a row of one
  /// plugin made into one.
  static List<_Row> _folded(List<_Row> rows) {
    rows.sort((a, b) => a.order.compareTo(b.order));
    final out = <_Row>[];
    final newest = <String, int>{};
    for (final row in rows) {
      final at = newest[row.pluginId];
      final before = at == null ? null : out[at];
      if (before != null &&
          row.foldKey != null &&
          before.foldKey == row.foldKey) {
        out[at!] = before.foldedWith(row);
        continue;
      }
      newest[row.pluginId] = out.length;
      out.add(row);
    }
    return out;
  }

  /// Folds [row] into its plugin's newest stored row when they are equal
  /// requests; whether it did.
  Future<bool> _foldIntoNewest(_Row row) async {
    final newest = _newest[row.pluginId];
    if (newest == null ||
        row.foldKey == null ||
        newest.row.foldKey != row.foldKey) {
      return false;
    }
    final folded = newest.row.foldedWith(row);
    final changed = await db.customUpdate(
      'UPDATE plugin_logs SET message = ?, fields = ?, size_bytes = ? '
      'WHERE id = ?',
      variables: [
        Variable<String>(folded.message),
        Variable<String>(folded.fieldsJson),
        Variable<int>(folded.sizeBytes),
        Variable<int>(newest.id),
      ],
      updates: const {},
    );
    if (changed == 0) return false;
    _newest[row.pluginId] = _Folded(newest.id, folded);
    return true;
  }

  Future<void> _insert(_Row row) async {
    final id = await db.customInsert(
      'INSERT INTO plugin_logs (plugin_id, time_us, level, message, fields, '
      'call_id, entry_point, from_host, size_bytes) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      variables: [
        Variable<String>(row.pluginId),
        Variable<int>(row.time.microsecondsSinceEpoch),
        Variable<String>(row.level.name),
        Variable<String>(row.message),
        Variable<String>(row.fieldsJson),
        Variable<int>(row.callId),
        Variable<String>(row.entryPoint),
        Variable<int>(
          row.isRequest
              ? _fromHostRequest
              : row.fromHost
              ? 1
              : 0,
        ),
        Variable<int>(row.sizeBytes),
      ],
    );
    if (row.foldKey == null) {
      _newest.remove(row.pluginId);
    } else {
      _newest[row.pluginId] = _Folded(id, row);
    }
  }

  /// `from_host` of a request entry. Any value but 0 means "from the host",
  /// also to an older version of the app, so no column was added.
  static const _fromHostRequest = 2;

  static String _kindSql(bool requests) =>
      'from_host ${requests ? '=' : '<>'} $_fromHostRequest';

  /// Evicts [pluginId]'s oldest rows until both bounds hold.
  Future<void> _trim(String pluginId, {required bool requests}) async {
    final maxEntries = requests
        ? maxRequestLogEntriesPerPlugin
        : maxLogEntriesPerPlugin;
    final maxBytes = requests
        ? maxRequestLogBytesPerPlugin
        : maxLogBytesPerPlugin;
    final stats = await _stats(pluginId, requests: requests);
    if (stats.entries <= maxEntries && stats.bytes <= maxBytes) return;
    final rows = await db
        .customSelect(
          'SELECT id, size_bytes FROM plugin_logs WHERE plugin_id = ? '
          'AND ${_kindSql(requests)} ORDER BY id DESC',
          variables: [Variable<String>(pluginId)],
        )
        .get();
    var kept = 0;
    var bytes = 0;
    int? cutoff;
    for (final r in rows) {
      final size = r.read<int>('size_bytes');
      if (kept + 1 > maxEntries || bytes + size > maxBytes) {
        cutoff = r.read<int>('id');
        break;
      }
      kept++;
      bytes += size;
    }
    if (cutoff == null) return;
    await db.customUpdate(
      'DELETE FROM plugin_logs WHERE plugin_id = ? AND id <= ? '
      'AND ${_kindSql(requests)}',
      variables: [Variable<String>(pluginId), Variable<int>(cutoff)],
      updates: const {},
    );
  }

  Future<PluginLogStats> _stats(String pluginId, {bool? requests}) async {
    final row = await db
        .customSelect(
          'SELECT COUNT(*) AS n, COALESCE(SUM(size_bytes), 0) AS b '
          'FROM plugin_logs WHERE plugin_id = ?'
          '${requests == null ? '' : ' AND ${_kindSql(requests)}'}',
          variables: [Variable<String>(pluginId)],
        )
        .getSingle();
    return PluginLogStats(
      entries: row.read<int>('n'),
      bytes: row.read<int>('b'),
    );
  }

  /// What [pluginId] currently has stored (after flushing): everything, or
  /// only its request entries ([requests] true) or everything else (false).
  Future<PluginLogStats> stats(String pluginId, {bool? requests}) async {
    await flush();
    return _stats(pluginId, requests: requests);
  }

  /// The stored entries of [pluginId], newest first, after flushing.
  ///
  /// [levels] keeps only those levels, [callId] only that call, [requests]
  /// only request entries (true) or everything else (false), [beforeId]
  /// only entries older than that id (the paging cursor: pass the last id of
  /// the previous page), and at most [limit] entries are returned.
  Future<List<StoredPluginLog>> query(
    String pluginId, {
    Set<PluginLogLevel>? levels,
    int? callId,
    bool? requests,
    int? beforeId,
    int limit = logQueryDefaultLimit,
  }) async {
    await flush();
    final rows = await _select(
      pluginId,
      levels: levels,
      callId: callId,
      requests: requests,
      beforeId: beforeId,
      limit: limit,
      newestFirst: true,
    );
    return _redactAll(rows);
  }

  Future<List<StoredPluginLog>> _select(
    String pluginId, {
    required bool newestFirst,
    Set<PluginLogLevel>? levels,
    int? callId,
    bool? requests,
    int? beforeId,
    int? limit,
  }) async {
    final where = <String>['plugin_id = ?'];
    final vars = <Variable<Object>>[Variable<String>(pluginId)];
    if (levels != null) {
      if (levels.isEmpty) return const [];
      where.add('level IN (${List.filled(levels.length, '?').join(', ')})');
      vars.addAll(levels.map((l) => Variable<String>(l.name)));
    }
    if (callId != null) {
      where.add('call_id = ?');
      vars.add(Variable<int>(callId));
    }
    if (requests != null) where.add(_kindSql(requests));
    if (beforeId != null) {
      where.add('id < ?');
      vars.add(Variable<int>(beforeId));
    }
    final order = newestFirst ? 'DESC' : 'ASC';
    final rows = await db
        .customSelect(
          'SELECT * FROM plugin_logs WHERE ${where.join(' AND ')} '
          'ORDER BY id $order${limit == null ? '' : ' LIMIT $limit'}',
          variables: vars,
        )
        .get();
    return [for (final r in rows) _read(r)];
  }

  StoredPluginLog _read(QueryRow r) => StoredPluginLog(
    id: r.read<int>('id'),
    pluginId: r.read<String>('plugin_id'),
    time: DateTime.fromMicrosecondsSinceEpoch(
      r.read<int>('time_us'),
      isUtc: true,
    ),
    level: PluginLogLevel.values.byName(r.read<String>('level')),
    message: r.read<String>('message'),
    fieldsJson: r.readNullable<String>('fields'),
    callId: r.readNullable<int>('call_id'),
    entryPoint: r.readNullable<String>('entry_point'),
    fromHost: r.read<int>('from_host') != 0,
    isRequest: r.read<int>('from_host') == _fromHostRequest,
    sizeBytes: r.read<int>('size_bytes'),
  );

  /// Emits [query]'s result now and again after every change to
  /// [pluginId]'s log (a flush that wrote it, [clear], [deleteForPlugin]).
  Stream<List<StoredPluginLog>> watch(
    String pluginId, {
    Set<PluginLogLevel>? levels,
    int? callId,
    bool? requests,
    int limit = logQueryDefaultLimit,
  }) {
    late final StreamController<List<StoredPluginLog>> controller;
    StreamSubscription<String>? sub;
    var pending = Future<void>.value();
    void emit() {
      pending = pending.then((_) async {
        if (controller.isClosed) return;
        try {
          final rows = await query(
            pluginId,
            levels: levels,
            callId: callId,
            requests: requests,
            limit: limit,
          );
          if (!controller.isClosed) controller.add(rows);
        } on Object {
          // A failing read leaves the previous emission in place.
        }
      });
    }

    controller = StreamController<List<StoredPluginLog>>(
      onListen: () {
        if (_changes.isClosed) {
          unawaited(controller.close());
          return;
        }
        sub = _changes.stream.listen((id) {
          if (id == pluginId) emit();
        });
        emit();
      },
      onCancel: () async {
        await sub?.cancel();
      },
    );
    return controller.stream;
  }

  /// Every stored entry of [pluginId], oldest first, each passed through the
  /// redactor again, for the user's log export.
  Future<List<StoredPluginLog>> export(String pluginId) async {
    await flush();
    return _redactAll(await _select(pluginId, newestFirst: false));
  }

  /// [rows] passed through the redactor again, with the registry as it is
  /// now. Two full logs are up to a megabyte of text, so the picture gets
  /// its turns in between.
  Future<List<StoredPluginLog>> _redactAll(List<StoredPluginLog> rows) async {
    final out = <StoredPluginLog>[];
    final share = UiShare();
    for (final r in rows) {
      share.run(() => out.add(_redactStored(r)));
    }
    if (!share.isIdle) await share.idle;
    return out;
  }

  StoredPluginLog _redactStored(StoredPluginLog r) {
    final entry = PluginLogEntry(
      pluginId: r.pluginId,
      time: r.time,
      level: r.level,
      message: r.message,
      fields: r.fields,
      callId: r.callId,
      entryPoint: r.entryPoint,
      fromHost: r.fromHost,
    );
    return _toStored(
      r.id,
      r.isRequest ? _prepareRequest(entry, r.time) : _prepare(entry, r.time),
    );
  }

  /// A stored request entry redacted again. Its message is made anew from the
  /// fields: a secret cut in the middle of the message would not be found.
  _Row _prepareRequest(PluginLogEntry entry, DateTime time) {
    final redacted = _secrets.redact(entry);
    return _bounded(
      PluginLogEntry(
        pluginId: redacted.pluginId,
        time: redacted.time,
        level: redacted.level,
        message: requestMessageOf(redacted.fields) ?? redacted.message,
        fields: boundRequestFields(redacted.fields),
        callId: redacted.callId,
        entryPoint: redacted.entryPoint,
        fromHost: true,
      ),
      entry.pluginId,
      time,
      request: true,
    );
  }

  /// Deletes every entry of [pluginId] (the viewer's clear action).
  Future<void> clear(String pluginId) async {
    await flush();
    _newest.remove(pluginId);
    await db.customUpdate(
      'DELETE FROM plugin_logs WHERE plugin_id = ?',
      variables: [Variable<String>(pluginId)],
      updates: const {},
    );
    if (!_changes.isClosed) _changes.add(pluginId);
  }

  /// Deletes every entry of [pluginId] because the plugin is removed.
  Future<void> deleteForPlugin(String pluginId) async {
    // Entries still buffered would otherwise be written after the delete.
    _buffer.removeWhere((r) => r.pluginId == pluginId);
    _bufferDropped.remove(pluginId);
    _requests.removeWhere((r) => r.record.pluginId == pluginId);
    _requestsDropped.remove(pluginId);
    // A request still running (a cover, a sample) must not leave a row for a
    // plugin that is gone.
    _generations[pluginId] = generationOf(pluginId) + 1;
    await clear(pluginId);
    await detail.turnOff(pluginId);
  }

  /// Redacts, makes safe and bounds [entry]. Always applies the built-in
  /// redactor, last.
  _Row _prepare(PluginLogEntry entry, DateTime time) {
    PluginLogEntry redacted;
    try {
      final extra = _extraRedactor;
      redacted = _secrets.redact(extra == null ? entry : extra(entry));
    } on Object {
      redacted = PluginLogEntry(
        pluginId: entry.pluginId,
        time: entry.time,
        level: entry.level,
        message: '[log entry withheld: redaction failed]',
        callId: entry.callId,
        entryPoint: entry.entryPoint,
        fromHost: true,
      );
    }
    return _bounded(redacted, entry.pluginId, time);
  }

  /// [redacted] made safe and cut to the limits.
  _Row _bounded(
    PluginLogEntry redacted,
    String pluginId,
    DateTime time, {
    bool request = false,
  }) {
    var message = redacted.message;
    String? fieldsJson;
    final fields = redacted.fields;
    if (fields != null) {
      try {
        final text = _safeText(jsonEncode(fields));
        final most = request ? maxRequestLogFieldsChars : maxLogFieldsChars;
        if (text.length <= most) {
          fieldsJson = text;
        } else {
          message = '$message [fields omitted]';
        }
      } on Object {
        message = '$message [fields omitted]';
      }
    }
    message = cutLogText(_safeText(message), maxLogMessageChars);
    final entryPoint = redacted.entryPoint;
    return _Row(
      // The id of the plugin comes from the verified manifest; it is kept as
      // given (made UTF-16 safe only).
      pluginId: _safeText(pluginId),
      time: time.toUtc(),
      level: redacted.level,
      message: message,
      fieldsJson: fieldsJson,
      callId: redacted.callId,
      entryPoint: entryPoint == null
          ? null
          : cutLogText(_safeText(entryPoint), maxHostMemberChars),
      fromHost: redacted.fromHost,
      isRequest: request,
    );
  }

  StoredPluginLog _toStored(int id, _Row row) => StoredPluginLog(
    id: id,
    pluginId: row.pluginId,
    time: row.time,
    level: row.level,
    message: row.message,
    fieldsJson: row.fieldsJson,
    callId: row.callId,
    entryPoint: row.entryPoint,
    fromHost: row.fromHost,
    isRequest: row.isRequest,
    sizeBytes: row.sizeBytes,
  );
}

/// Replaces unpaired surrogates (invalid UTF-16) with U+FFFD.
String _safeText(String text) {
  StringBuffer? out;
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    var bad = false;
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      if (i + 1 < text.length) {
        final next = text.codeUnitAt(i + 1);
        if (next >= 0xDC00 && next <= 0xDFFF) {
          out?.writeCharCode(unit);
          out?.writeCharCode(next);
          i++;
          continue;
        }
      }
      bad = true;
    } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
      bad = true;
    }
    if (bad && out == null) {
      out = StringBuffer(text.substring(0, i));
    }
    if (bad) {
      out!.writeCharCode(0xFFFD);
    } else {
      out?.writeCharCode(unit);
    }
  }
  return out?.toString() ?? text;
}

/// Cuts [text] (already safe) to at most [max] UTF-16 units, ending in an
/// ellipsis and never splitting a surrogate pair.
String cutLogText(String text, int max) {
  if (text.length <= max) return text;
  var end = max - 1;
  final unit = text.codeUnitAt(end - 1);
  if (unit >= 0xD800 && unit <= 0xDBFF) end--;
  return '${text.substring(0, end)}…';
}

/// A request waiting for the next flush.
final class _Pending {
  _Pending(this.order, this.time, this.record);

  final int order;
  final DateTime time;
  final PluginRequestRecord record;
}

/// The stored row [id], as it was written.
final class _Folded {
  _Folded(this.id, this.row);

  final int id;
  final _Row row;
}

final class _Row {
  _Row({
    required this.pluginId,
    required this.time,
    required this.level,
    required this.message,
    required this.fieldsJson,
    required this.callId,
    required this.entryPoint,
    required this.fromHost,
    this.isRequest = false,
  }) : sizeBytes =
           utf8.encode(message).length +
           (fieldsJson == null ? 0 : utf8.encode(fieldsJson).length) +
           logRowOverheadBytes;

  final String pluginId;
  final DateTime time;
  final PluginLogLevel level;
  final String message;
  final String? fieldsJson;
  final int? callId;
  final String? entryPoint;
  final bool fromHost;
  final bool isRequest;

  /// What an equal request has too ([requestFoldKey]); null for anything
  /// that is never folded.
  late final String? foldKey = isRequest && fieldsJson != null
      ? requestFoldKey(entry)
      : null;
  final int sizeBytes;

  /// Its place among the entries of one flush.
  int order = 0;

  /// This request and the equal [later] one as one row: how many, when the
  /// last ended and how long that one took.
  _Row foldedWith(_Row later) {
    final a = entry;
    final b = later.entry;
    int countOf(PluginLogEntry e) => switch (e.fields?['count']) {
      final int n => n,
      _ => 1,
    };
    final fields = {
      ...?b.fields,
      'count': countOf(a) + countOf(b),
      'until': b.fields?['until'] ?? later.time.toUtc().toIso8601String(),
    };
    return _Row(
      pluginId: pluginId,
      time: time,
      level: level,
      message: requestMessageOf(fields) ?? message,
      fieldsJson: jsonEncode(fields),
      callId: callId,
      entryPoint: entryPoint,
      fromHost: fromHost,
      isRequest: true,
    )..order = order;
  }

  /// This (already redacted) row as an entry, to redact again.
  PluginLogEntry get entry {
    Map<String, Object?>? fields;
    final text = fieldsJson;
    if (text != null) {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, Object?>) fields = decoded;
    }
    return PluginLogEntry(
      pluginId: pluginId,
      time: time,
      level: level,
      message: message,
      fields: fields,
      callId: callId,
      entryPoint: entryPoint,
      fromHost: fromHost,
    );
  }
}

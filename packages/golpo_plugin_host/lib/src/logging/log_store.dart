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

  /// The bytes this entry counts toward `maxLogBytesPerPlugin`.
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
/// * A failing database never reaches the caller: the batch is lost and
///   counted in [failedWrites] and [lostEntries].
/// * Redaction runs on [add], again on the buffered rows when they are
///   written, and on every read ([query], [watch], [export]). A row written
///   before a secret was registered keeps it in the database (rows are not
///   rewritten) but never shows it when read.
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
  }) : _redactor = SecretRedactor(secrets).redact;

  /// The library database.
  final LibraryDatabase db;

  /// Delay between the first buffered entry and its flush.
  final Duration flushDelay;

  /// Buffered entries that trigger an immediate flush.
  final int flushBatchEntries;

  /// Most entries held in memory.
  final int maxBufferedEntries;

  final Clock _clock;
  final LogRedactor _redactor;
  final LogRedactor? _extraRedactor;

  final List<_Row> _buffer = [];
  final Map<String, int> _bufferDropped = {};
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
  int get bufferedEntries => _buffer.length;

  @override
  void add(PluginLogEntry entry) {
    if (_disposed) return;
    try {
      _buffer.add(_prepare(entry, _clock.now()));
      while (_buffer.length > maxBufferedEntries) {
        final dropped = _buffer.removeAt(0);
        _bufferDropped.update(
          dropped.pluginId,
          (n) => n + 1,
          ifAbsent: () => 1,
        );
        _droppedByOverflow++;
      }
      if (_buffer.length >= flushBatchEntries) {
        unawaited(flush());
      } else {
        _timer ??= _clock.schedule(flushDelay, () {
          _timer = null;
          unawaited(flush());
        });
      }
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
    await _changes.close();
  }

  Future<void> _flushOnce() async {
    _timer?.cancel();
    _timer = null;
    final rows = List<_Row>.of(_buffer);
    final dropped = Map<String, int>.of(_bufferDropped);
    _buffer.clear();
    _bufferDropped.clear();
    if (rows.isEmpty && dropped.isEmpty) return;
    // Secrets registered after an entry was added (the same call may log a
    // value before returning it in a descriptor) are hidden before storage.
    // A full batch takes a while, so the picture gets its turns in between.
    final share = UiShare();
    for (var i = 0; i < rows.length; i++) {
      share.run(() {
        try {
          rows[i] = _prepare(rows[i].entry, rows[i].time);
        } on Object {
          // Keep the row as it was redacted when it was added.
        }
      });
    }
    if (!share.isIdle) await share.idle;
    final now = _clock.now();
    final notices = [
      for (final MapEntry(:key, :value) in dropped.entries)
        _prepare(
          PluginLogEntry(
            pluginId: key,
            time: now,
            level: PluginLogLevel.warn,
            message:
                '$value log entries were dropped before storage '
                '(log buffer full)',
            fromHost: true,
          ),
          now,
        ),
    ];
    final all = [...rows, ...notices];
    try {
      final touched = <String>{};
      await db.transaction(() async {
        for (final row in all) {
          await _insert(row);
          touched.add(row.pluginId);
        }
        for (final plugin in touched) {
          await _trim(plugin);
        }
      });
      for (final plugin in touched) {
        if (!_changes.isClosed) _changes.add(plugin);
      }
    } on Object {
      _failedWrites++;
      _lostEntries += all.length;
    }
  }

  Future<void> _insert(_Row row) => db.customInsert(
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
      Variable<int>(row.fromHost ? 1 : 0),
      Variable<int>(row.sizeBytes),
    ],
  );

  /// Evicts [pluginId]'s oldest rows until both bounds hold.
  Future<void> _trim(String pluginId) async {
    final stats = await _stats(pluginId);
    if (stats.entries <= maxLogEntriesPerPlugin &&
        stats.bytes <= maxLogBytesPerPlugin) {
      return;
    }
    final rows = await db
        .customSelect(
          'SELECT id, size_bytes FROM plugin_logs WHERE plugin_id = ? '
          'ORDER BY id DESC',
          variables: [Variable<String>(pluginId)],
        )
        .get();
    var kept = 0;
    var bytes = 0;
    int? cutoff;
    for (final r in rows) {
      final size = r.read<int>('size_bytes');
      if (kept + 1 > maxLogEntriesPerPlugin ||
          bytes + size > maxLogBytesPerPlugin) {
        cutoff = r.read<int>('id');
        break;
      }
      kept++;
      bytes += size;
    }
    if (cutoff == null) return;
    await db.customUpdate(
      'DELETE FROM plugin_logs WHERE plugin_id = ? AND id <= ?',
      variables: [Variable<String>(pluginId), Variable<int>(cutoff)],
      updates: const {},
    );
  }

  Future<PluginLogStats> _stats(String pluginId) async {
    final row = await db
        .customSelect(
          'SELECT COUNT(*) AS n, COALESCE(SUM(size_bytes), 0) AS b '
          'FROM plugin_logs WHERE plugin_id = ?',
          variables: [Variable<String>(pluginId)],
        )
        .getSingle();
    return PluginLogStats(
      entries: row.read<int>('n'),
      bytes: row.read<int>('b'),
    );
  }

  /// What [pluginId] currently has stored (after flushing).
  Future<PluginLogStats> stats(String pluginId) async {
    await flush();
    return _stats(pluginId);
  }

  /// The stored entries of [pluginId], newest first, after flushing.
  ///
  /// [levels] keeps only those levels, [callId] only that call, [beforeId]
  /// only entries older than that id (the paging cursor: pass the last id of
  /// the previous page), and at most [limit] entries are returned.
  Future<List<StoredPluginLog>> query(
    String pluginId, {
    Set<PluginLogLevel>? levels,
    int? callId,
    int? beforeId,
    int limit = logQueryDefaultLimit,
  }) async {
    await flush();
    final rows = await _select(
      pluginId,
      levels: levels,
      callId: callId,
      beforeId: beforeId,
      limit: limit,
      newestFirst: true,
    );
    return [for (final r in rows) _redactStored(r)];
  }

  Future<List<StoredPluginLog>> _select(
    String pluginId, {
    required bool newestFirst,
    Set<PluginLogLevel>? levels,
    int? callId,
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
    sizeBytes: r.read<int>('size_bytes'),
  );

  /// Emits [query]'s result now and again after every change to
  /// [pluginId]'s log (a flush that wrote it, [clear], [deleteForPlugin]).
  Stream<List<StoredPluginLog>> watch(
    String pluginId, {
    Set<PluginLogLevel>? levels,
    int? callId,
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
    final rows = await _select(pluginId, newestFirst: false);
    return [for (final r in rows) _redactStored(r)];
  }

  /// [r] passed through the redactor again, with the registry as it is now.
  StoredPluginLog _redactStored(StoredPluginLog r) => _toStored(
    r.id,
    _prepare(
      PluginLogEntry(
        pluginId: r.pluginId,
        time: r.time,
        level: r.level,
        message: r.message,
        fields: r.fields,
        callId: r.callId,
        entryPoint: r.entryPoint,
        fromHost: r.fromHost,
      ),
      r.time,
    ),
  );

  /// Deletes every entry of [pluginId] (the viewer's clear action).
  Future<void> clear(String pluginId) async {
    await flush();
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
    await clear(pluginId);
  }

  /// Redacts, makes safe and bounds [entry]. Always applies the built-in
  /// redactor, last.
  _Row _prepare(PluginLogEntry entry, DateTime time) {
    PluginLogEntry redacted;
    try {
      final extra = _extraRedactor;
      redacted = _redactor(extra == null ? entry : extra(entry));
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
    var message = redacted.message;
    String? fieldsJson;
    final fields = redacted.fields;
    if (fields != null) {
      try {
        final text = _safeText(jsonEncode(fields));
        if (text.length <= maxLogFieldsChars) {
          fieldsJson = text;
        } else {
          message = '$message [fields omitted]';
        }
      } on Object {
        message = '$message [fields omitted]';
      }
    }
    message = _cut(_safeText(message), maxLogMessageChars);
    final entryPoint = redacted.entryPoint;
    return _Row(
      // The id of the plugin comes from the verified manifest; it is kept as
      // given (made UTF-16 safe only).
      pluginId: _safeText(entry.pluginId),
      time: time.toUtc(),
      level: redacted.level,
      message: message,
      fieldsJson: fieldsJson,
      callId: redacted.callId,
      entryPoint: entryPoint == null
          ? null
          : _cut(_safeText(entryPoint), maxHostMemberChars),
      fromHost: redacted.fromHost,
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
String _cut(String text, int max) {
  if (text.length <= max) return text;
  var end = max - 1;
  final unit = text.codeUnitAt(end - 1);
  if (unit >= 0xD800 && unit <= 0xDBFF) end--;
  return '${text.substring(0, end)}…';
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
  final int sizeBytes;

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

/// What the Android and iOS background transfer engines share on the Dart
/// side (tasks 3.16 and 3.17 of add-search-and-downloads; design D8, D12,
/// D13): the [NativeTransferEngine] interface the composition builds, and
/// [ChannelTransferEngine], the one implementation of the channel contract
/// both platforms answer (`DownloadsChannel.kt` on Android,
/// `DownloadsChannel.swift` on iOS), so the mapping of states, failures and
/// recovery reports is written once.
///
/// ## Channel contract
///
/// `start` takes `{id, entryId, ordinal, url, partFile, expectedBytes,
/// maxBytesWhenUnknown?, offset, headers, etag?, lastModified?, allowlist,
/// title, unmeteredOnly}` and answers null, or the error `invalid` when the
/// platform refuses the input. `pause({id})`, `cancel({id})` and
/// `acknowledge({id})` answer null; `recovered()` answers
/// `[{id, state: running|finished|failed, bytes?, kind?, detail?}]`
/// (`failed` is sent by iOS only: see [ChannelTransferEngine]). Events are
/// maps `{id, type: progress|restarted|completed|failed}` with `bytesDone`,
/// `etag`, `lastModified` (progress), `bytes` (completed) or `kind` (a
/// [TransferFailureKind] name) and `detail` (failed). The platform sends at
/// most one progress event per [DownloadLimits.transferProgressInterval] or
/// [DownloadLimits.transferProgressBytes] per transfer.
///
/// Android only (task 3.46, [QueueAheadChannelEngine]): `handOver({entryId,
/// requests})` takes the maps of the files behind the started one and
/// answers whether it did; `networkRule({entryId, unmeteredOnly})` changes
/// the network constraint of an entry's files. Every `start` map may carry
/// `entryBytes` and `bytesBefore` ([TransferRequest.entryBytes]).
///
/// Before the platform is asked, this side checks what it can, so a request
/// the policy refuses never reaches it:
/// * the URL with [SecureTransferPolicy.urlRefusal] (HTTPS, no userinfo,
///   default port, no IP literal, on the allowlist), and it sends the URL
///   with the host normalised as checked ([DomainAllowlist.checkedUri]);
/// * the part file must be exactly [DownloadPaths.partFile] of the request;
/// * whatever else an engine refuses up front ([preflightRefusal]).
///
/// Events of ids this engine does not run (paused, cancelled, finished,
/// or of an earlier process) are dropped, so "no event follows" a pause or
/// cancel; anything malformed is dropped too.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';

/// The method channel both platforms answer.
const nativeDownloadsChannelName = 'me.nafiulis.golpo/downloads';

/// The event channel of transfer events.
const nativeDownloadsEventsName = 'me.nafiulis.golpo/downloads/events';

/// A platform transfer engine: also reports, after a relaunch, what it did
/// while the app was not running. [close] stops listening; transfers the
/// platform runs go on and are reconciled at the next launch.
abstract interface class NativeTransferEngine
    implements TransferEngine, TransferRecoverySource {
  Future<void> close();
}

/// What a native engine is built from (the composition supplies it).
final class NativeEngineInputs {
  const NativeEngineInputs({
    required this.paths,
    required this.store,
    required this.networkSettings,
  });

  /// Where part files must be.
  final DownloadPaths paths;

  /// The entries (title, plugin, one-off cellular override).
  final DownloadStore store;

  /// The Wi-Fi only settings.
  final DownloadNetworkSettings networkSettings;
}

/// Builds the platform's engine for a composition.
typedef NativeTransferEngineBuilder = NativeTransferEngine Function(
  NativeEngineInputs inputs,
);

/// Whether [entryId]'s transfer may only use an unmetered network: the
/// plugin's effective "Wi-Fi only" unless the entry has the one-off
/// "Download now on cellular" override. An unknown entry is unmetered only.
Future<bool> unmeteredOnlyFor(NativeEngineInputs inputs, String entryId) async {
  final entry = (await inputs.store.find(entryId))?.entry;
  if (entry == null) return true;
  return inputs.networkSettings.wifiOnlyFor(entry.pluginId) &&
      !entry.cellularOnce;
}

/// The channel engine. See the library comment. A platform engine extends
/// it with its label (for logs), its channels and its extras.
abstract base class ChannelTransferEngine implements NativeTransferEngine {
  /// `paths` is where part files must be. `unmeteredOnly` answers the
  /// network constraint per entry, `titleOf` the title sent along.
  /// `askOnFirstStart` runs once, at the first start, and is never awaited
  /// (a refused or pending prompt never holds a download). With
  /// `reportsFailuresWhileAway` a recovery report of state `failed` (a
  /// transfer that failed while nobody listened) is logged with its kind
  /// and detail and acknowledged; without it such a report is dropped, as
  /// any unknown state is.
  ChannelTransferEngine({
    required this._label,
    required this._paths,
    required this._unmeteredOnly,
    required this._channel,
    required Stream<Object?> platformEvents,
    this._titleOf,
    this._askOnFirstStart,
    this._reportsFailuresWhileAway = false,
  }) {
    _subscription = platformEvents.listen(
      _onPlatformEvent,
      onError: _onPlatformError,
    );
  }

  final String _label;
  final DownloadPaths _paths;
  final Future<bool> Function(String entryId) _unmeteredOnly;
  final Future<String?> Function(String entryId)? _titleOf;
  final Future<void> Function()? _askOnFirstStart;
  final MethodChannel _channel;
  final bool _reportsFailuresWhileAway;
  late final StreamSubscription<Object?> _subscription;
  final _events = StreamController<TransferEvent>.broadcast(sync: true);

  /// Running ids, each with the token of its start: a pause or cancel
  /// while a start still prepares its call stops that start from reaching
  /// the platform.
  final Map<String, Object> _running = {};
  bool _asked = false;
  bool _closed = false;

  @override
  Stream<TransferEvent> get events => _events.stream;

  /// Told of each transfer that failed while the app was not running (a
  /// recovery report of state `failed`), with its cleaned detail.
  void Function(String id, TransferFailureKind kind, String? detail)?
  onFailedWhileAway;

  /// Ids running now.
  Set<String> get running => Set.unmodifiable(_running.keys);

  /// Why [request] is refused before the platform call besides the URL and
  /// part file checks, as fixed text naming the check (never a value), or
  /// null. The transfer then fails as [TransferFailureKind.unknown].
  @protected
  String? preflightRefusal(TransferRequest request) => null;

  /// Extra entries of every `start` map a platform engine adds (the
  /// Android engine's development names in development builds only, task
  /// 4.19 of add-reference-plugins); none by default.
  @protected
  Map<String, Object?> platformStartArgs() => const {};

  @override
  Future<void> start(TransferRequest request) async {
    if (_closed) throw StateError('$runtimeType is closed');
    final id = request.id;
    if (_running.containsKey(id)) {
      throw StateError('transfer $id is already running');
    }
    final token = Object();
    _running[id] = token;
    _askOnce();
    final refusal = SecureTransferPolicy.urlRefusal(request, request.url);
    _note('$id: start, host ${request.url.host}');
    if (refusal != null) {
      _failLater(id, token, TransferFailureKind.unsafeLink, refusal);
      return;
    }
    if (!_ownPartFile(request)) {
      _failLater(
        id,
        token,
        TransferFailureKind.unknown,
        'the part file is not inside the downloads directory',
      );
      return;
    }
    final preflight = preflightRefusal(request);
    if (preflight != null) {
      _failLater(
        id,
        token,
        TransferFailureKind.unknown,
        'the transfer engine would refuse the request: $preflight',
      );
      return;
    }
    final Map<String, Object?> args;
    try {
      args = _startArgs(
        request,
        title: await _title(request.entryId),
        unmeteredOnly: await _unmetered(request.entryId),
      );
    } on Object catch (e) {
      _failLater(
        id,
        token,
        TransferFailureKind.unknown,
        e.runtimeType.toString(),
      );
      return;
    }
    // Paused or cancelled while the call was prepared: never started.
    if (!identical(_running[id], token)) return;
    try {
      await _channel.invokeMethod<void>('start', args);
      _note('$id: handed to the platform');
    } on PlatformException catch (e) {
      // `invalid` carries fixed text naming the check (never a value).
      _fail(
        id,
        token,
        TransferFailureKind.unknown,
        e.code == 'invalid'
            ? 'the transfer engine refused the request: '
                  '${_platformText('${e.message}')}'
            : 'the transfer engine failed '
                  '(${_platformText(e.code)}: ${_platformText('${e.message}')})',
      );
    } on MissingPluginException {
      _fail(id, token, TransferFailureKind.unknown, 'no transfer engine');
    }
  }

  /// The `start` map of [request].
  Map<String, Object?> _startArgs(
    TransferRequest request, {
    required String title,
    required bool unmeteredOnly,
  }) => {
    'id': request.id,
    'entryId': request.entryId,
    'ordinal': request.ordinal,
    // The host as checked, so the platform reads the same name.
    'url': request.allowlist.checkedUri(request.url).toString(),
    'partFile': request.partFile,
    'expectedBytes': request.expectedBytes,
    'maxBytesWhenUnknown': request.maxBytesWhenUnknown,
    'offset': request.offset,
    'headers': Map<String, String>.of(request.headers),
    'etag': request.etag,
    'lastModified': request.lastModified,
    'allowlist': request.allowlist.patterns,
    'title': title,
    'unmeteredOnly': unmeteredOnly,
    if (request.entryBytes > 0) 'entryBytes': request.entryBytes,
    if (request.entryBytes > 0) 'bytesBefore': request.bytesBefore,
    ...platformStartArgs(),
  };

  @override
  Future<void> pause(String id) => _stop(id, 'pause');

  @override
  Future<void> cancel(String id) => _stop(id, 'cancel');

  Future<void> _stop(String id, String method) async {
    // Forgotten first: whatever the platform still sends for it is dropped.
    if (_running.remove(id) == null) return;
    _note('$id: $method');
    try {
      await _channel.invokeMethod<void>(method, {'id': id});
    } on Object catch (e) {
      _log('$method failed', e);
    }
  }

  @override
  Future<List<RecoveredTransfer>> recoveredTransfers() async {
    final List<Object?>? answer;
    try {
      answer = await _channel.invokeListMethod<Object?>('recovered');
    } on Object catch (e) {
      _log('recovered failed', e);
      return const [];
    }
    final out = <RecoveredTransfer>[];
    for (final item in answer ?? const <Object?>[]) {
      final parsed = _recovered(item);
      if (parsed != null) {
        out.add(parsed);
      } else if (_reportsFailuresWhileAway) {
        await _failedWhileAway(item);
      }
    }
    _note('recovered ${out.length} transfer(s)');
    return out;
  }

  /// A `failed` report: its reason is logged (it would otherwise be lost),
  /// then the platform forgets it. The reconciler resumes the file from its
  /// part file, as for a transfer the platform no longer knows.
  Future<void> _failedWhileAway(Object? item) async {
    if (item is! Map || item['state'] != 'failed') return;
    final id = item['id'];
    if (id is! String || _split(id) == null) return;
    _note(
      '$id: failed while the app was not running: '
      '${_kind(item['kind']).name} (${_detail(item['detail']) ?? ''})',
    );
    onFailedWhileAway?.call(id, _kind(item['kind']), _detail(item['detail']));
    await acknowledge(id);
  }

  @override
  Future<void> acknowledge(String id) async {
    if (_split(id) == null) return;
    try {
      await _channel.invokeMethod<void>('acknowledge', {'id': id});
    } on Object catch (e) {
      _log('acknowledge failed', e);
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _running.clear();
    await _subscription.cancel();
    await _events.close();
  }

  // ------------------------------------------------------------- internals

  bool _ownPartFile(TransferRequest request) {
    try {
      return request.partFile ==
          _paths.partFile(request.entryId, request.ordinal);
    } on ArgumentError {
      return false;
    }
  }

  Future<String> _title(String entryId) async {
    try {
      return await _titleOf?.call(entryId) ?? '';
    } on Object {
      return '';
    }
  }

  /// A failing answer is the safe one: unmetered only.
  Future<bool> _unmetered(String entryId) async {
    try {
      return await _unmeteredOnly(entryId);
    } on Object {
      return true;
    }
  }

  void _askOnce() {
    final ask = _askOnFirstStart;
    if (_asked || ask == null) return;
    _asked = true;
    unawaited(
      Future<void>(ask).then<void>(
        (_) {},
        onError: (Object e) => _log('notification permission', e),
      ),
    );
  }

  /// Fails [id] after `start` returned (results arrive on [events]).
  void _failLater(
    String id,
    Object token,
    TransferFailureKind kind,
    String detail,
  ) => scheduleMicrotask(() => _fail(id, token, kind, detail));

  /// Fails the start [token] of [id], unless it was stopped (or started
  /// again) in the meantime.
  void _fail(String id, Object token, TransferFailureKind kind, String detail) {
    if (!identical(_running[id], token)) return;
    _running.remove(id);
    _note('$id: failed before the platform ran it: ${kind.name} ($detail)');
    _add(TransferFailed(id, kind, detail: detail));
  }

  void _add(TransferEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  void _onPlatformEvent(Object? raw) {
    if (raw is! Map) return;
    final id = raw['id'];
    if (id is! String || !_running.containsKey(id)) return;
    switch (raw['type']) {
      case 'progress':
        final bytes = raw['bytesDone'];
        if (bytes is! int || bytes < 0) return;
        _add(
          TransferProgress(
            id,
            bytesDone: bytes,
            etag: _string(raw['etag']),
            lastModified: _string(raw['lastModified']),
          ),
        );
      case 'restarted':
        _note('$id: restarted from zero');
        _add(TransferRestarted(id));
      case 'completed':
        final bytes = raw['bytes'];
        if (bytes is! int || bytes < 0) return;
        // Forgotten before the event, so a listener may start it again.
        _running.remove(id);
        _note('$id: completed, $bytes bytes');
        _add(TransferCompleted(id, bytes: bytes));
      case 'failed':
        _running.remove(id);
        _note(
          '$id: failed: ${_kind(raw['kind']).name} '
          '(${_detail(raw['detail'])})',
        );
        _add(
          TransferFailed(
            id,
            _kind(raw['kind']),
            detail: _detail(raw['detail']),
          ),
        );
    }
  }

  void _onPlatformError(Object error) => _log('event channel', error);

  static String? _string(Object? v) => v is String ? v : null;

  static String? _detail(Object? v) => v is String ? _platformText(v) : null;

  static final _pathLike = RegExp(r'(?:[A-Za-z][A-Za-z0-9+.-]*://)?\S*/\S*');
  static final _queryLike = RegExp(r'[?&#]\S*');
  static final _secretLike = RegExp(
    r'(bearer|basic|token|key|auth\w*|cookie|sig\w*)(?:\s*[=:]\s*|\s+)'
    r'(?:bearer\s+|basic\s+)?\S+',
    caseSensitive: false,
  );

  /// A text from the platform (an error message, a failure detail) with
  /// anything path-, query- or credential-like removed, by the rules of the
  /// native `TransferLog.clean`, and at most 200 characters. The native
  /// engines send fixed texts; this keeps a link out of a log line and a
  /// stored detail even if one ever sent more (add-librivox-debrid D10).
  static String _platformText(String? text) {
    if (text == null || text.trim().isEmpty) return '';
    final out = text
        .replaceAll(_pathLike, '<path>')
        .replaceAll(_queryLike, '')
        .replaceAllMapped(_secretLike, (m) => '${m[1]} <hidden>');
    return out.length <= 200 ? out : out.substring(0, 200);
  }

  static TransferFailureKind _kind(Object? name) {
    for (final kind in TransferFailureKind.values) {
      if (kind.name == name) return kind;
    }
    return TransferFailureKind.unknown;
  }

  static RecoveredTransfer? _recovered(Object? item) {
    if (item is! Map) return null;
    final id = item['id'];
    if (id is! String) return null;
    final split = _split(id);
    if (split == null) return null;
    final (entryId, ordinal) = split;
    switch (item['state']) {
      case 'running':
        return RecoveredRunning(entryId, ordinal);
      case 'finished':
        final bytes = item['bytes'];
        if (bytes is! int || bytes < 0) return null;
        return RecoveredFinished(entryId, ordinal, bytes: bytes);
    }
    return null;
  }

  /// `<entryId>/<ordinal>` of a host-generated entry id, or null.
  static (String, int)? _split(String id) {
    final m = _id.firstMatch(id);
    if (m == null) return null;
    final ordinal = int.tryParse(m.group(2)!);
    if (ordinal == null || ordinal >= DownloadLimits.maxFiles) return null;
    if ('${m.group(1)}/$ordinal' != id) return null;
    return (m.group(1)!, ordinal);
  }

  static final _id = RegExp(
    '^([A-Za-z0-9_-]{1,${DownloadLimits.maxEntryIdLength}})/([0-9]{1,3})\$',
  );

  void _log(String what, Object error) =>
      debugPrint('Golpo: downloads: $_label: $what: ${error.runtimeType}');

  /// A state change, in debug builds only: ids, host names, kinds and
  /// fixed details; never a path, query, header or token.
  static void _note(String line) {
    if (kDebugMode) debugPrint('GolpoTransfer: $line');
  }
}

/// A file handed over, not yet started by the manager.
final class _Ahead {
  _Ahead(this.taken);

  /// Whether the platform took it.
  final Future<bool> taken;

  /// The platform's last event of it, replayed when the manager starts it.
  Map<Object?, Object?>? last;

  bool get ended => last?['type'] == 'completed' || last?['type'] == 'failed';
}

/// Going on without the app (task 3.46, design D13): the platform runs the
/// files behind the started one by itself, in order, one at a time. This
/// side keeps what the platform says about them until the manager gets
/// there, so to the manager every file looks like one it started.
///
/// It relies on two rules of `DownloadsChannel.kt`: a `pause` or `cancel`
/// stops the whole entry of its id, and after a failure the platform drops
/// the entry's other files before it reports it.
abstract base class QueueAheadChannelEngine extends ChannelTransferEngine
    implements QueueAheadEngine {
  QueueAheadChannelEngine({
    required super.label,
    required super.paths,
    required super.unmeteredOnly,
    required super.channel,
    required super.platformEvents,
    super.titleOf,
    super.askOnFirstStart,
  });

  /// Files sent per call: small enough that a pause never waits long behind
  /// the platform storing them (each is encrypted by itself).
  static const handOverBatch = 20;

  final Map<String, _Ahead> _ahead = {};

  /// Entries whose files are being sent now, each with that run's token.
  final Map<String, Object> _sending = {};

  @override
  void handOver(List<TransferRequest> requests) {
    if (_closed || requests.isEmpty) return;
    final entryId = requests.first.entryId;
    if (_sending.containsKey(entryId)) return;
    if (!_running.keys.any((id) => _isOf(id, entryId))) return;
    final fresh = <TransferRequest>[];
    for (final r in requests) {
      if (r.entryId != entryId) return;
      if (_ahead.containsKey(r.id) || _running.containsKey(r.id)) continue;
      // Checked as `start` checks it. One that is refused is left to its own
      // `start`, which reports why; nothing behind it goes first.
      if (SecureTransferPolicy.urlRefusal(r, r.url) != null ||
          !_ownPartFile(r) ||
          preflightRefusal(r) != null) {
        break;
      }
      fresh.add(r);
    }
    if (fresh.isEmpty) return;
    final token = _sending[entryId] = Object();
    unawaited(
      _send(entryId, token, fresh).whenComplete(() {
        if (identical(_sending[entryId], token)) _sending.remove(entryId);
      }),
    );
  }

  Future<void> _send(
    String entryId,
    Object token,
    List<TransferRequest> requests,
  ) async {
    final title = await _title(entryId);
    for (var at = 0; at < requests.length; at += handOverBatch) {
      final unmeteredOnly = await _unmetered(entryId);
      // Stopped, failed or closed meanwhile.
      if (!identical(_sending[entryId], token)) return;
      final batch = [
        for (final r in requests.skip(at).take(handOverBatch))
          // Started by the manager before its turn to be sent came.
          if (!_running.containsKey(r.id)) r,
      ];
      if (batch.isEmpty) continue;
      final taken = _invokeHandOver(entryId, [
        for (final r in batch)
          _startArgs(r, title: title, unmeteredOnly: unmeteredOnly),
      ]);
      // Known before the platform answers: it may report on them at once.
      final held = {for (final r in batch) r.id: _Ahead(taken)};
      _ahead.addAll(held);
      if (!await taken) {
        _ahead.removeWhere((id, a) => identical(held[id], a));
        return;
      }
    }
  }

  Future<bool> _invokeHandOver(
    String entryId,
    List<Map<String, Object?>> requests,
  ) async {
    try {
      final taken = await _channel.invokeMethod<bool>('handOver', {
        'entryId': entryId,
        'requests': requests,
      });
      return taken ?? false;
    } on Object catch (e) {
      _log('handOver failed', e);
      return false;
    }
  }

  @override
  Future<void> start(TransferRequest request) async {
    final id = request.id;
    final ahead = _ahead[id];
    if (ahead == null || _closed || _running.containsKey(id)) {
      return super.start(request);
    }
    _ahead.remove(id);
    final token = Object();
    _running[id] = token;
    final last = ahead.last;
    if (last != null) {
      ChannelTransferEngine._note('$id: start, already ${last['type']}');
      // After `start` returned, as every result.
      scheduleMicrotask(() {
        if (identical(_running[id], token)) super._onPlatformEvent(last);
      });
      return;
    }
    ChannelTransferEngine._note('$id: start, handed over before');
    if (await ahead.taken || !identical(_running[id], token)) return;
    // The platform did not take it after all: start it as usual.
    _running.remove(id);
    return super.start(request);
  }

  @override
  Future<void> release(String entryId) async {
    _sending.remove(entryId);
    final first = _ahead.keys.where((id) => _isOf(id, entryId)).firstOrNull;
    if (first == null) return;
    _drop(entryId);
    ChannelTransferEngine._note('$entryId: files handed over are stopped');
    try {
      await _channel.invokeMethod<void>('pause', {'id': first});
    } on Object catch (e) {
      _log('release failed', e);
    }
  }

  @override
  Future<void> _stop(String id, String method) {
    // The platform stops the whole entry with it.
    if (_running.containsKey(id)) _drop(_entryOf(id));
    return super._stop(id, method);
  }

  /// The settings may have changed: tells the platform the constraint of
  /// each entry it has files of, when it is another one now.
  @protected
  Future<void> networkRulesChanged() async {
    final entries = {
      for (final id in _running.keys) _entryOf(id),
      for (final id in _ahead.keys) _entryOf(id),
    };
    for (final entryId in entries) {
      final unmeteredOnly = await _unmetered(entryId);
      if (_closed) return;
      try {
        await _channel.invokeMethod<void>('networkRule', {
          'entryId': entryId,
          'unmeteredOnly': unmeteredOnly,
        });
      } on Object catch (e) {
        _log('networkRule failed', e);
      }
    }
  }

  @override
  void _onPlatformEvent(Object? raw) {
    if (raw is Map) {
      final id = raw['id'];
      if (id is String) {
        final ahead = _running.containsKey(id) ? null : _ahead[id];
        if (ahead != null && !ahead.ended && _isEvent(raw)) ahead.last = raw;
        if (raw['type'] == 'failed' &&
            (ahead != null || _running.containsKey(id))) {
          // The platform dropped what was behind it.
          final entryId = _entryOf(id);
          _sending.remove(entryId);
          _ahead.removeWhere((k, a) => _isOf(k, entryId) && !a.ended);
        }
        if (ahead != null) return;
      }
    }
    super._onPlatformEvent(raw);
  }

  /// Whether [raw] is an event `_onPlatformEvent` will understand later.
  static bool _isEvent(Map<Object?, Object?> raw) => switch (raw['type']) {
    'progress' => raw['bytesDone'] is int,
    'completed' => raw['bytes'] is int,
    'restarted' || 'failed' => true,
    _ => false,
  };

  @override
  Future<void> close() {
    _sending.clear();
    _ahead.clear();
    return super.close();
  }

  void _drop(String entryId) {
    _sending.remove(entryId);
    _ahead.removeWhere((id, _) => _isOf(id, entryId));
  }

  static String _entryOf(String id) => id.substring(0, id.lastIndexOf('/'));

  static bool _isOf(String id, String entryId) => _entryOf(id) == entryId;
}

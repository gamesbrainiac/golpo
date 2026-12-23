/// The Android background transfer engine's Dart side (task 3.16 of
/// add-search-and-downloads; design D8, D12, D13): a [TransferEngine] and
/// [TransferRecoverySource] over the method channel
/// [androidDownloadsChannelName] and the event channel
/// [androidDownloadsEventsName], answered by `DownloadsChannel.kt`, which
/// runs every file as WorkManager work in a `dataSync` foreground service.
///
/// The bytes move natively, with the SAME rules as the Dart engine enforced
/// again natively (HTTPS only; the allowlist on every redirect hop; one DNS
/// lookup per hop whose every address must be public, and the connection
/// pinned to a vetted address; descriptor headers only to the descriptor's
/// own origin; size limits; `If-Range` resume; part files only at the
/// engine's own path inside `<storage root>/Downloads`). This side checks
/// first what it can, so a request the policy refuses never reaches the
/// platform:
/// * the URL with [SecureTransferPolicy.urlRefusal] (HTTPS, no userinfo,
///   default port, no IP literal, on the allowlist), and it sends the URL
///   with the host normalised as checked ([DomainAllowlist.checkedUri]);
/// * the part file must be exactly [DownloadPaths.partFile] of the request.
///
/// ## Channel contract
///
/// `start` takes `{id, entryId, ordinal, url, partFile, expectedBytes,
/// maxBytesWhenUnknown?, offset, headers, etag?, lastModified?, allowlist,
/// title, unmeteredOnly}` and answers null, or the error `invalid` when the
/// platform refuses the input. `pause({id})`, `cancel({id})` and
/// `acknowledge({id})` answer null; `recovered()` answers
/// `[{id, state: running|finished, bytes?}]`. Events are maps
/// `{id, type: progress|restarted|completed|failed}` with `bytesDone`,
/// `etag`, `lastModified` (progress), `bytes` (completed) or `kind` (a
/// [TransferFailureKind] name) and `detail` (failed). The platform sends at
/// most one progress event per [DownloadLimits.transferProgressInterval] or
/// [DownloadLimits.transferProgressBytes] per transfer.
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

/// The method channel `DownloadsChannel.kt` answers.
const androidDownloadsChannelName = 'me.nafiulis.golpo/downloads';

/// The event channel of transfer events.
const androidDownloadsEventsName = 'me.nafiulis.golpo/downloads/events';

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

/// See the library comment.
final class AndroidTransferEngine implements NativeTransferEngine {
  /// `paths` is where part files must be. `unmeteredOnly` answers the
  /// network constraint per entry, `titleOf` the notification's title.
  /// [askNotificationPermission] runs once, at the first start, and is never
  /// awaited (a refused or pending prompt never holds a download).
  /// [channel] and [platformEvents] are seams for tests.
  AndroidTransferEngine({
    required this._paths,
    required this._unmeteredOnly,
    this._titleOf,
    Future<void> Function()? askNotificationPermission,
    MethodChannel? channel,
    Stream<Object?>? platformEvents,
  }) : _askPermission = askNotificationPermission,
       _channel = channel ?? const MethodChannel(androidDownloadsChannelName) {
    _subscription =
        (platformEvents ??
                const EventChannel(androidDownloadsEventsName)
                    .receiveBroadcastStream())
            .listen(_onPlatformEvent, onError: _onPlatformError);
  }

  /// Builds the engine of a composition.
  static NativeTransferEngineBuilder builder({
    Future<void> Function()? askNotificationPermission,
  }) =>
      (inputs) => AndroidTransferEngine(
        paths: inputs.paths,
        unmeteredOnly: (id) => unmeteredOnlyFor(inputs, id),
        titleOf: (id) async => (await inputs.store.find(id))?.entry.title,
        askNotificationPermission: askNotificationPermission,
      );

  final DownloadPaths _paths;
  final Future<bool> Function(String entryId) _unmeteredOnly;
  final Future<String?> Function(String entryId)? _titleOf;
  final Future<void> Function()? _askPermission;
  final MethodChannel _channel;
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

  /// Ids running now.
  Set<String> get running => Set.unmodifiable(_running.keys);

  @override
  Future<void> start(TransferRequest request) async {
    if (_closed) throw StateError('AndroidTransferEngine is closed');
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
    final Map<String, Object?> args;
    try {
      args = {
        'id': id,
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
        'title': await _title(request.entryId),
        'unmeteredOnly': await _unmetered(request.entryId),
      };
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
            ? 'the transfer engine refused the request: ${e.message}'
            : 'the transfer engine failed (${e.code}: ${e.message})',
      );
    } on MissingPluginException {
      _fail(id, token, TransferFailureKind.unknown, 'no transfer engine');
    }
  }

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
      if (parsed != null) out.add(parsed);
    }
    _note('recovered ${out.length} transfer(s)');
    return out;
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
    final ask = _askPermission;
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
        _note('$id: failed: ${raw['kind']} (${_string(raw['detail'])})');
        _add(
          TransferFailed(
            id,
            _kind(raw['kind']),
            detail: _string(raw['detail']),
          ),
        );
    }
  }

  void _onPlatformError(Object error) => _log('event channel', error);

  static String? _string(Object? v) => v is String ? v : null;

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

  static void _log(String what, Object error) => debugPrint(
    'Golpo: downloads: Android engine: $what: ${error.runtimeType}',
  );

  /// A state change, in debug builds only: ids, host names, kinds and
  /// fixed details; never a path, query, header or token.
  static void _note(String line) {
    if (kDebugMode) debugPrint('GolpoTransfer: $line');
  }
}

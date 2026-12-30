/// Entries for the audiobook and text files a transfer engine fetches for a
/// plugin (log-plugin-requests design D1 and D3).
///
/// The Dart, Android and iOS engines report the same few failures in the same
/// fixed words (`http_range_engine.dart`, `RangeTransfer.kt`,
/// `ResponseRules.swift`), so what an entry needs is written here once, from
/// what they report. One transfer is one entry: its retries, the pieces of a
/// resumed file and its redirects happen inside the engine, which reports
/// only how the whole ended.
///
/// An entry never repeats a text of an engine. A known one is explained in
/// words of this file, and any other is only called unknown: whatever a
/// platform may put in an error can therefore not reach the log.
library;

import 'dart:async';

import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';

import '../services/secure_http_client.dart';
import 'request_log.dart';

/// [TransferEngine] that writes an entry for each transfer of the engine it
/// wraps, and changes nothing else: [events] is that engine's own stream and
/// every call goes straight to it.
base class LoggedTransferEngine implements TransferEngine {
  /// Wraps [engine]; the result is a [QueueAheadEngine] when it is one.
  factory LoggedTransferEngine(TransferEngine engine, PluginRequestLog log) =>
      engine is QueueAheadEngine
      ? _LoggedQueueAheadEngine(engine, log)
      : LoggedTransferEngine._(engine, log);

  LoggedTransferEngine._(this._engine, this._log) {
    _subscription = _engine.events.listen(_onEvent);
  }

  final TransferEngine _engine;
  final PluginRequestLog _log;
  final Map<String, _Transfer> _running = {};
  late final StreamSubscription<TransferEvent> _subscription;

  @override
  Stream<TransferEvent> get events => _engine.events;

  /// Whether the platform may have begun the file [id] before its `start`.
  bool _beganEarlier(String id) => false;

  @override
  Future<void> start(TransferRequest request) {
    final id = request.id;
    final fresh = !_running.containsKey(id) && request.pluginId.isNotEmpty;
    if (fresh) {
      _running[id] = _Transfer(
        request,
        _log.begin(
          pluginId: request.pluginId,
          purpose: request.isText
              ? RequestPurpose.text
              : RequestPurpose.download,
          url: '${request.url}',
          file: request.isText ? null : request.ordinal + 1,
          allowlist: request.allowlist,
        ),
        timed: !_beganEarlier(id),
      );
    }
    final started = _engine.start(request);
    if (fresh) {
      unawaited(
        // Not accepted: there is no transfer to write about.
        started.then((_) {}, onError: (Object _) => _running.remove(id)),
      );
    }
    return started;
  }

  @override
  Future<void> pause(String id) {
    _stopped(id, 'It was paused, or waits for another network');
    return _engine.pause(id);
  }

  @override
  Future<void> cancel(String id) {
    _stopped(id, 'The download was cancelled');
    return _engine.cancel(id);
  }

  void _stopped(String id, String why) {
    final transfer = _running.remove(id);
    transfer?.trace.transferred(
      stage: RequestStage.cancelled,
      cause: SecureHttpFailure.aborted.reason,
      detail: why,
      received: transfer.received,
      timed: transfer.timed,
    );
  }

  void _onEvent(TransferEvent event) {
    final transfer = _running[event.id];
    if (transfer == null) return;
    switch (event) {
      case TransferProgress(:final bytesDone):
        transfer.reached(bytesDone);
      case TransferRestarted():
        transfer.restarted();
      case TransferCompleted(:final bytes):
        _running.remove(event.id);
        transfer
          ..reached(bytes)
          ..trace.transferred(
            detail: 'The file is complete',
            received: transfer.received,
            timed: transfer.timed,
          );
      case TransferFailed(:final kind, :final detail):
        _running.remove(event.id);
        final end = TransferEnd.of(kind, detail, request: transfer.request);
        transfer.trace.transferred(
          stage: end.stage,
          cause: end.cause,
          detail: end.detail,
          status: end.status,
          received: transfer.received,
          timed: transfer.timed,
        );
    }
  }

  /// Stops writing entries. The wrapped engine is its owner's to close.
  Future<void> close() async {
    _running.clear();
    await _subscription.cancel();
  }
}

final class _LoggedQueueAheadEngine extends LoggedTransferEngine
    implements QueueAheadEngine {
  _LoggedQueueAheadEngine(QueueAheadEngine super.engine, super.log)
    : _ahead = engine,
      super._();

  final QueueAheadEngine _ahead;
  final Set<String> _handedOver = {};

  // The platform goes on to these by itself, so nobody here knows when one
  // began.
  @override
  bool _beganEarlier(String id) => _handedOver.remove(id);

  @override
  void handOver(List<TransferRequest> requests) {
    _handedOver.addAll([for (final r in requests) r.id]);
    _ahead.handOver(requests);
  }

  @override
  Future<void> release(String entryId) {
    _handedOver.removeWhere((id) => id.startsWith('$entryId/'));
    return _ahead.release(entryId);
  }
}

/// One running transfer.
final class _Transfer {
  _Transfer(this.request, this.trace, {required this.timed})
    : _from = request.offset,
      _at = request.offset;

  final TransferRequest request;
  final PluginRequestTrace trace;
  final bool timed;

  /// Bytes of parts that were thrown away again.
  int _before = 0;
  int _from;
  int _at;

  /// Bytes this transfer got from the server, as far as it was told.
  int get received => _before + _at - _from;

  void reached(int bytesDone) {
    if (bytesDone > _at) _at = bytesDone;
  }

  void restarted() {
    _before = received;
    _from = 0;
    _at = 0;
  }
}

/// Entries for what a platform engine did while Golpo was not running: it
/// wraps the engine's [TransferRecoverySource]. By then nobody knows the
/// address any more (it is never stored), so the entry has none.
final class LoggedTransferRecovery implements TransferRecoverySource {
  /// [ownerOf] answers whose file a download entry is, or null.
  LoggedTransferRecovery(this._source, this._log, this._ownerOf);

  final TransferRecoverySource _source;
  final PluginRequestLog _log;
  final Future<({String pluginId, bool isText})?> Function(String entryId)
  _ownerOf;

  @override
  Future<List<RecoveredTransfer>> recoveredTransfers() async {
    final all = await _source.recoveredTransfers();
    for (final RecoveredFinished file
        in all.whereType<RecoveredFinished>().toList()) {
      unawaited(
        _write(
          file.id,
          (trace) => trace.transferred(
            detail: 'The file was completed while Golpo was not running',
            received: file.bytes,
            timed: false,
          ),
        ),
      );
    }
    return all;
  }

  @override
  Future<void> acknowledge(String id) => _source.acknowledge(id);

  /// Writes the entry of file [id] (`<entryId>/<ordinal>`), which failed
  /// while Golpo was not running.
  void failedWhileAway(String id, TransferFailureKind kind, String? detail) {
    final end = TransferEnd.of(kind, detail);
    unawaited(
      _write(
        id,
        (trace) => trace.transferred(
          stage: end.stage,
          cause: end.cause,
          detail: '${end.detail} (while Golpo was not running)',
          status: end.status,
          timed: false,
        ),
      ),
    );
  }

  /// Writes the entry of file [id], `<entryId>/<ordinal>`.
  Future<void> _write(
    String id,
    void Function(PluginRequestTrace trace) end,
  ) async {
    try {
      final parts = id.split('/');
      final owner = await _ownerOf(parts.first);
      if (owner == null) return;
      final ordinal = int.tryParse(parts.last);
      end(
        _log.begin(
          pluginId: owner.pluginId,
          purpose: owner.isText ? RequestPurpose.text : RequestPurpose.download,
          url: '',
          file: owner.isText || ordinal == null ? null : ordinal + 1,
        ),
      );
    } on Object {
      // A log entry never stops a launch.
    }
  }
}

/// How a failed transfer is explained.
final class TransferEnd {
  const TransferEnd._(this.stage, this.cause, this.detail, {this.status});

  /// [detail] is the engine's fixed text. With [request] the rule that
  /// refused its own address can be named.
  factory TransferEnd.of(
    TransferFailureKind kind,
    String? detail, {
    TransferRequest? request,
  }) {
    final said = detail ?? '';
    final status = int.tryParse(
      RegExp(r'^HTTP ([1-5][0-9]{2})\b').firstMatch(said)?.group(1) ?? '',
    );
    if (status != null) {
      return TransferEnd._(
        RequestStage.reading,
        RequestCause.unexpectedStatus,
        kind == TransferFailureKind.linkRejected
            ? 'The server no longer accepts the link that the plugin gave'
            : 'The server answered with status $status instead of the file',
        status: status,
      );
    }
    if (kind == TransferFailureKind.unsafeLink &&
        request != null &&
        SecureTransferPolicy.urlRefusal(request, request.url) != null) {
      final (cause, why) = explainRefusedAddress(
        '${request.url}',
        request.allowlist,
      );
      return TransferEnd._(RequestStage.refused, cause, why);
    }
    for (final (start, end) in _known) {
      if (said.startsWith(start)) return end;
    }
    return switch (kind) {
      TransferFailureKind.network => const TransferEnd._(
        RequestStage.waiting,
        'connection-lost',
        'The connection failed',
      ),
      TransferFailureKind.server => const TransferEnd._(
        RequestStage.reading,
        RequestCause.unexpectedStatus,
        'The server did not send the file as asked, several times',
      ),
      TransferFailureKind.linkRejected => const TransferEnd._(
        RequestStage.reading,
        RequestCause.unexpectedStatus,
        'The server no longer accepts the link that the plugin gave',
      ),
      TransferFailureKind.notFound => const TransferEnd._(
        RequestStage.reading,
        RequestCause.unexpectedStatus,
        'The server does not have the file',
      ),
      TransferFailureKind.unsafeLink => const TransferEnd._(
        RequestStage.refused,
        'unsafe-link',
        'The link, or a redirect of it, is not one that Golpo may follow',
      ),
      TransferFailureKind.tooMuchData => TransferEnd._(
        RequestStage.size,
        SecureHttpFailure.responseTooLarge.reason,
        'The server sent more than the size that the plugin gave',
      ),
      TransferFailureKind.storageFull => const TransferEnd._(
        RequestStage.reading,
        'storage-full',
        'There is no space left on the device',
      ),
      TransferFailureKind.unknown => const TransferEnd._(
        RequestStage.reading,
        'unknown',
        'The transfer failed for a reason that the system did not name',
      ),
    };
  }

  final RequestStage stage;
  final String cause;
  final String detail;
  final int? status;

  /// The fixed texts of the three engines, by how they begin.
  static final _known = <(String, TransferEnd)>[
    (
      'name lookup',
      TransferEnd._(
        RequestStage.lookup,
        SecureHttpFailure.dnsFailed.reason,
        'The host name could not be looked up',
      ),
    ),
    (
      'connection failed',
      TransferEnd._(
        RequestStage.connect,
        SecureHttpFailure.connectFailed.reason,
        'The connection to the server failed',
      ),
    ),
    (
      'secure connection failed',
      TransferEnd._(
        RequestStage.tls,
        SecureHttpFailure.tlsFailed.reason,
        "The server's certificate or secure connection was not accepted",
      ),
    ),
    (
      'secure connection dropped',
      const TransferEnd._(
        RequestStage.tls,
        'connection-lost',
        'The server broke off the secure connection',
      ),
    ),
    (
      'connection stalled',
      TransferEnd._(
        RequestStage.reading,
        SecureHttpFailure.timeout.reason,
        'The time ran out while reading the file: no more bytes came',
      ),
    ),
    (
      'connection dropped',
      const TransferEnd._(
        RequestStage.reading,
        'connection-lost',
        'The connection broke while reading the file',
      ),
    ),
    (
      'body ended early',
      const TransferEnd._(
        RequestStage.reading,
        'connection-lost',
        'The server stopped before the end of the file',
      ),
    ),
    (
      'empty body',
      const TransferEnd._(
        RequestStage.reading,
        'connection-lost',
        'The server sent an empty file',
      ),
    ),
    (
      "a host not on the plugin's allowlist",
      const TransferEnd._(
        RequestStage.refused,
        RequestCause.hostNotInManifest,
        'The server redirects to a host that this file may not come from: it '
        'is missing from permissions.network ("Allow any website" on the '
        "plugin's page would allow it), or the link holds a secret and left "
        'the site it belongs to',
      ),
    ),
    (
      'the host resolved to a',
      TransferEnd._(
        RequestStage.lookup,
        SecureHttpFailure.addressNotAllowed.reason,
        'The host name leads to an address plugins may not reach',
      ),
    ),
    (
      'connected to a',
      TransferEnd._(
        RequestStage.connect,
        SecureHttpFailure.addressNotAllowed.reason,
        'The host name leads to an address plugins may not reach',
      ),
    ),
    (
      'not an https link',
      TransferEnd._(
        RequestStage.refused,
        SecureHttpFailure.insecureScheme.reason,
        'The server redirects to an address that is not https',
      ),
    ),
    (
      'too many redirects',
      TransferEnd._(
        RequestStage.refused,
        SecureHttpFailure.tooManyRedirects.reason,
        'The server redirects too many times',
      ),
    ),
    for (final text in const [
      'Background App Refresh is off',
      'the system cancelled the transfer',
      'the system stopped it',
      'the user force-quit the app',
    ])
      (
        text,
        const TransferEnd._(
          RequestStage.reading,
          'stopped-by-system',
          'The system stopped it, or the app was closed; the plugin is not '
              'the cause',
        ),
      ),
    for (final text in const [
      'bad redirect',
      'redirect without a location',
      'a redirect the engine',
      'redirect not followed',
    ])
      (
        text,
        const TransferEnd._(
          RequestStage.refused,
          'bad-redirect',
          'The server redirects to an address that cannot be used',
        ),
      ),
    for (final text in const [
      'the transfer engine',
      'no transfer engine',
      'the part file',
      'part file error',
    ])
      (
        text,
        const TransferEnd._(
          RequestStage.refused,
          'engine-failed',
          "Golpo's own transfer could not be started or stored; the plugin "
              'is not the cause',
        ),
      ),
  ];
}

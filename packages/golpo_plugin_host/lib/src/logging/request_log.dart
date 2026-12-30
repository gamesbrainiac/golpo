/// Entries for the network requests made for a plugin (log-plugin-requests;
/// plugin-sandbox spec, "Every request of a plugin is logged", "A failed
/// request says why" and "Request entries hold no secrets").
///
/// ## Who writes
///
/// [PluginRequestLog.begin] returns a [PluginRequestTrace]. The caller gives
/// it to the request as its [SecureHttpObserver] (so redirect hops and the
/// step a request ended at come from the one place that knows them) and ends
/// it with how the caller itself judged the answer. A trace only notes what
/// it is told and hands it to [PluginLogStore.addRequest]: redaction,
/// bounding and the database come later, in the store's own turns, so a
/// request never waits for its entry. No method of it throws, and nothing of
/// it reaches plugin code.
///
/// ## The shape of an entry (stable: the screen, the export and the SDK's
/// mock host use it; read it with [PluginRequestInfo.of])
///
/// A [StoredPluginLog] with `isRequest` and `fromHost`, a readable `message`
/// made from the fields, the call id and entry point when plugin code asked,
/// and the level `info` (answered, or cancelled), `warn` (status 400 and up)
/// or `error` (failed). Its `fields`, in this order, absent when unknown:
///
/// | field         | value |
/// |---------------|-------|
/// | `kind`        | `request` |
/// | `v`           | 1; a reader ignores fields it does not know |
/// | `purpose`     | `fetch`, `sign-in`, `cover`, `sample`, `download`, `text` |
/// | `method`      | `GET`, `POST`, ... |
/// | `url`         | the address, redacted, then cut to [maxRequestLogAddressChars]; of an audiobook, text or sample file only host and extension: `https://host/….mp3` |
/// | `params`      | of such a file and of a sign-in, whose `url` ends before the query: the names of the query parameters, `expires, token` |
/// | `file`        | of an audiobook file: its number in the book, from 1 |
/// | `hop`         | 1 for the first redirect target, 2 for the next, ... |
/// | `status`      | the HTTP status, when an answer arrived |
/// | `contentType` | the answer's `Content-Type` |
/// | `sent`        | bytes of the request body |
/// | `received`    | bytes of the answer's body that were read, after decompression |
/// | `ms`          | milliseconds from the start of this hop to its end; absent for a file the system fetched at a time of its own |
/// | `stage`       | only on failure, where it ended: [RequestStage.id] |
/// | `cause`       | only on failure, a fixed word: [RequestCause] or the `reason` the plugin got |
/// | `detail`      | the explanation, a sentence |
/// | `count`       | how many equal requests in a row this entry stands for, from 2 |
/// | `until`       | with `count`, when the last of them ended (ISO 8601, UTC) |
///
/// While the detailed log of the plugin is on, an entry of `host.fetch` also
/// has `requestHeaders`, `responseHeaders`, and `requestBody` or
/// `requestBodyNote` and `responseBody` or `responseBodyNote`: see
/// `request_log_detail.dart`.
///
/// `ms` and `until` are of the last request of a folded entry; the entry's
/// own time is the end of the first.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import '../runtime/host_bridge.dart';
import '../services/secure_http_client.dart';
import 'log_store.dart';
import 'redaction.dart';
import 'request_log_detail.dart';

/// What a request was made for.
enum RequestPurpose {
  /// `host.fetch` of plugin code.
  fetch('fetch'),

  /// The sign-in sheet, and every fetch that is part of a sign-in.
  signIn('sign-in'),

  /// A cover Golpo loads because a plugin's result names it.
  cover('cover'),

  /// The sample of a book.
  sample('sample'),

  /// An audiobook file.
  download('download'),

  /// A companion text file.
  text('text');

  const RequestPurpose(this.id);

  /// The `purpose` field.
  final String id;

  /// Whether the address is a link to a file that whoever holds it may open:
  /// only its host, extension and parameter names are ever logged.
  bool get isFile => switch (this) {
    RequestPurpose.sample ||
    RequestPurpose.download ||
    RequestPurpose.text => true,
    _ => false,
  };
}

/// Where a failed request ended.
enum RequestStage {
  /// Refused by a rule before anything was sent.
  refused('refused'),

  /// Waiting for one of the plugin's request slots; nothing was sent.
  queue('queue'),

  /// Looking up the host name; nothing was sent.
  lookup('lookup'),

  /// Connecting; nothing was sent.
  connect('connect'),

  /// Securing the connection; nothing of the request was sent.
  tls('tls'),

  /// Sending the request and waiting for the head of the answer.
  waiting('waiting'),

  /// Reading the body of the answer, or making sense of it.
  reading('reading'),

  /// The answer went over a size limit.
  size('size'),

  /// Stopped because nobody wanted the answer any more.
  cancelled('cancelled');

  const RequestStage(this.id);

  /// The `stage` field.
  final String id;

  /// Whether nothing of the request had left the device.
  bool get nothingSent => index <= RequestStage.tls.index;
}

/// The `cause` words that are not a `reason` the plugin got.
abstract final class RequestCause {
  /// The host is not listed in the manifest.
  static const hostNotInManifest = 'host-not-in-manifest';

  /// The address cannot be used at all.
  static const badAddress = 'bad-address';

  /// The address names a port other than 443.
  static const portNotAllowed = 'port-not-allowed';

  /// Golpo loaded something that is not a picture.
  static const notAnImage = 'not-an-image';

  /// Golpo needed a file and the server answered with another status.
  static const unexpectedStatus = 'unexpected-status';
}

/// What a trace knows about one hop when it ends, before any redaction. Held
/// in memory until the store's next flush, never stored.
final class PluginRequestRecord {
  PluginRequestRecord._({
    required this.pluginId,
    required this.generation,
    required this.purpose,
    required this.method,
    required this.address,
    required this.hop,
    required this.elapsed,
    this.file,
    this.callId,
    this.entryPoint,
    this.status,
    this.contentType,
    this.sent = 0,
    this.received = 0,
    this.stage,
    this.cause,
    this.detail,
    this.capture,
  });

  final String pluginId;

  /// [PluginLogStore.generationOf] when the request started: the entry of a
  /// request that outlives its plugin is dropped.
  final int generation;
  final RequestPurpose purpose;
  final String method;
  final String address;
  final int hop;

  /// The number of an audiobook file in its book, from 1.
  final int? file;

  /// Null when nobody knows it.
  final Duration? elapsed;
  final int? callId;
  final String? entryPoint;
  final int? status;
  final String? contentType;
  final int sent;
  final int received;
  final RequestStage? stage;
  final String? cause;
  final String? detail;

  /// What a detailed entry adds, or null.
  final RequestCapture? capture;
}

/// Writes request entries. See the library comment.
final class PluginRequestLog {
  PluginRequestLog(this._store);

  final PluginLogStore _store;

  /// The switch of the detailed log.
  RequestLogDetail get detail => _store.detail;

  /// Starts the entry of a request to [url] for [pluginId]. [allowlist] lets
  /// it say which rule refused an address.
  PluginRequestTrace begin({
    required String pluginId,
    required RequestPurpose purpose,
    required String url,
    String method = 'GET',
    int? file,
    int? callId,
    String? entryPoint,
    DomainAllowlist? allowlist,
  }) => PluginRequestTrace._(
    _store,
    pluginId: pluginId,
    purpose:
        purpose == RequestPurpose.fetch && _signInCalls.contains(entryPoint)
        ? RequestPurpose.signIn
        : purpose,
    url: url,
    method: method,
    file: file,
    callId: callId,
    entryPoint: entryPoint,
    allowlist: allowlist,
  );

  /// Entry points whose fetches are the exchange of a sign-in.
  static const _signInCalls = {'signIn', 'signOut'};
}

/// The entry of one request while it runs: one hop at a time. The first call
/// that ends it counts.
final class PluginRequestTrace implements SecureHttpObserver {
  PluginRequestTrace._(
    this._store, {
    required this._pluginId,
    required this._purpose,
    required String url,
    required this._method,
    required this._file,
    required this._callId,
    required this._entryPoint,
    required this._allowlist,
  }) : _generation = _store.generationOf(_pluginId),
       _address = url;

  final PluginLogStore _store;
  final String _pluginId;
  final int _generation;
  final RequestPurpose _purpose;
  final int? _file;
  final int? _callId;
  final String? _entryPoint;
  final DomainAllowlist? _allowlist;

  /// The current hop.
  String _address;
  String _method;
  var _hop = 0;
  var _started = false;
  final _clock = Stopwatch()..start();
  SecureHttpPhase _phase = SecureHttpPhase.checking;
  Duration _phaseSince = Duration.zero;
  Duration? _answeredAt;
  int _sent = 0;
  int? _status;
  String? _contentType;
  int Function()? _received;
  bool _timed = true;
  RequestCapture? _capture;
  bool _ended = false;

  // ---- SecureHttpObserver ----------------------------------------------

  @override
  void onHopStart(
    String method,
    Uri url,
    Map<String, String> headers,
    List<int>? body,
  ) {
    _started = true;
    _method = method;
    _address = '$url';
    _sent = body?.length ?? 0;
    final fetch =
        _purpose == RequestPurpose.fetch || _purpose == RequestPurpose.signIn;
    _capture = fetch && _store.detail.isOn(_pluginId)
        ? RequestCapture(requestHeaders: headers, requestBody: body)
        : null;
  }

  @override
  void onPhase(SecureHttpPhase phase) {
    _phase = phase;
    _phaseSince = _clock.elapsed;
  }

  @override
  void onHopResponse(int statusCode, Map<String, List<String>> headers) {
    _status = statusCode;
    _contentType = headers['content-type']?.join(', ');
    _capture?.responseHeaders = headers;
  }

  @override
  void onRedirect(String target) {
    if (_ended) return;
    _add();
    _hop++;
    _address = target;
    _started = false;
    _clock.reset();
    _phase = SecureHttpPhase.checking;
    _phaseSince = Duration.zero;
    _answeredAt = null;
    _sent = 0;
    _status = null;
    _contentType = null;
    _received = null;
    _capture = null;
  }

  @override
  void onBody(int Function() received) => _received = received;

  // ---- The caller's side -------------------------------------------------

  /// The method, once the caller knows it is a valid one.
  void asks(String method) => _method = method;

  /// The whole answer has been read; what follows is not network time.
  /// [bytes] is that answer; a detailed entry copies its beginning.
  void bodyRead([Uint8List? bytes]) {
    _answeredAt ??= _clock.elapsed;
    if (bytes != null) _capture?.keepResponse(bytes);
  }

  /// The request was answered and the caller could use the answer.
  void answered() => _end();

  /// The answer arrived but the caller cannot use it.
  void unusable(String cause, String detail, {bool tooLarge = false}) => _end(
    stage: tooLarge ? RequestStage.size : RequestStage.reading,
    cause: cause,
    detail: detail,
  );

  /// The caller refused the request itself; nothing was sent.
  void refused(String cause, String detail) =>
      _end(stage: RequestStage.refused, cause: cause, detail: detail);

  /// The request ended while it waited for a slot, or before the client had
  /// it. [deadline] is the caller's own limit when that ran out.
  void endedInQueue({Duration? deadline}) => _end(
    stage: deadline == null ? RequestStage.cancelled : RequestStage.queue,
    cause: deadline == null
        ? SecureHttpFailure.aborted.reason
        : SecureHttpFailure.timeout.reason,
    detail: deadline == null
        ? 'The plugin no longer waited for it'
        : 'The time for a request (${_seconds(deadline)}) ran out while '
              'other requests of the plugin were still running',
  );

  /// The client failed with [error]. [deadline] is the caller's own limit
  /// when that is why the client was told to stop.
  void failed(SecureHttpException error, {Duration? deadline}) {
    final timedOut =
        deadline != null || error.failure == SecureHttpFailure.timeout;
    if (!timedOut && error.failure == SecureHttpFailure.aborted) {
      _end(
        stage: RequestStage.cancelled,
        cause: error.failure.reason,
        detail: 'Nobody waited for the answer any more, $_whileDoing',
      );
      return;
    }
    if (timedOut) {
      final waited = _seconds(_clock.elapsed - _phaseSince);
      final limit = deadline == null
          ? 'The time ran out'
          : 'The time for a request (${_seconds(deadline)}) ran out';
      _end(
        stage: _stageOfPhase,
        cause: SecureHttpFailure.timeout.reason,
        detail: '$limit $_whileDoing, after $waited of it',
      );
      return;
    }
    final (stage, cause, detail) = _explain(error);
    _end(stage: stage, cause: cause, detail: detail);
  }

  /// Ends the entry of something the system does by itself, so that Golpo
  /// sees neither a status nor sizes: the sign-in sheet, a streamed sample.
  void handedToSystem(String detail, {String? cause, RequestStage? stage}) =>
      _end(stage: stage, cause: cause, detail: detail);

  /// Ends the entry of a file that a transfer engine fetched. [received] are
  /// the bytes it got; without [timed] nobody knows how long that took.
  void transferred({
    RequestStage? stage,
    String? cause,
    String? detail,
    int? status,
    int received = 0,
    bool timed = true,
  }) {
    if (_ended) return;
    _status = status;
    _received = () => received;
    _timed = timed;
    _end(stage: stage, cause: cause, detail: detail);
  }

  // -------------------------------------------------------------------------

  String get _whileDoing => switch (_phase) {
    SecureHttpPhase.checking => 'before it was sent',
    SecureHttpPhase.lookup => 'while looking up the host name',
    SecureHttpPhase.connect => 'while connecting',
    SecureHttpPhase.tls => 'while securing the connection',
    SecureHttpPhase.waiting => 'while waiting for the answer',
    SecureHttpPhase.reading => 'while reading the answer',
  };

  RequestStage get _stageOfPhase => switch (_phase) {
    SecureHttpPhase.checking => RequestStage.queue,
    SecureHttpPhase.lookup => RequestStage.lookup,
    SecureHttpPhase.connect => RequestStage.connect,
    SecureHttpPhase.tls => RequestStage.tls,
    SecureHttpPhase.waiting => RequestStage.waiting,
    SecureHttpPhase.reading => RequestStage.reading,
  };

  (RequestStage, String, String) _explain(SecureHttpException error) {
    final failure = error.failure;
    final more = error.detail == null ? '' : ': ${error.detail}';
    switch (failure) {
      case SecureHttpFailure.insecureScheme:
      case SecureHttpFailure.domainNotAllowed:
        final (cause, why) = explainRefusedAddress(_address, _allowlist);
        return (RequestStage.refused, cause, why);
      case SecureHttpFailure.invalidRequest:
        return (RequestStage.refused, failure.reason, 'Not valid$more');
      case SecureHttpFailure.tooManyRedirects:
        return (
          RequestStage.refused,
          failure.reason,
          'Golpo follows at most $fetchMaxRedirects redirects',
        );
      case SecureHttpFailure.addressNotAllowed:
        return (
          RequestStage.lookup,
          failure.reason,
          'The host name leads to an address plugins may not reach$more',
        );
      case SecureHttpFailure.responseTooLarge:
        return (RequestStage.size, failure.reason, '${failure.message}$more');
      default:
        return (_stageOfPhase, failure.reason, '${failure.message}$more');
    }
  }

  void _end({RequestStage? stage, String? cause, String? detail}) {
    if (_ended) return;
    _add(stage: stage, cause: cause, detail: detail);
    _ended = true;
  }

  void _add({RequestStage? stage, String? cause, String? detail}) {
    _store.addRequest(
      PluginRequestRecord._(
        pluginId: _pluginId,
        generation: _generation,
        purpose: _purpose,
        method: _method,
        address: _address,
        hop: _hop,
        file: _file,
        elapsed: _timed ? _answeredAt ?? _clock.elapsed : null,
        callId: _callId,
        entryPoint: _entryPoint,
        status: _status,
        contentType: _contentType,
        sent: _started && !(stage?.nothingSent ?? false) ? _sent : 0,
        received: _received?.call() ?? 0,
        stage: stage,
        cause: cause,
        detail: detail,
        capture: (stage?.nothingSent ?? false) ? null : _capture,
      ),
    );
  }
}

/// `1.5 s`.
String _seconds(Duration d) {
  // not-a-limit: milliseconds in a tenth of a second
  final tenths = (d.inMilliseconds / 100).round();
  return tenths % 10 == 0
      ? '${tenths ~/ 10} s'
      : '${(tenths / 10).toStringAsFixed(1)} s';
}

/// Follows the explanation of a refused website that the user could allow
/// (allow-any-host design D12). It names the switch on the plugin's page.
const String allowAnyWebsiteHint =
    'To let the plugin contact it, turn on "Allow any website" on its page';

/// Which rule refused [address]: the cause and a sentence. The checks are the
/// client's own, asked again only to name the one that failed.
(String, String) explainRefusedAddress(
  String address,
  DomainAllowlist? allowlist,
) {
  if (address.length > fetchMaxUrlLength) {
    return (
      RequestCause.badAddress,
      'The address is longer than $fetchMaxUrlLength characters',
    );
  }
  final uri = Uri.tryParse(address);
  if (uri == null || address.contains(RegExp(r'[\\\s\x00-\x1F\x7F]'))) {
    return (RequestCause.badAddress, 'The address cannot be read');
  }
  if (uri.scheme != 'https') {
    return (
      SecureHttpFailure.insecureScheme.reason,
      'Only https addresses are allowed',
    );
  }
  if (uri.userInfo.isNotEmpty) {
    return (
      RequestCause.badAddress,
      'The address must not hold a user name or password',
    );
  }
  // not-a-limit: the HTTPS port
  if (uri.port != 443) {
    return (RequestCause.portNotAllowed, 'Only port 443 is allowed');
  }
  final host = normalizeHostName(uri.host);
  if (host == null) {
    return (
      RequestCause.badAddress,
      'The address does not hold the name of a website',
    );
  }
  if (allowlist != null && allowlist.allowsAnyHost) {
    return (
      RequestCause.badAddress,
      '$host is not the name of a public website',
    );
  }
  const missing = 'is missing from permissions.network';
  return (
    RequestCause.hostNotInManifest,
    allowlist != null && allowlist.withAnyHost().allowsHost(host)
        ? '$host $missing. $allowAnyWebsiteHint'
        : '$host $missing',
  );
}

// ---------------------------------------------------------------------------
// From a record to an entry. The store calls this at its flush.

/// [record] as a log entry with every secret hidden and every text bounded.
/// Whole texts are redacted first and cut afterwards, so a cut never leaves
/// the half of a secret that redaction would have known. [detailed] is
/// whether the detailed log is on now.
PluginLogEntry requestEntryOf(
  PluginRequestRecord record,
  DateTime time,
  SecretRedactor redactor, {
  required bool detailed,
}) {
  final file = record.purpose.isFile || _asksForFile(record);
  final signIn = record.purpose == RequestPurpose.signIn;
  final fields = <String, Object?>{
    'kind': requestEntryKind,
    'v': 1,
    'purpose': record.purpose.id,
    'method': _clean(record.method),
    'url': file
        ? _fileAddress(record.address)
        : signIn
        ? _pageAddress(record.address)
        : _address(record.address),
    if (file || signIn) 'params': ?_paramNames(record.address),
    'file': ?record.file,
    if (record.hop > 0) 'hop': record.hop,
    'status': ?record.status,
    if (record.contentType case final type?) 'contentType': _clean(type),
    'sent': record.sent,
    'received': record.received,
    'ms': ?record.elapsed?.inMilliseconds,
    'stage': ?record.stage?.id,
    'cause': ?record.cause,
    if (record.detail case final detail?) 'detail': _clean(detail),
    if (record.capture case final capture? when detailed)
      ...requestDetailFields(
        capture,
        pluginId: record.pluginId,
        address: record.address,
        signIn: signIn,
        fileCall: _fileCalls.contains(record.entryPoint),
        redactor: redactor,
        clean: _clean,
        shortLink: _shortLink,
      ),
  };
  final redacted = redactor.redact(
    PluginLogEntry(
      pluginId: record.pluginId,
      time: time,
      level: _levelOf(record),
      message: '',
      fields: fields,
      callId: record.callId,
      entryPoint: record.entryPoint,
      fromHost: true,
    ),
  );
  final bounded = _fitRequestFields(boundRequestFields(redacted.fields));
  return PluginLogEntry(
    pluginId: record.pluginId,
    time: time,
    level: redacted.level,
    message: requestMessageOf(bounded) ?? _withheld,
    fields: bounded,
    callId: record.callId,
    entryPoint: redacted.entryPoint,
    fromHost: true,
  );
}

const _withheld = 'A request, whose details would show a secret';

PluginLogLevel _levelOf(PluginRequestRecord r) {
  final stage = r.stage;
  if (stage != null && stage != RequestStage.cancelled) {
    return PluginLogLevel.error;
  }
  // not-a-limit: HTTP statuses that report an error (RFC 9110)
  return (r.status ?? 0) >= 400 ? PluginLogLevel.warn : PluginLogLevel.info;
}

/// The `kind` field of a request entry.
const String requestEntryKind = 'request';

/// Cuts the (already redacted) texts of a request entry to their limits.
Map<String, Object?>? boundRequestFields(Map<String, Object?>? fields) {
  if (fields == null) return null;
  return {
    for (final MapEntry(:key, :value) in recheckRequestDetail(fields).entries)
      key: value is String ? cutLogText(value, _limitOf(key)) : value,
  };
}

/// [fields] without the bodies, then without the headers, when they are too
/// large to be stored.
Map<String, Object?>? _fitRequestFields(Map<String, Object?>? fields) {
  if (fields == null || !fields.containsKey('requestHeaders')) return fields;
  bool fits(Map<String, Object?> f) =>
      jsonEncode(f).length <= maxRequestLogFieldsChars;
  if (fits(fields)) return fields;
  final less = withoutRequestBodies(fields, RequestBodyNote.tooLarge);
  if (fits(less)) return less;
  return less
    ..remove('requestHeaders')
    ..remove('responseHeaders');
}

int _limitOf(String field) => switch (field) {
  'url' => maxRequestLogAddressChars,
  'detail' || 'params' => maxRequestLogDetailChars,
  'requestBody' || 'responseBody' => maxRequestLogBodyChars,
  _ => maxRequestLogWordChars,
};

/// Whatever a plugin or server could use to break or reorder a line: control
/// characters, line separators, and invisible or direction-changing marks.
/// They are removed before redaction, so what is shown is what was checked.
final _unprintable = RegExp(
  '[\u0000-\u001F\u007F-\u009F\u00AD\u061C\u180E\u200B-\u200F\u2028-\u202E'
  '\u2060-\u206F\uFEFF\uFFF9-\uFFFB]',
);

String _clean(String text) {
  // Only refused texts are longer than any limit checked before; what is far
  // past every cut need not be looked at.
  final seen = text.length > fetchMaxUrlLength
      ? text.substring(0, fetchMaxUrlLength)
      : text;
  return seen.replaceAll(_unprintable, '');
}

/// An address as the plugin's author needs it: all of it, except that one too
/// long to be sent shows only its host (a cut could halve a secret in it).
String _address(String address) {
  if (address.length <= fetchMaxUrlLength) return _clean(address);
  final start = _clean(address);
  final path = start.indexOf(RegExp(r'[/?#]'), start.indexOf('://') + 3);
  final scheme = start.startsWith(RegExp(r'[A-Za-z][A-Za-z0-9+.\-]*://'));
  if (!scheme || path < 0) return '… (${address.length} characters)';
  final origin = start.substring(start.indexOf('://') + 3, path);
  // User info may hold a password.
  final host = origin.substring(origin.lastIndexOf('@') + 1);
  return '${start.substring(0, start.indexOf('://'))}://$host/… '
      '(${address.length} characters)';
}

/// The address of a sign-in without its query: that holds one-time codes and
/// states under names nobody can list.
String _pageAddress(String address) {
  final whole = _address(address);
  final query = whole.indexOf('?');
  return query < 0 ? whole : whole.substring(0, query);
}

/// Host and file extension of a file's address.
String _fileAddress(String address) {
  final uri = address.length > fetchMaxUrlLength ? null : Uri.tryParse(address);
  if (uri == null || uri.host.isEmpty) return '…';
  return '${_clean(uri.scheme)}://${_clean(uri.host)}/…${_extensionOf(uri)}';
}

/// [link] shortened to host and extension when it leads to a file whose
/// address is a key to it, or [always].
String _shortLink(String link, {required bool always}) {
  final uri = Uri.tryParse(link);
  if (uri == null) return '…';
  final extension = _extensionOf(uri);
  final file = extension.isNotEmpty && !_pageExtensions.contains(extension);
  return file || always ? _fileAddress(link) : link;
}

/// Endings of pages, data and pictures: such an address is shown whole.
const _pageExtensions = {
  '.gif', '.htm', '.html', '.jpeg', '.jpg', '.json', '.png', '.webp', //
  '.xhtml', '.xml',
};

/// Whether plugin code asks a file's own address while it looks for the link
/// to hand over: that address is already the link.
bool _asksForFile(PluginRequestRecord record) {
  if (!_fileCalls.contains(record.entryPoint)) return false;
  final uri = Uri.tryParse(record.address);
  final extension = uri == null ? '' : _extensionOf(uri);
  return extension.isNotEmpty && !_apiExtensions.contains(extension);
}

const _fileCalls = {'getDownload', 'getTextDownload'};
const _apiExtensions = {'.json', '.xml'};

String _extensionOf(Uri uri) {
  final List<String> segments;
  try {
    segments = uri.pathSegments;
  } on FormatException {
    return '';
  }
  final name = segments.isEmpty ? '' : segments.last;
  final extension = name.substring(name.lastIndexOf('.') + 1).toLowerCase();
  return name.contains('.') && _fileExtensions.contains(extension)
      ? '.$extension'
      : '';
}

/// The endings that are shown. A fixed list, because what follows the last
/// dot of a path may be anything, a key included.
const _fileExtensions = {
  'aac', 'ac3', 'aif', 'aiff', 'azw3', 'cue', 'docx', 'epub', 'fb2', //
  'flac', 'gif', 'gz', 'htm', 'html', 'jpeg', 'jpg', 'json', 'm3u', 'm3u8',
  'm4a', 'm4b', 'm4p', 'mka', 'mobi', 'mp3', 'mp4', 'mpga', 'oga', 'ogg',
  'opus', 'pdf', 'png', 'rar', 'rtf', 'srt', 'tar', 'txt', 'vtt', 'wav',
  'webm', 'webp', 'wma', 'xhtml', 'xml', 'zip',
};

/// The names of the query parameters, never a value. A parameter without `=`
/// is a value, and a name that could itself be a key is only counted.
String? _paramNames(String address) {
  final uri = address.length > fetchMaxUrlLength ? null : Uri.tryParse(address);
  if (uri == null || !uri.hasQuery) return null;
  final names = <String>{};
  var hidden = 0;
  for (final part in uri.query.split('&')) {
    if (part.isEmpty) continue;
    final eq = part.indexOf('=');
    final name = eq < 0 ? '' : part.substring(0, eq);
    if (names.length < maxRequestLogParamNames && _plainName(name)) {
      names.add(name);
    } else {
      hidden++;
    }
  }
  final shown = names.toList()..sort();
  return [...shown, if (hidden > 0) '$hidden not shown'].join(', ');
}

final _name = RegExp(r'^[A-Za-z][A-Za-z0-9_.\-]*$');

bool _plainName(String name) =>
    name.length <= maxRequestLogParamNameChars &&
    _name.hasMatch(name) &&
    RegExp('[0-9]').allMatches(name).length < requestLogParamNameDigits;

// ---------------------------------------------------------------------------
// Reading.

/// The one-line text of a request entry, made of its [fields] alone, so that
/// it can never show more than they do; null when they are not readable.
String? requestMessageOf(Map<String, Object?>? fields) {
  final info = fields == null ? null : PluginRequestInfo.fromFields(fields);
  if (info == null) return null;
  final out = StringBuffer();
  if (info.hop > 0) out.write('Redirect ${info.hop}: ');
  if (info.purpose != RequestPurpose.fetch) {
    out.write(switch (info.purpose) {
      RequestPurpose.signIn => 'Sign-in: ',
      RequestPurpose.cover => 'Cover: ',
      RequestPurpose.sample => 'Sample: ',
      RequestPurpose.download => switch (info.file) {
        final file? => 'Audiobook file $file: ',
        null => 'Audiobook file: ',
      },
      RequestPurpose.text => 'Text file: ',
      RequestPurpose.fetch => '',
    });
  }
  out.write('${info.method} ${info.url}');
  if (info.params case final names?) out.write(' (parameters: $names)');
  final status = info.status;
  final stage = info.stage;
  if (status != null || info.received > 0) {
    if (status != null) out.write(', status $status');
    out.write(', ${_grouped(info.received)} bytes');
    if (info.duration case final time?) out.write(', ${_seconds(time)}');
  } else if (stage != null && stage.nothingSent) {
    out.write(', nothing was sent');
  } else if (stage != null) {
    out.write(', no answer');
  }
  if (info.detail case final detail?) out.write('. $detail');
  if (info.count > 1) out.write(' (${info.count} times in a row)');
  return '$out';
}

/// `1,200`.
String _grouped(int n) =>
    '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

/// A request entry, read back. See the library comment for the fields.
final class PluginRequestInfo {
  const PluginRequestInfo._({
    required this.purpose,
    required this.method,
    required this.url,
    required this.params,
    required this.file,
    required this.hop,
    required this.status,
    required this.contentType,
    required this.sent,
    required this.received,
    required this.duration,
    required this.stage,
    required this.cause,
    required this.detail,
    required this.count,
    required this.until,
    required this.requestHeaders,
    required this.responseHeaders,
    required this.requestBody,
    required this.requestBodyNote,
    required this.responseBody,
    required this.responseBodyNote,
  });

  /// [entry] as a request, or null when it is something else: a message, or
  /// an entry whose fields redaction had to withhold.
  static PluginRequestInfo? of(StoredPluginLog entry) {
    if (!entry.isRequest) return null;
    final fields = entry.fields;
    return fields == null ? null : fromFields(fields);
  }

  /// The same from the `fields` alone.
  static PluginRequestInfo? fromFields(Map<String, Object?> f) {
    if (f['kind'] != requestEntryKind) return null;
    final purpose = _byId(RequestPurpose.values, (p) => p.id, f['purpose']);
    final method = f['method'];
    final url = f['url'];
    if (purpose == null || method is! String || url is! String) return null;
    int number(String key) => switch (f[key]) {
      final int n => n,
      _ => 0,
    };
    String? text(String key) => switch (f[key]) {
      final String s => s,
      _ => null,
    };
    return PluginRequestInfo._(
      purpose: purpose,
      method: method,
      url: url,
      params: text('params'),
      file: f['file'] is int ? number('file') : null,
      hop: number('hop'),
      status: f['status'] is int ? number('status') : null,
      contentType: text('contentType'),
      sent: number('sent'),
      received: number('received'),
      duration: f['ms'] is int ? Duration(milliseconds: number('ms')) : null,
      stage: _byId(RequestStage.values, (s) => s.id, f['stage']),
      cause: text('cause'),
      detail: text('detail'),
      count: f['count'] is int ? number('count') : 1,
      until: DateTime.tryParse(text('until') ?? ''),
      requestHeaders: _headersOf(f['requestHeaders']),
      responseHeaders: _headersOf(f['responseHeaders']),
      requestBody: text('requestBody'),
      requestBodyNote: text('requestBodyNote'),
      responseBody: text('responseBody'),
      responseBodyNote: text('responseBodyNote'),
    );
  }

  final RequestPurpose purpose;
  final String method;
  final String url;

  /// The names of the query parameters of a file, or null.
  final String? params;

  /// 0 for the address asked for, 1 and up for redirect targets.
  final int hop;

  /// The number of an audiobook file in its book, from 1.
  final int? file;
  final int? status;
  final String? contentType;
  final int sent;
  final int received;

  /// Null when the system fetched a file at a time of its own.
  final Duration? duration;

  /// Where it failed, or null.
  final RequestStage? stage;
  final String? cause;
  final String? detail;

  /// How many equal requests in a row this stands for.
  final int count;

  /// When the last of them ended, or null for one.
  final DateTime? until;

  /// The headers sent and got, or null when the entry is not a detailed one.
  final Map<String, List<String>>? requestHeaders;
  final Map<String, List<String>>? responseHeaders;

  /// The beginning of each text body, and [RequestBodyNote] when one that was
  /// sent or came is left out.
  final String? requestBody;
  final String? requestBodyNote;
  final String? responseBody;
  final String? responseBodyNote;

  /// Whether it holds anything of the detailed log, which may be personal.
  bool get isDetailed => requestHeaders != null || responseHeaders != null;

  /// Whether it belongs in a list of failed requests: it ended early, or the
  /// server answered with an error. A cancelled one did not fail.
  bool get failed =>
      stage != null && stage != RequestStage.cancelled ||
      // not-a-limit: HTTP statuses that report an error (RFC 9110)
      (status ?? 0) >= 400;
}

Map<String, List<String>>? _headersOf(Object? value) =>
    value is! Map<String, Object?>
    ? null
    : {
        for (final MapEntry(:key, :value) in value.entries)
          key: [
            if (value is List<Object?>)
              for (final v in value) '$v'
            else
              '$value',
          ],
      };

T? _byId<T>(List<T> values, String Function(T) id, Object? wanted) {
  for (final v in values) {
    if (id(v) == wanted) return v;
  }
  return null;
}

/// What two request entries must share to be folded into one: everything but
/// the duration (and the counters a folded entry already has). The call id
/// may differ, because a download that polls asks in a new call each time.
String requestFoldKey(PluginLogEntry entry) => jsonEncode([
  entry.level.name,
  entry.entryPoint,
  {
    for (final MapEntry(:key, :value)
        in (entry.fields ?? const <String, Object?>{}).entries)
      if (!const {'ms', 'count', 'until'}.contains(key)) key: value,
  },
]);

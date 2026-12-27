/// The detailed request log of a plugin: the switch, and what it adds to an
/// entry (log-plugin-requests design D4; plugin-sandbox spec, "Detailed
/// request log").
///
/// ## What is added
///
/// Only to entries of `host.fetch`, and only while the switch is on both when
/// the hop starts and when its entry is written:
///
/// | field              | value |
/// |--------------------|-------|
/// | `requestHeaders`   | name to value, as sent; a repeated header has a list |
/// | `responseHeaders`  | the same of the answer |
/// | `requestBody`      | the beginning of a text body, at most [maxRequestLogBodyChars] characters |
/// | `requestBodyNote`  | why there is no `requestBody` although one was sent: [RequestBodyNote] |
/// | `responseBody`     | the beginning of a text answer |
/// | `responseBodyNote` | why there is no `responseBody` although one came |
///
/// ## What is left out
///
/// Neither body is kept when the request is part of a sign-in, or when its
/// body holds a secret of the plugin or anything that looks like one. Of a
/// text, the beginning is taken with room to spare, links to files are
/// shortened to host and extension, secrets are hidden, and only then is it
/// cut: a cut never leaves half of a secret that redaction would have found.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import '../runtime/host_bridge.dart';
import 'redaction.dart';
import 'secret_registry.dart';

/// The switch of the detailed request log, per plugin. Off at first; turns
/// itself off [requestLogDetailDuration] after it was turned on. Stored as
/// the time it ends, in a setting that stays out of backups
/// ([requestLogDetailSettingPrefix]) and is deleted with the plugin's log.
final class RequestLogDetail {
  RequestLogDetail(this._settings, {this._clock = const SystemClock()});

  final SettingsStore _settings;
  final Clock _clock;
  final Map<String, DateTime> _until = {};
  final StreamController<String> _changes = StreamController<String>.broadcast(
    sync: true,
  );

  /// Reads the stored switches. Until then every one is off. Never throws.
  Future<void> load() async {
    try {
      final all = await _settings.readAll();
      for (final MapEntry(:key, :value) in all.entries) {
        if (!key.startsWith(requestLogDetailSettingPrefix)) continue;
        final pluginId = key.substring(requestLogDetailSettingPrefix.length);
        final until = DateTime.tryParse(value);
        // One turned on while this was reading is newer.
        if (until != null) _until.putIfAbsent(pluginId, () => until);
        if (this.until(pluginId) == null) await turnOff(pluginId);
      }
    } on Object {
      // Off is the safe answer.
    }
  }

  /// Whether the entries of [pluginId] are detailed now.
  bool isOn(String pluginId) => until(pluginId) != null;

  /// When the detailed log of [pluginId] ends, or null when it is off. An end
  /// further away than a new one would be (the device's clock was set back)
  /// counts as off, so it never lasts longer than it should.
  DateTime? until(String pluginId) {
    final until = _until[pluginId];
    if (until == null) return null;
    final now = _clock.now();
    return now.isBefore(until) &&
            !until.isAfter(now.add(requestLogDetailDuration))
        ? until
        : null;
  }

  /// Turns it on for the next [requestLogDetailDuration].
  Future<void> turnOn(String pluginId) async {
    final until = _clock.now().toUtc().add(requestLogDetailDuration);
    await _settings.setString(
      '$requestLogDetailSettingPrefix$pluginId',
      until.toIso8601String(),
    );
    _until[pluginId] = until;
    _changed(pluginId);
  }

  /// Turns it off. It is off at once, even when storing that fails.
  Future<void> turnOff(String pluginId) async {
    _until.remove(pluginId);
    _changed(pluginId);
    await _settings.remove('$requestLogDetailSettingPrefix$pluginId');
  }

  /// [until] now, and again whenever it changes, its end by itself included.
  Stream<DateTime?> watch(String pluginId) {
    late final StreamController<DateTime?> controller;
    StreamSubscription<String>? changes;
    Timer? end;
    void emit() {
      if (controller.isClosed) return;
      end?.cancel();
      final until = this.until(pluginId);
      end = until == null
          ? null
          : _clock.schedule(until.difference(_clock.now()), emit);
      controller.add(until);
    }

    controller = StreamController<DateTime?>(
      onListen: () {
        changes = _changes.stream.listen(
          (id) {
            if (id == pluginId) emit();
          },
          onDone: () {
            end?.cancel();
            unawaited(controller.close());
          },
        );
        emit();
      },
      onCancel: () async {
        end?.cancel();
        await changes?.cancel();
      },
    );
    return controller.stream;
  }

  void _changed(String pluginId) {
    if (!_changes.isClosed) _changes.add(pluginId);
  }

  /// Ends every [watch].
  Future<void> dispose() => _changes.close();
}

/// Why a body that was sent or came is not in a detailed entry.
abstract final class RequestBodyNote {
  /// The request is part of a sign-in.
  static const signIn = 'sign-in';

  /// The request's body holds a secret of the plugin, or either body holds
  /// one in a way that cannot be hidden.
  static const secret = 'secret';

  /// Not text.
  static const binary = 'binary';

  /// Too large to be checked for secrets as a whole.
  static const tooLarge = 'too-large';
}

/// What a trace keeps of one hop for a detailed entry: references to what
/// was sent and got, and a copy of the beginning of the answer. In memory
/// until the next flush, never stored as it is.
final class RequestCapture {
  RequestCapture({required this.requestHeaders, required this.requestBody});

  final Map<String, String> requestHeaders;
  final List<int>? requestBody;
  Map<String, List<String>>? responseHeaders;
  Uint8List? responseBody;
  bool _responseCut = false;

  /// Keeps the beginning of the answer's body.
  void keepResponse(Uint8List bytes) {
    final length = min(bytes.length, requestLogBodyWindowBytes);
    _responseCut = length < bytes.length;
    responseBody = Uint8List.fromList(Uint8List.sublistView(bytes, 0, length));
  }
}

/// The detail fields of [capture], with every secret hidden and every text
/// cut. [address] is the hop's address, [signIn] whether the request belongs
/// to a sign-in, [fileCall] whether plugin code is looking for a file's link
/// (then every link is one). [clean] removes what could break a line,
/// [shortLink] shortens the address of a file.
Map<String, Object?> requestDetailFields(
  RequestCapture capture, {
  required String pluginId,
  required String address,
  required bool signIn,
  required bool fileCall,
  required SecretRedactor redactor,
  required String Function(String) clean,
  required String Function(String link, {required bool always}) shortLink,
}) {
  final matcher = redactor.secrets.matcherFor(pluginId);
  String links(String text) =>
      _shortenLinks(text, always: fileCall, shortLink: shortLink);
  Map<String, Object?> headers(Map<String, List<String>> given) => _headers(
    given,
    pluginId: pluginId,
    redactor: redactor,
    matcher: matcher,
    tidy: (v) => links(clean(v)),
  );

  final sent = capture.requestBody;
  final got = capture.responseBody;
  final answer = got == null || got.isEmpty
      ? null
      : _decode(
          got,
          capture.responseHeaders?['content-type']?.join(', '),
          cut: capture._responseCut,
        );
  final asked = sent == null || sent.isEmpty
      ? null
      : _askedBody(
          sent,
          _headerOf(capture.requestHeaders, 'content-type'),
          pluginId: pluginId,
          redactor: redactor,
          matcher: matcher,
        );

  String? why;
  if (signIn ||
      _signInWords.hasMatch(address) ||
      _signInWords.hasMatch(asked?.text ?? '') ||
      _signInWords.hasMatch(answer ?? '')) {
    why = RequestBodyNote.signIn;
  } else if (asked?.note == RequestBodyNote.secret ||
      asked?.note == RequestBodyNote.tooLarge) {
    // The answer may repeat what must not be shown.
    why = asked!.note;
  }

  final out = <String, Object?>{
    'requestHeaders': headers({
      for (final MapEntry(:key, :value) in capture.requestHeaders.entries)
        key: [value],
    }),
    if (capture.responseHeaders case final given?)
      'responseHeaders': headers(given),
  };
  if (asked != null) {
    final note = why ?? asked.note;
    if (note == null) {
      out['requestBody'] = _cutBody(links(_plain(asked.text!)));
    } else {
      out['requestBodyNote'] = note;
    }
  }
  if (got != null && got.isNotEmpty) {
    String? note = why;
    String? text;
    if (note == null && answer == null) note = RequestBodyNote.binary;
    if (note == null) {
      text = redactor.redactText(pluginId, links(_window(_plain(answer!))));
      if (_hidesSecret(text, matcher)) note = RequestBodyNote.secret;
    }
    if (note == null) {
      out['responseBody'] = _cutBody(text!);
    } else {
      out['responseBodyNote'] = note;
    }
  }
  return out;
}

/// Applies the rules again to a stored detailed entry whose fields have just
/// been redacted with the secrets known now: one learned since may be in the
/// request's body, and then no body is shown.
Map<String, Object?> recheckRequestDetail(Map<String, Object?> fields) {
  final sent = fields['requestBody'];
  if (sent is! String || !sent.contains(redactionMarker)) return fields;
  return withoutRequestBodies(fields, RequestBodyNote.secret);
}

/// [fields] with [note] in the place of each body.
Map<String, Object?> withoutRequestBodies(
  Map<String, Object?> fields,
  String note,
) => {
  for (final MapEntry(:key, :value) in fields.entries)
    if (key == 'requestBody' || key == 'responseBody')
      '${key}Note': note
    else
      key: value,
};

/// Words that only occur where a sign-in code, a password or a renewal is
/// exchanged for access.
final _signInWords = RegExp(
  r'grant_?type|code_?verifier|client_?(secret|assertion)|'
  r'(access|refresh|id|auth)_?token|passw(or)?d',
  caseSensitive: false,
);

/// The request's body, checked as a whole.
({String? text, String? note}) _askedBody(
  List<int> bytes,
  String? contentType, {
  required String pluginId,
  required SecretRedactor redactor,
  required SecretMatcher matcher,
}) {
  if (bytes.length > maxRequestLogRequestBodyBytes) {
    return (text: null, note: RequestBodyNote.tooLarge);
  }
  final text = _decode(bytes, contentType, cut: false);
  // Bytes that are no text may still hold a secret as it is.
  final seen = text ?? latin1.decode(bytes);
  final plain = _plain(seen);
  if (redactor.redactText(pluginId, plain) != normaliseUtf16(plain) ||
      _hidesSecret(plain, matcher)) {
    return (text: null, note: RequestBodyNote.secret);
  }
  return text == null
      ? (text: null, note: RequestBodyNote.binary)
      : (text: text, note: null);
}

/// Whether [text] holds a secret once its white space is gone: one broken
/// over lines, as base64 often is.
bool _hidesSecret(String text, SecretMatcher matcher) =>
    _matches(text.replaceAll(RegExp(r'\s+'), ''), matcher);

bool _matches(String text, SecretMatcher matcher) {
  if (matcher.isEmpty) return false;
  try {
    return matcher.hasMatch(
      text,
      RedactionWork(redactionWorkPerChar * (text.length + 1)),
    );
  } on RedactionBudgetExceeded {
    return true;
  }
}

/// [bytes] as text, or null when they are not. A character halved by the
/// [cut] at the end is dropped.
String? _decode(List<int> bytes, String? contentType, {required bool cut}) {
  final type = (contentType ?? '').toLowerCase();
  if (type.isNotEmpty && !_textTypes.hasMatch(type)) return null;
  final charset = RegExp(r'charset\s*=\s*"?([^";\s,]+)').firstMatch(type)?[1];
  final String text;
  switch (charset) {
    case null || 'utf-8' || 'utf8' || 'us-ascii' || 'ascii':
      final decoded = utf8.decode(bytes, allowMalformed: true);
      text = cut ? decoded.replaceFirst(RegExp('\uFFFD+\$'), '') : decoded;
      if (text.contains('\uFFFD')) return null;
    case 'iso-8859-1' || 'latin1':
      text = latin1.decode(bytes);
    default:
      return null;
  }
  return text.contains('\u0000') ? null : text;
}

final _textTypes = RegExp(
  r'^\s*(text/|application/([a-z0-9.+-]*[+.-])?'
  r'(json|xml|javascript|x-www-form-urlencoded|x-ndjson|yaml|graphql)\b)',
);

/// Control characters and invisible marks, but for line breaks and tabs.
final _unprintable = RegExp(
  '[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F-\u009F\u00AD\u061C\u180E'
  '\u200B-\u200F\u2028-\u202E\u2060-\u206F\uFEFF\uFFF9-\uFFFB]',
);

String _plain(String text) => text.replaceAll(_unprintable, '');

/// The beginning of [text] that is redacted: longer than what is shown, and
/// ending before the word, link or key that its end would cut in two.
String _window(String text) {
  if (text.length <= requestLogBodyWindowChars) return text;
  final start = text.substring(0, requestLogBodyWindowChars);
  return start.replaceFirst(RegExp(r'''[^\s"'<>]*$'''), '');
}

String _cutBody(String text) {
  if (text.length <= maxRequestLogBodyChars) return text;
  var end = maxRequestLogBodyChars - 1;
  // Not between the halves of one character.
  final unit = text.codeUnitAt(end - 1);
  if (unit >= 0xD800 && unit <= 0xDBFF) end--;
  return '${text.substring(0, end)}…';
}

/// A link in text, also with the escaped slashes of JSON, and one that is
/// itself percent-encoded.
final _link = RegExp(
  r'''https?:(?:\\?/){2}(?:\\/|[^\s"'<>\\])+|https?%3A%2F%2F[^\s"'<>&\\]+''',
  caseSensitive: false,
);

String _shortenLinks(
  String text, {
  required bool always,
  required String Function(String link, {required bool always}) shortLink,
}) => text.replaceAllMapped(_link, (m) {
  final link = m[0]!;
  var plain = link.replaceAll(r'\/', '/');
  if (!plain.contains('://')) {
    try {
      plain = Uri.decodeComponent(plain);
    } on Object {
      return '…';
    }
  }
  final short = shortLink(plain, always: always);
  return short == plain ? link : short;
});

String? _headerOf(Map<String, String> headers, String name) {
  for (final MapEntry(:key, :value) in headers.entries) {
    if (key.toLowerCase() == name) return value;
  }
  return null;
}

/// Parts of a header's name that say its value lets somebody in. Wider than
/// the names of [isSensitiveName], because headers are often made up.
final _secretHeader = RegExp(
  'auth|token|key|secret|session|sid|sig|cred|pass|cookie|jwt|otp',
);

/// Headers that carry an ordinary value although [_secretHeader] finds their
/// name, and those that the redactor rewrites better by itself: it keeps the
/// scheme of one and the names of cookies.
const _knownHeaders = {
  'authorization',
  'proxy-authorization',
  'cookie',
  'set-cookie',
  'www-authenticate',
  'cache-key',
  'x-cache-key',
};

Map<String, Object?> _headers(
  Map<String, List<String>> given, {
  required String pluginId,
  required SecretRedactor redactor,
  required SecretMatcher matcher,
  required String Function(String) tidy,
}) {
  final names = <String>[];
  final values = <List<String>>[];
  for (final MapEntry(:key, :value) in given.entries) {
    if (names.length == maxRequestLogHeaders) break;
    names.add(key);
    values.add([for (final v in value) tidy(v)]);
  }
  final out = <String, Object?>{};
  for (var i = 0; i < names.length; i++) {
    final lower = names[i].toLowerCase();
    if (_secretHeader.hasMatch(lower) && !_knownHeaders.contains(lower)) {
      values[i] = [for (final _ in values[i]) redactionMarker];
      continue;
    }
    final redacted = redactor.redact(
      PluginLogEntry(
        pluginId: pluginId,
        time: DateTime.fromMicrosecondsSinceEpoch(0),
        level: PluginLogLevel.info,
        message: '',
        fields: {names[i]: values[i]},
      ),
    );
    final value = redacted.fields?.values.first;
    values[i] = value is List<Object?>
        ? [for (final v in value) v is String ? v : redactionMarker]
        : [redactionMarker];
  }
  _hideSplit(values, matcher);
  for (var i = 0; i < names.length; i++) {
    final name = _cutHeader(
      redactor.redactText(pluginId, tidy(names[i])),
      maxRequestLogWordChars,
    );
    final cut = [
      for (final v in values[i].take(maxRequestLogHeaders))
        _cutHeader(v, maxRequestLogDetailChars),
    ];
    out[name] = cut.length == 1 ? cut.single : cut;
  }
  if (given.length > names.length) {
    out['…'] = '${given.length - names.length} more';
  }
  return out;
}

String _cutHeader(String text, int max) => text.length <= max
    ? text
    : '${normaliseUtf16(text.substring(0, max - 1))}…';

/// Hides every value that holds a part of a secret split over several
/// headers in a row.
void _hideSplit(List<List<String>> values, SecretMatcher matcher) {
  if (matcher.isEmpty) return;
  final joined = StringBuffer();
  final starts = <(int start, int header, int value)>[];
  for (var h = 0; h < values.length; h++) {
    for (var v = 0; v < values[h].length; v++) {
      starts.add((joined.length, h, v));
      joined.write(values[h][v]);
    }
  }
  final text = '$joined';
  final spans = <int>[];
  try {
    matcher.collect(
      text,
      spans,
      RedactionWork(redactionWorkPerChar * (text.length + 1)),
    );
  } on RedactionBudgetExceeded {
    spans
      ..clear()
      ..addAll([0, text.length]);
  }
  for (var i = 0; i < starts.length; i++) {
    final (start, h, v) = starts[i];
    final end = start + values[h][v].length;
    for (var s = 0; s + 1 < spans.length; s += 2) {
      if (spans[s] < end && spans[s + 1] > start) {
        values[h][v] = redactionMarker;
        break;
      }
    }
  }
}

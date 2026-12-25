/// The error taxonomy on the host side (task 3.2 of add-plugin-runtime;
/// plugin-host-api spec, "Error taxonomy"): the one place where what a
/// plugin threw becomes a typed result for the host's callers.
///
/// Rules ([normalizePluginFailure]):
///
/// - Only a genuine `host.PluginError` counts as a deliberate error. The
///   shim recognises one by a class only it can create and reads its fields
///   from a record fixed when the instance was made, never from properties,
///   so no plugin code runs while it is read and later tampering with
///   `Error`, prototypes, `Symbol.hasInstance` or accessors changes nothing.
///   Strings, numbers, plain objects shaped like an error, Errors with their
///   own `code`, proxies, and objects made from `PluginError.prototype` are
///   not PluginErrors.
/// - A PluginError with code `auth-required`, `not-entitled`,
///   `rate-limited` or `network` becomes the matching [PluginReportedError]
///   (not a fault: it never counts toward suspension).
/// - Everything else stays a [PluginFault] with reason `exception`: any
///   other thrown value, an unknown code, and `plugin-fault` itself (a
///   plugin may throw it; it is a fault like an uncaught exception). Its
///   `message` stays the shim's bounded diagnostic text for the log.
/// - Fields are validated and bounded: the message becomes plain text of at
///   most [maxPluginErrorMessageChars] characters ([plainPluginText]); the
///   reason is kept only when it belongs to the spec's vocabulary for that
///   code if the plugin made the error ([pluginReasonVocabulary]), or is a
///   well-formed reason if the host made it (a host call's rejection the
///   plugin rethrew); `retryAfterSeconds` only on `rate-limited`, as a whole
///   number of seconds in 0..[maxPluginRetryAfterSeconds] (rounded up,
///   clamped above; negative or non-finite values are dropped); every other
///   property of the thrown value was never read.
/// - Secrets are hidden (PLG-421): given a `redact` function (the runtime
///   passes its plugin's `SecretRegistry` and the log pattern rules), every
///   plugin-supplied text of the outcome is redacted BEFORE it is bounded and
///   checked again after ([redactBounded]), so a secret cannot survive by
///   being cut in half: the reported error's message, and a fault's
///   `message` and every text of its [PluginThrown] (`name`, `message`,
///   `code`, `reason`; [redactPluginFault]). The `code` and `reason` that
///   pick the outcome are read before redaction: they only ever select a
///   word of the closed vocabulary.
library;

import '../logging/secret_registry.dart' show redactionMarker;
import '../policy.dart';
import '../runtime/runtime_errors.dart';

/// Hides secrets in one plugin-supplied text (for one plugin): the runtime
/// uses `SecretRedactor.redactText` with its plugin id. Must never throw.
typedef PluginTextRedaction = String Function(String text);

/// Reasons a plugin may give with each code in a PluginError it creates:
/// the reasons the spec names for plugin-thrown errors (`not-entitled`
/// reason `not-found`; `auth-required` reason `cancelled`). Other reasons
/// in the spec (`domain-not-allowed`, `offline`, `storage-quota`, ...) are
/// the host's: a plugin claiming one has it dropped, while the same reason
/// on a host-made error the plugin rethrew is kept.
const Map<String, Set<String>> pluginReasonVocabulary = {
  'auth-required': {'cancelled'},
  'not-entitled': {'not-found'},
  'rate-limited': {},
  'network': {},
};

final _hostReason = RegExp(r'^[a-z][a-z0-9-]{0,63}$');

/// What a call that failed with [fault] reports to the host's callers: a
/// [PluginReportedError] for a genuine `host.PluginError` with a non-fault
/// code, otherwise [fault] itself (a `plugin-fault`). See the library
/// comment for the rules.
///
/// With [redact], every plugin-supplied text of the outcome is redacted (see
/// the library comment); without it, [fault] itself is returned when it
/// stays a fault.
PluginRuntimeException normalizePluginFailure(
  PluginFault fault, {
  PluginTextRedaction? redact,
}) {
  PluginFault asFault() =>
      redact == null ? fault : redactPluginFault(fault, redact);
  if (fault.reason != PluginFaultReason.exception) return asFault();
  final thrown = fault.thrown;
  final origin = thrown?.origin;
  if (thrown == null || origin == null) return asFault();
  final code = thrown.code;
  if (code == null || !pluginReasonVocabulary.containsKey(code)) {
    return asFault();
  }
  final message = redact == null
      ? plainPluginText(thrown.message)
      : redactBounded(thrown.message, redact, plainPluginText);
  final reason = _reason(code, thrown.reason, origin);
  final entryPoint = fault.entryPoint;
  return switch (code) {
    'auth-required' => PluginAuthRequired(
      message: message,
      origin: origin,
      reason: reason,
      entryPoint: entryPoint,
    ),
    'not-entitled' => PluginNotEntitled(
      message: message,
      origin: origin,
      reason: reason,
      entryPoint: entryPoint,
    ),
    'rate-limited' => PluginReportedRateLimit(
      message: message,
      origin: origin,
      reason: reason,
      entryPoint: entryPoint,
      retryAfterSeconds: retryAfterSecondsOf(thrown.retryAfterSeconds),
      // Raw and unvalidated: the gateway applies design D15's rules.
      preparing: origin == PluginErrorOrigin.plugin ? thrown.preparing : null,
    ),
    _ => PluginNetworkError(
      message: message,
      origin: origin,
      reason: reason,
      entryPoint: entryPoint,
    ),
  };
}

/// [fault] with every plugin-supplied text passed through [redact] before
/// it is bounded again: `message` (at most [maxWorkerErrorChars]) and the
/// [PluginThrown] `name` ([maxPluginErrorNameChars]), `message`
/// ([maxWorkerErrorChars]), `code` and `reason` ([maxPluginErrorCodeChars]).
/// Reason, entry point, origin and `retryAfterSeconds` are kept.
PluginFault redactPluginFault(PluginFault fault, PluginTextRedaction redact) {
  String hide(String text, int max) =>
      redactBounded(text, redact, (t) => _prefix(t, max));
  String? hideOrNull(String? text, int max) =>
      text == null ? null : hide(text, max);
  final thrown = fault.thrown;
  return PluginFault(
    fault.reason,
    entryPoint: fault.entryPoint,
    message: hide(fault.message, maxWorkerErrorChars),
    thrown: thrown == null
        ? null
        : PluginThrown(
            name: hide(thrown.name, maxPluginErrorNameChars),
            message: hide(thrown.message, maxWorkerErrorChars),
            code: hideOrNull(thrown.code, maxPluginErrorCodeChars),
            reason: hideOrNull(thrown.reason, maxPluginErrorCodeChars),
            retryAfterSeconds: thrown.retryAfterSeconds,
            origin: thrown.origin,
          ),
  );
}

/// [text] passed through [redact] first and then through [bound] (which
/// cuts or reshapes it), redacted again until a pass changes nothing (at
/// most [maxRedactionPasses] times, otherwise the result is
/// [redactionMarker]). Redacting first means a secret is hidden whole
/// before any cut, so no part of it survives at the cut; redacting again
/// catches a secret that bounding formed (control characters turned into
/// spaces) and keeps a marker that made the text longer within [bound].
/// [bound] must keep [redactionMarker] as it is.
String redactBounded(
  String text,
  PluginTextRedaction redact,
  String Function(String text) bound,
) {
  var t = bound(redact(text));
  for (var pass = 0; pass < maxRedactionPasses; pass++) {
    final again = redact(t);
    if (again == t) return t;
    t = bound(again);
  }
  return redactionMarker;
}

/// At most [max] UTF-16 code units of [s], never ending inside a surrogate
/// pair (the worker's cut: no ellipsis).
String _prefix(String s, int max) {
  if (s.length <= max) return s;
  var n = max;
  final last = s.codeUnitAt(n - 1);
  if (last >= 0xD800 && last <= 0xDBFF) n--;
  return s.substring(0, n);
}

String? _reason(String code, String? reason, PluginErrorOrigin origin) {
  if (reason == null) return null;
  return switch (origin) {
    PluginErrorOrigin.plugin =>
      pluginReasonVocabulary[code]!.contains(reason) ? reason : null,
    PluginErrorOrigin.host => _hostReason.hasMatch(reason) ? reason : null,
  };
}

/// [seconds] as the delay a `rate-limited` error asks for: null when absent,
/// negative or not finite; otherwise rounded up to whole seconds and
/// clamped to [maxPluginRetryAfterSeconds].
int? retryAfterSecondsOf(num? seconds) {
  if (seconds == null || !seconds.isFinite || seconds < 0) return null;
  if (seconds >= maxPluginRetryAfterSeconds) return maxPluginRetryAfterSeconds;
  return seconds.ceil();
}

/// [text] as plain, single-line text of at most [max] UTF-16 code units:
/// control characters (C0, DEL, C1), line and paragraph separators and
/// bidirectional controls are replaced by spaces, a lone surrogate by
/// U+FFFD, and a longer text is cut (never inside a surrogate pair) and
/// ends in an ellipsis.
String plainPluginText(String text, {int max = maxPluginErrorMessageChars}) {
  final out = StringBuffer();
  var n = 0;
  final units = text.codeUnits;
  for (var i = 0; i < units.length; i++) {
    var c = units[i];
    var width = 1;
    if (c >= 0xD800 && c <= 0xDBFF) {
      if (i + 1 < units.length &&
          units[i + 1] >= 0xDC00 &&
          units[i + 1] <= 0xDFFF) {
        width = 2;
      } else {
        c = 0xFFFD;
      }
    } else if (c >= 0xDC00 && c <= 0xDFFF) {
      c = 0xFFFD;
    } else if (_isControl(c)) {
      c = 0x20;
    }
    if (n + width > max) {
      return _ellipsis(out.toString(), max);
    }
    if (width == 2) {
      out
        ..writeCharCode(units[i])
        ..writeCharCode(units[i + 1]);
      i++;
    } else {
      out.writeCharCode(c);
    }
    n += width;
  }
  return out.toString();
}

/// [kept] (already at most [max] units) cut so that an ellipsis fits.
String _ellipsis(String kept, int max) {
  var end = kept.length < max - 1 ? kept.length : max - 1;
  if (end > 0) {
    final last = kept.codeUnitAt(end - 1);
    if (last >= 0xD800 && last <= 0xDBFF) end--;
  }
  return '${kept.substring(0, end)}…';
}

bool _isControl(int c) =>
    c < 0x20 ||
    (c >= 0x7F && c <= 0x9F) ||
    c == 0x2028 ||
    c == 0x2029 ||
    c == 0x200E ||
    c == 0x200F ||
    c == 0x061C ||
    (c >= 0x202A && c <= 0x202E) ||
    (c >= 0x2066 && c <= 0x2069);

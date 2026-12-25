/// The host's rules for the `preparing` detail of a still-preparing
/// `getDownload` answer (host API 1.2; add-librivox-debrid design D15,
/// plugin-host-api spec "Preparing detail of a download answer").
///
/// Everything in the detail is hostile plugin output. Each member is kept
/// only when it passes its rule and is otherwise dropped, silently: a
/// dropped member is not an error, not a fault and not a suspension strike.
///
/// - `provider`: trimmed, then kept only when it is 1 to
///   [maxPreparingProviderChars] UTF-16 code units, one line with no C0 or
///   C1 control character, no line or paragraph separator, no bidi mark,
///   embedding, override or isolate, no zero-width character or BOM and no
///   lone surrogate ([isSafePreparingProvider]); unchanged by the plugin's
///   secret redaction (a label the redactor would alter is dropped, never
///   shown as `[redacted]`); and equal, character for character, to the
///   `label` of an option of one of the plugin's own `enum` settings in its
///   verified manifest ([GatewayPlugin.enumOptionLabels]).
/// - `progress`: kept only when a finite number with 0 <= p <= 1 (NaN,
///   infinities, negatives, values above 1 and non-numbers are unknown:
///   dropped, never clamped).
/// - `stage`: kept only when one of [PreparingStage]'s words.
/// - Unknown members are ignored. A plugin declaring an API below 1.2 gets
///   nothing kept.
///
/// Which answers may carry a detail at all (only `getDownload`, only code
/// `rate-limited` with a retry time) is decided by the gateway before it
/// calls [keepPreparingDetail].
library;

import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import 'gateway_plugins.dart';

/// The first host API minor whose plugins may send a `preparing` detail.
const preparingDetailSince = ApiVersion(1, 2);

/// What the host keeps of [raw] (the plugin's `preparing` option, as the
/// shim recorded it) for [plugin], or null when nothing passes. [redact] is
/// the plugin's secret redaction (`SecretRedactor.redactText` with its
/// plugin id); it must not throw. See the library comment for the rules.
PreparingDetail? keepPreparingDetail(
  Map<String, Object?>? raw, {
  required GatewayPlugin plugin,
  required String Function(String text) redact,
}) {
  if (raw == null) return null;
  if (plugin.apiVersion.major != preparingDetailSince.major ||
      plugin.apiVersion.compareTo(preparingDetailSince) < 0) {
    return null;
  }
  final detail = PreparingDetail(
    provider: _provider(raw['provider'], plugin, redact),
    progress: _progress(raw['progress']),
    stage: PreparingStage.fromWireName(raw['stage']),
  );
  return detail.isEmpty ? null : detail;
}

String? _provider(
  Object? value,
  GatewayPlugin plugin,
  String Function(String text) redact,
) {
  if (value is! String) return null;
  final label = value.trim();
  if (!isSafePreparingProvider(label)) return null;
  // The label is never shown as `[redacted]`: any change means drop.
  if (redact(label) != label) return null;
  return plugin.enumOptionLabels.contains(label) ? label : null;
}

double? _progress(Object? value) {
  if (value is! num || !value.isFinite) return null;
  if (value < 0 || value > 1) return null;
  return value.toDouble();
}

/// Whether [label] (already trimmed) has an allowed length and no character
/// that could break a host sentence's layout or reading order: see the
/// library comment.
bool isSafePreparingProvider(String label) {
  if (label.isEmpty || label.length > maxPreparingProviderChars) return false;
  final units = label.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    if (c >= 0xD800 && c <= 0xDBFF) {
      // A high surrogate must be followed by a low one.
      if (i + 1 >= units.length ||
          units[i + 1] < 0xDC00 ||
          units[i + 1] > 0xDFFF) {
        return false;
      }
      i++;
      continue;
    }
    if (c >= 0xDC00 && c <= 0xDFFF) return false;
    if (_forbidden(c)) return false;
  }
  return true;
}

bool _forbidden(int c) =>
    // C0 controls, DEL and C1 controls (NEL included).
    c < 0x20 ||
    (c >= 0x7F && c <= 0x9F) ||
    // Line and paragraph separators.
    c == 0x2028 ||
    c == 0x2029 ||
    // Bidi embeddings and overrides, isolates, and the bidi marks.
    (c >= 0x202A && c <= 0x202E) ||
    (c >= 0x2066 && c <= 0x2069) ||
    c == 0x200E ||
    c == 0x200F ||
    c == 0x061C ||
    // Zero-width characters, the word joiner, the Mongolian vowel
    // separator and the BOM.
    (c >= 0x200B && c <= 0x200D) ||
    c == 0x2060 ||
    c == 0x180E ||
    c == 0xFEFF;

/// The ONE place an `acquire` answer becomes a host outcome (task SRD-206;
/// book-acquisition spec, "Entitlement and credit outcomes" and "Uncertain
/// outcome after confirmation"; design D7).
///
/// | answer | outcome | audit |
/// | --- | --- | --- |
/// | accepted `owned` | [AcquireOutcomeKind.owned]: verify with `getDownload` | completed, or unverified |
/// | accepted `pending` | [AcquireOutcomeKind.pending] | stays pending |
/// | `not-entitled` `already-owned` | [AcquireOutcomeKind.alreadyOwned]: verify, no spend | failed `not-entitled`, or unverified |
/// | `not-entitled` `insufficient-credits` | [AcquireOutcomeKind.insufficientCredits] | failed `not-entitled` |
/// | `not-entitled` `not-found` | [AcquireOutcomeKind.notFound] | failed `not-entitled` |
/// | `not-entitled`, other or no reason | [AcquireOutcomeKind.notEntitled] (plain reason text, 200 characters) | failed `not-entitled` |
/// | `auth-required` | [AcquireOutcomeKind.signInRequired] | failed `auth-required` |
/// | `rate-limited` | [AcquireOutcomeKind.rateLimited] | failed `rate-limited` |
/// | not sent: the plugin or its account changed | [AcquireOutcomeKind.pluginChanged]: read again, ask again | failed `confirmation-refused` |
/// | not sent | [AcquireOutcomeKind.notSent] (never uncertain) | failed with the code |
/// | no answer after sending | [AcquireOutcomeKind.uncertain] | unknown |
///
/// A rejection with a code outside the clean ones (the adapter should never
/// send one) is taken as uncertain: when in doubt the host assumes the
/// spend may have happened, so it never invites a blind second spend.
library;

import 'acquisition_ports.dart';

/// Longest plugin reason text shown beside the generic refusal.
const int maxShownReasonChars = 200;

/// What the host does after an `acquire` answer.
enum AcquireOutcomeKind {
  owned,
  pending,
  alreadyOwned,
  insufficientCredits,
  notFound,
  notEntitled,
  signInRequired,
  rateLimited,
  pluginChanged,
  notSent,
  uncertain,
}

/// One mapped `acquire` answer.
final class AcquireOutcome {
  const AcquireOutcome(
    this.kind, {
    this.auditCode,
    this.auditMessage,
    this.detail,
    this.retryAfterSeconds,
  });

  final AcquireOutcomeKind kind;

  /// How long a store or plugin asked to wait ([AcquireOutcomeKind.rateLimited],
  /// or a balance read that was told to wait before a spend). Untrusted.
  final int? retryAfterSeconds;

  /// The error code recorded on the attempt (no secrets: a taxonomy word).
  final String? auditCode;

  /// The short reason recorded on the attempt; the audit store redacts it.
  final String? auditMessage;

  /// For [AcquireOutcomeKind.notEntitled]: the plugin's reason as plain text
  /// of at most [maxShownReasonChars] characters, shown attributed beside the
  /// host's own sentence; null when the plugin gave none.
  final String? detail;

  /// True when ownership must be verified with `getDownload` next.
  bool get needsVerification =>
      kind == AcquireOutcomeKind.owned ||
      kind == AcquireOutcomeKind.alreadyOwned;
}

/// Maps [answer]; see the library comment for the table.
AcquireOutcome mapAcquireAnswer(AcquireAnswer answer) => switch (answer) {
  AcquireAccepted(pending: false) => const AcquireOutcome(
    AcquireOutcomeKind.owned,
  ),
  AcquireAccepted(pending: true) => const AcquireOutcome(
    AcquireOutcomeKind.pending,
  ),
  AcquireRejected(
    :final code,
    :final reason,
    :final message,
    :final retryAfterSeconds,
  ) =>
    _rejected(code, reason, message, retryAfterSeconds),
  AcquireNotSent(:final code, :final reason, :final retryAfterSeconds) =>
    AcquireOutcome(
      code == 'confirmation-refused' &&
              PluginGenerationCause.values.any((c) => c.wireName == reason)
          ? AcquireOutcomeKind.pluginChanged
          : AcquireOutcomeKind.notSent,
      auditCode: code,
      auditMessage: reason,
      retryAfterSeconds: retryAfterSeconds,
    ),
  AcquireNoAnswer(:final code, :final reason) => AcquireOutcome(
    AcquireOutcomeKind.uncertain,
    auditCode: code,
    auditMessage: reason,
  ),
};

AcquireOutcome _rejected(
  String code,
  String? reason,
  String? message,
  int? retryAfterSeconds,
) {
  switch (code) {
    case 'not-entitled':
      return switch (reason) {
        'already-owned' => const AcquireOutcome(
          AcquireOutcomeKind.alreadyOwned,
          auditCode: 'not-entitled',
          auditMessage: 'already-owned',
        ),
        'insufficient-credits' => const AcquireOutcome(
          AcquireOutcomeKind.insufficientCredits,
          auditCode: 'not-entitled',
          auditMessage: 'insufficient-credits',
        ),
        'not-found' => const AcquireOutcome(
          AcquireOutcomeKind.notFound,
          auditCode: 'not-entitled',
          auditMessage: 'not-found',
        ),
        _ => () {
          final shown = plainReasonText(reason ?? message);
          return AcquireOutcome(
            AcquireOutcomeKind.notEntitled,
            auditCode: 'not-entitled',
            auditMessage: shown,
            detail: shown,
          );
        }(),
      };
    case 'auth-required':
      return AcquireOutcome(
        AcquireOutcomeKind.signInRequired,
        auditCode: code,
        auditMessage: reason,
      );
    case 'rate-limited':
      return AcquireOutcome(
        AcquireOutcomeKind.rateLimited,
        auditCode: code,
        auditMessage: reason,
        retryAfterSeconds: retryAfterSeconds,
      );
    default:
      return AcquireOutcome(
        AcquireOutcomeKind.uncertain,
        auditCode: code,
        auditMessage: reason,
      );
  }
}

final _unsafe = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\u200e\u200f\u202a-\u202e\u2066-\u2069]',
);

/// [text] as plain text: control and bidirectional-override characters
/// become spaces, the result is trimmed and cut to [maxShownReasonChars]
/// UTF-16 code units, never inside a surrogate pair. Markup is left as
/// characters (the screen renders it as text, never interprets it). Null or
/// blank gives null.
String? plainReasonText(String? text) {
  if (text == null) return null;
  final clean = text.replaceAll(_unsafe, ' ').trim();
  if (clean.isEmpty) return null;
  if (clean.length <= maxShownReasonChars) return clean;
  var n = maxShownReasonChars;
  final last = clean.codeUnitAt(n - 1);
  if (last >= 0xD800 && last <= 0xDBFF) n--;
  return clean.substring(0, n);
}

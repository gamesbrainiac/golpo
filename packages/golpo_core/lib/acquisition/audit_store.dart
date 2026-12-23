/// The acquisition audit store: records every spend attempt with its outcome.
///
/// Guarantees (book-acquisition spec, "Acquisition audit record"):
///
/// * **No secrets.** The record has no field for a token, cookie, header,
///   response or URL. Every text that comes from a plugin or a failure (plugin
///   name, title, error code and message) passes through the injected
///   [AcquisitionTextRedactor] before it is stored; wire it to the plugin
///   log's `SecretRedactor.redactText` so one redaction implementation
///   exists. Messages are also cut to [maxAuditMessageChars].
/// * **Survives plugin removal.** The store never references a plugin table;
///   removing a plugin does not touch its records, and the plugin's display
///   name is copied into each record.
library;

import '../library/db/tables.dart' show AcquisitionOutcome;
import 'acquisition_attempt.dart';

/// Hides secrets in [text] that belongs to the plugin [pluginId]. Must not
/// throw.
typedef AcquisitionTextRedactor = String Function(String pluginId, String text);

/// Longest error message or title kept.
const int maxAuditMessageChars = 300;

/// Records and lists acquisition attempts.
abstract class AcquisitionAuditStore {
  const AcquisitionAuditStore();

  /// Records a started attempt (outcome [AcquisitionOutcome.pending]).
  Future<AcquisitionAttempt> start({
    required String pluginId,
    required String pluginName,
    required String sourceId,
    required String title,
    required int creditCost,
    String method = 'credit',
  });

  /// Moves the attempt to a final or uncertain [outcome]. A completed,
  /// failed or cancelled attempt is final: resolving it again throws
  /// [StateError]; so does an unknown id. [AcquisitionOutcome.pending] is
  /// not a valid target ([ArgumentError]).
  Future<AcquisitionAttempt> resolve(
    String attemptId,
    AcquisitionOutcome outcome, {
    String? errorCode,
    String? errorMessage,
    String? libraryBookId,
  });

  /// The attempt completed; [libraryBookId] is the book it created.
  Future<AcquisitionAttempt> complete(
    String attemptId, {
    String? libraryBookId,
  }) => resolve(
    attemptId,
    AcquisitionOutcome.completed,
    libraryBookId: libraryBookId,
  );

  /// The attempt failed with [errorCode] (for example `not-entitled`).
  Future<AcquisitionAttempt> fail(
    String attemptId, {
    required String errorCode,
    String? errorMessage,
  }) => resolve(
    attemptId,
    AcquisitionOutcome.failed,
    errorCode: errorCode,
    errorMessage: errorMessage,
  );

  /// The user cancelled the confirmation.
  Future<AcquisitionAttempt> cancel(String attemptId) =>
      resolve(attemptId, AcquisitionOutcome.cancelled);

  /// One attempt, or null.
  Future<AcquisitionAttempt?> find(String attemptId);

  /// Attempts, newest first, optionally of one plugin and/or one book
  /// ([sourceId], the plugin's item id).
  Future<List<AcquisitionAttempt>> list({String? pluginId, String? sourceId});

  /// Deletes every RESOLVED record (see [isFinalAcquisitionOutcome]) of every
  /// plugin, removed ones included, in one transaction. Unresolved records
  /// (pending, unknown, unverified) are kept: they block a second spend and
  /// list paid downloads still in progress. Returns how many were deleted and
  /// how many were kept.
  Future<AcquisitionClearCount> clearResolved();
}

/// The result of [AcquisitionAuditStore.clearResolved].
typedef AcquisitionClearCount = ({int deleted, int kept});

/// Whether [outcome] ends an attempt for good. This is the ONE definition of
/// "resolved" that [AcquisitionAuditStore.clearResolved] uses: an outcome not
/// positively listed here is kept.
bool isFinalAcquisitionOutcome(AcquisitionOutcome outcome) => switch (outcome) {
  AcquisitionOutcome.completed ||
  AcquisitionOutcome.failed ||
  AcquisitionOutcome.cancelled => true,
  _ => false,
};

/// Applies [redact] and the length cap to [text].
String sanitiseAuditText(
  AcquisitionTextRedactor redact,
  String pluginId,
  String text,
) {
  final clean = redact(pluginId, text);
  return clean.length <= maxAuditMessageChars
      ? clean
      : clean.substring(0, maxAuditMessageChars);
}

/// The attempt after resolving [current] to [outcome]; shared by the stores
/// so they enforce the same rules.
AcquisitionAttempt resolveAttempt(
  AcquisitionAttempt current,
  AcquisitionOutcome outcome, {
  required DateTime now,
  required AcquisitionTextRedactor redact,
  String? errorCode,
  String? errorMessage,
  String? libraryBookId,
}) {
  if (outcome == AcquisitionOutcome.pending) {
    throw ArgumentError.value(outcome, 'outcome', 'Not a resolution');
  }
  if (isFinalAcquisitionOutcome(current.outcome)) {
    throw StateError(
      'Attempt ${current.id} is already ${current.outcome.name}',
    );
  }
  String? clean(String? t) =>
      t == null ? null : sanitiseAuditText(redact, current.pluginId, t);
  return AcquisitionAttempt(
    id: current.id,
    pluginId: current.pluginId,
    pluginName: current.pluginName,
    sourceId: current.sourceId,
    title: current.title,
    method: current.method,
    creditCost: current.creditCost,
    confirmationKind: current.confirmationKind,
    outcome: outcome,
    errorCode: clean(errorCode),
    errorMessage: clean(errorMessage),
    startedAt: current.startedAt,
    finishedAt: now,
    libraryBookId: libraryBookId,
  );
}

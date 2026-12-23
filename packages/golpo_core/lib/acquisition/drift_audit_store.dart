/// Drift implementation of [AcquisitionAuditStore].
library;

import 'package:drift/drift.dart';

import '../library/db/library_database.dart';
import '../library/db/tables.dart';
import 'acquisition_attempt.dart';
import 'audit_store.dart';

/// [AcquisitionAuditStore] on the `acquisition_attempts` table of a
/// [LibraryDatabase]. [clock] and [newId] are injectable for tests.
final class DriftAcquisitionAuditStore extends AcquisitionAuditStore {
  DriftAcquisitionAuditStore(
    this._db, {
    required this._redact,
    required this._newId,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final LibraryDatabase _db;
  final AcquisitionTextRedactor _redact;
  final String Function() _newId;
  final DateTime Function() _clock;

  @override
  Future<AcquisitionAttempt> start({
    required String pluginId,
    required String pluginName,
    required String sourceId,
    required String title,
    required int creditCost,
    String method = 'credit',
  }) async {
    final id = _newId();
    await _db
        .into(_db.acquisitionAttempts)
        .insert(
          AcquisitionAttemptsCompanion.insert(
            id: id,
            pluginId: pluginId,
            pluginName: sanitiseAuditText(_redact, pluginId, pluginName),
            sourceId: sourceId,
            title: sanitiseAuditText(_redact, pluginId, title),
            method: method,
            creditCost: creditCost,
            outcome: AcquisitionOutcome.pending,
            startedAt: _clock().toUtc().millisecondsSinceEpoch,
          ),
        );
    return (await find(id))!;
  }

  @override
  Future<AcquisitionAttempt> resolve(
    String attemptId,
    AcquisitionOutcome outcome, {
    String? errorCode,
    String? errorMessage,
    String? libraryBookId,
  }) => _db.transaction(() async {
    final current = await find(attemptId);
    if (current == null) {
      throw StateError('No acquisition attempt $attemptId');
    }
    final next = resolveAttempt(
      current,
      outcome,
      now: _clock().toUtc(),
      redact: _redact,
      errorCode: errorCode,
      errorMessage: errorMessage,
      libraryBookId: libraryBookId,
    );
    await (_db.update(
      _db.acquisitionAttempts,
    )..where((t) => t.id.equals(attemptId))).write(
      AcquisitionAttemptsCompanion(
        outcome: Value(next.outcome),
        errorCode: Value(next.errorCode),
        errorMessage: Value(next.errorMessage),
        finishedAt: Value(next.finishedAt!.millisecondsSinceEpoch),
        libraryBookId: Value(next.libraryBookId),
      ),
    );
    return next;
  });

  @override
  Future<AcquisitionAttempt?> find(String attemptId) async {
    final row = await (_db.select(
      _db.acquisitionAttempts,
    )..where((t) => t.id.equals(attemptId))).getSingleOrNull();
    return row == null ? null : _toAttempt(row);
  }

  @override
  Future<List<AcquisitionAttempt>> list({
    String? pluginId,
    String? sourceId,
  }) async {
    final query = _db.select(_db.acquisitionAttempts)
      ..where(
        (t) => Expression.and([
          if (pluginId != null) t.pluginId.equals(pluginId),
          if (sourceId != null) t.sourceId.equals(sourceId),
        ]),
      )
      ..orderBy([
        (t) => OrderingTerm.desc(t.startedAt),
        (t) => OrderingTerm.desc(const CustomExpression<int>('rowid')),
      ]);
    return [for (final row in await query.get()) _toAttempt(row)];
  }

  @override
  Future<AcquisitionClearCount> clearResolved() => _db.transaction(() async {
    final resolved = [
      for (final o in AcquisitionOutcome.values)
        if (isFinalAcquisitionOutcome(o)) o,
    ];
    final deleted = await (_db.delete(
      _db.acquisitionAttempts,
    )..where((t) => t.outcome.isIn([for (final o in resolved) o.name]))).go();
    final kept = await _db.select(_db.acquisitionAttempts).get();
    return (deleted: deleted, kept: kept.length);
  });
}

AcquisitionAttempt _toAttempt(AcquisitionAttemptRow r) => AcquisitionAttempt(
  id: r.id,
  pluginId: r.pluginId,
  pluginName: r.pluginName,
  sourceId: r.sourceId,
  title: r.title,
  method: r.method,
  creditCost: r.creditCost,
  confirmationKind: r.confirmationKind,
  outcome: r.outcome,
  errorCode: r.errorCode,
  errorMessage: r.errorMessage,
  startedAt: DateTime.fromMillisecondsSinceEpoch(r.startedAt, isUtc: true),
  finishedAt: r.finishedAt == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(r.finishedAt!, isUtc: true),
  libraryBookId: r.libraryBookId,
);

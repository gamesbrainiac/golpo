/// TEST SUPPORT: an in-memory [AcquisitionAuditStore].
library;

import '../library/db/tables.dart' show AcquisitionOutcome;
import 'acquisition_attempt.dart';
import 'audit_store.dart';

/// Keeps attempts in a list; same rules as the Drift store.
final class InMemoryAcquisitionAuditStore extends AcquisitionAuditStore {
  InMemoryAcquisitionAuditStore({
    required this._redact,
    required this._newId,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final AcquisitionTextRedactor _redact;
  final String Function() _newId;
  final DateTime Function() _clock;
  final List<AcquisitionAttempt> _attempts = [];

  @override
  Future<AcquisitionAttempt> start({
    required String pluginId,
    required String pluginName,
    required String sourceId,
    required String title,
    required int creditCost,
    String method = 'credit',
  }) async {
    final attempt = AcquisitionAttempt(
      id: _newId(),
      pluginId: pluginId,
      pluginName: sanitiseAuditText(_redact, pluginId, pluginName),
      sourceId: sourceId,
      title: sanitiseAuditText(_redact, pluginId, title),
      method: method,
      creditCost: creditCost,
      outcome: AcquisitionOutcome.pending,
      startedAt: _clock().toUtc(),
    );
    _attempts.add(attempt);
    return attempt;
  }

  @override
  Future<AcquisitionAttempt> resolve(
    String attemptId,
    AcquisitionOutcome outcome, {
    String? errorCode,
    String? errorMessage,
    String? libraryBookId,
  }) async {
    final i = _attempts.indexWhere((a) => a.id == attemptId);
    if (i < 0) throw StateError('No acquisition attempt $attemptId');
    return _attempts[i] = resolveAttempt(
      _attempts[i],
      outcome,
      now: _clock().toUtc(),
      redact: _redact,
      errorCode: errorCode,
      errorMessage: errorMessage,
      libraryBookId: libraryBookId,
    );
  }

  @override
  Future<AcquisitionAttempt?> find(String attemptId) async {
    for (final a in _attempts) {
      if (a.id == attemptId) return a;
    }
    return null;
  }

  @override
  Future<List<AcquisitionAttempt>> list({
    String? pluginId,
    String? sourceId,
  }) async {
    final matches =
        [
          for (var i = 0; i < _attempts.length; i++)
            if ((pluginId == null || _attempts[i].pluginId == pluginId) &&
                (sourceId == null || _attempts[i].sourceId == sourceId))
              (i, _attempts[i]),
        ]..sort((a, b) {
          final byTime = b.$2.startedAt.compareTo(a.$2.startedAt);
          return byTime != 0 ? byTime : b.$1.compareTo(a.$1);
        });
    return [for (final m in matches) m.$2];
  }

  @override
  Future<AcquisitionClearCount> clearResolved() async {
    final before = _attempts.length;
    _attempts.removeWhere((a) => isFinalAcquisitionOutcome(a.outcome));
    final kept = _attempts.length;
    return (deleted: before - kept, kept: kept);
  }
}

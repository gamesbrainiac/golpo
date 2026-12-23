/// The pending acquisitions as the Downloads tab lists them (task SRD-334;
/// book-acquisition spec "Pending acquisitions", "Leave and return").
///
/// The list comes from the acquisition audit store (rows still `pending`),
/// so it survives a restart; the live state of each row comes from the
/// shared [PendingAcquisitions] watch of the same attempt (the one the book
/// detail screen also uses), so a title is checked by ONE watch and handed
/// to the download step ONCE.
///
/// * **Never spends.** Nothing here can reach `acquire`; the only plugin
///   call that happens is the watch's entitlement probe.
/// * **Verified** hands the title to the download step through
///   `PendingAcquisitions.downloads` (idempotent: a restart or a double tap
///   merges into the queued entry). The row leaves this list when the entry
///   is queued.
/// * **Not owned** is shown after the cap passed with the store still
///   answering `not-entitled`. "Dismiss" records the attempt as
///   `unverified`: no refund is claimed or promised, and the next spend
///   sheet of the title carries the duplicate warning.
/// * **Triggers**: [recover] at launch, [onOnline] when connectivity
///   returns, [onSignedIn] after a sign-in, [checkAgain] by hand
///   (rate-limited, one check in flight per attempt).
library;

import 'dart:async';

import '../library/db/tables.dart' show AcquisitionOutcome;
import '../playback/clock.dart';
import 'acquisition_attempt.dart';
import 'acquisition_ports.dart';
import 'audit_store.dart';
import 'download_start.dart';
import 'pending_acquisitions.dart';

/// The shortest time between two checks of one attempt that the user or a
/// trigger asks for.
const Duration pendingCheckAgainInterval = Duration(seconds: 10);

/// What a pending row is waiting for.
enum PendingStatus {
  /// The store has not confirmed yet; checks run on the back-off schedule.
  waiting,

  /// The checks ran out without an answer: "Check again" is offered.
  stillWaiting,

  /// The last check could not reach the network.
  offline,

  /// The plugin said the account is signed out.
  signInRequired,

  /// The plugin could not be reached for a reason other than the network.
  unreachable,

  /// The store keeps answering that the account does not own the title.
  notOwned,

  /// The plugin is no longer installed.
  pluginRemoved,

  /// Verified; the download is being queued.
  adding,

  /// Verified; the download step failed and will be retried.
  downloadWillRetry,

  /// Verified; the plugin's download descriptor was refused.
  rejected,
}

/// One pending acquisition.
final class PendingDownloadItem {
  const PendingDownloadItem({
    required this.attemptId,
    required this.title,
    required this.bookTitle,
    required this.startedAt,
    required this.status,
    required this.isChecking,
    this.lastCheckedAt,
  });

  final String attemptId;
  final PluginTitle title;
  final String bookTitle;
  final DateTime startedAt;
  final PendingStatus status;
  final bool isChecking;
  final DateTime? lastCheckedAt;

  String get pluginName => title.pluginName;

  /// A check by hand makes sense now.
  bool get canCheckAgain =>
      !isChecking &&
      switch (status) {
        PendingStatus.stillWaiting ||
        PendingStatus.offline ||
        PendingStatus.unreachable ||
        PendingStatus.signInRequired ||
        PendingStatus.notOwned => true,
        _ => false,
      };

  /// The user may give the attempt up (recorded as `unverified`).
  bool get canDismiss =>
      status == PendingStatus.notOwned || status == PendingStatus.pluginRemoved;

  @override
  bool operator ==(Object other) =>
      other is PendingDownloadItem &&
      other.attemptId == attemptId &&
      other.status == status &&
      other.isChecking == isChecking &&
      other.bookTitle == bookTitle;

  @override
  int get hashCode => Object.hash(attemptId, status, isChecking, bookTitle);
}

/// See the library documentation.
final class PendingDownloads {
  PendingDownloads({
    required this._audit,
    required this._pending,
    required this._clock,
    Future<bool> Function(String pluginId)? isInstalled,
    this._minInterval = pendingCheckAgainInterval,
  }) : _isInstalled = isInstalled ?? ((_) async => true) {
    _registry = _pending.watchesChanged.listen((_) => _sync());
  }

  final AcquisitionAuditStore _audit;
  final PendingAcquisitions _pending;
  final Clock _clock;
  final Future<bool> Function(String pluginId) _isInstalled;
  final Duration _minInterval;
  late final StreamSubscription<void> _registry;
  final _subs = <String, StreamSubscription<PendingWatch>>{};
  final _changes = StreamController<void>.broadcast();
  final _manual = <String>{};
  bool _disposed = false;

  /// Fires after anything that can change [list].
  Stream<void> get changes => _changes.stream;

  void _poke() {
    if (!_disposed && !_changes.isClosed) _changes.add(null);
  }

  /// Follows every watch the shared service holds.
  void _sync() {
    if (_disposed) return;
    final live = {for (final w in _pending.watches) w.attemptId: w};
    for (final id in _subs.keys.toList()) {
      if (!live.containsKey(id)) unawaited(_subs.remove(id)!.cancel());
    }
    for (final w in live.values) {
      _subs.putIfAbsent(
        w.attemptId,
        () => w.changes.listen((_) => _poke(), onDone: _poke),
      );
    }
    _poke();
  }

  Future<List<AcquisitionAttempt>> _rows() async {
    final rows = await _audit.list();
    return [
      for (final r in rows.reversed)
        if (r.outcome == AcquisitionOutcome.pending) r,
    ];
  }

  PluginTitle _titleOf(AcquisitionAttempt r) => PluginTitle(
    pluginId: r.pluginId,
    pluginName: r.pluginName,
    sourceId: r.sourceId,
  );

  PendingWatch? _watchOf(AcquisitionAttempt r) {
    final w = _pending.find(_titleOf(r));
    return w != null && w.attemptId == r.id ? w : null;
  }

  /// The pending attempts, oldest first.
  Future<List<PendingDownloadItem>> list() async {
    final out = <PendingDownloadItem>[];
    for (final r in await _rows()) {
      final title = _titleOf(r);
      final watch = _watchOf(r);
      var installed = true;
      try {
        installed = await _isInstalled(r.pluginId);
      } on Object {
        installed = true;
      }
      out.add(
        PendingDownloadItem(
          attemptId: r.id,
          title: title,
          bookTitle: r.title,
          startedAt: r.startedAt,
          status: installed
              ? _statusOf(title, watch)
              : PendingStatus.pluginRemoved,
          isChecking: watch?.isChecking ?? false,
          lastCheckedAt: watch?.lastCheckedAt,
        ),
      );
    }
    return out;
  }

  PendingStatus _statusOf(PluginTitle title, PendingWatch? watch) {
    if (watch == null) return PendingStatus.waiting;
    if (watch.phase == PendingPhase.verified) {
      return switch (_pending.downloads?.statusOf(title)) {
        DownloadWillRetry() ||
        DownloadNeedsPluginSettings() ||
        DownloadPrepareTooLong() => PendingStatus.downloadWillRetry,
        DownloadDescriptorRejected() => PendingStatus.rejected,
        _ => PendingStatus.adding,
      };
    }
    if (watch.issue == PendingIssue.signInRequired) {
      return PendingStatus.signInRequired;
    }
    if (watch.phase == PendingPhase.stillWaiting && watch.lastCheckDenied) {
      return PendingStatus.notOwned;
    }
    return switch (watch.issue) {
      PendingIssue.offline => PendingStatus.offline,
      PendingIssue.unreachable => PendingStatus.unreachable,
      _ =>
        watch.phase == PendingPhase.stillWaiting
            ? PendingStatus.stillWaiting
            : PendingStatus.waiting,
    };
  }

  /// At launch: every `pending` row of an installed plugin gets its watch
  /// (an existing watch of the same attempt is reused), so checking resumes
  /// after a restart. No spend can happen.
  Future<void> recover() async {
    for (final r in await _rows()) {
      if (_disposed) return;
      try {
        if (!await _isInstalled(r.pluginId)) continue;
      } on Object {
        // Unknown: watch it; the probe says what is wrong.
      }
      _pending.watch(_titleOf(r), attemptId: r.id, bookTitle: r.title);
    }
    _sync();
  }

  /// Connectivity returned: every watch that ran out of checks looks again.
  Future<void> onOnline() => _recheck((_) => true);

  /// [pluginId]'s account signed in: its waiting titles look again.
  Future<void> onSignedIn(String pluginId) =>
      _recheck((w) => w.title.pluginId == pluginId);

  Future<void> _recheck(bool Function(PendingWatch w) which) async {
    for (final w in _pending.watches.where(which)) {
      await _check(w);
    }
  }

  /// One entitlement check of the attempt now. False when nothing was done:
  /// unknown attempt, a check already running, one made less than the
  /// interval ago, or the schedule is still running by itself.
  Future<bool> checkAgain(String attemptId) async {
    for (final w in _pending.watches) {
      if (w.attemptId == attemptId) return _check(w);
    }
    return false;
  }

  Future<bool> _check(PendingWatch w) async {
    if (w.phase != PendingPhase.stillWaiting) return false;
    if (w.isChecking || !_manual.add(w.attemptId)) return false;
    try {
      final last = w.lastCheckedAt;
      if (last != null && _clock.now().difference(last) < _minInterval) {
        return false;
      }
      await w.checkAgain();
      return true;
    } finally {
      _manual.remove(w.attemptId);
      _poke();
    }
  }

  /// Gives the attempt up: the watch stops, the row becomes `unverified`
  /// (no refund is claimed; the next sheet of the title warns).
  Future<void> dismiss(String attemptId) async {
    for (final r in await _rows()) {
      if (r.id != attemptId) continue;
      final removed = !await _isInstalled(r.pluginId).catchError((_) => true);
      _pending.forget(_titleOf(r));
      try {
        await _audit.resolve(
          attemptId,
          AcquisitionOutcome.unverified,
          errorCode: removed ? 'plugin-removed' : 'not-entitled',
          errorMessage: 'dismissed from the Downloads list',
        );
      } on StateError {
        // Already final.
      }
    }
    _poke();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    unawaited(_registry.cancel());
    for (final s in _subs.values) {
      unawaited(s.cancel());
    }
    _subs.clear();
    unawaited(_changes.close());
  }
}

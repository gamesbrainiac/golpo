/// Pending-acquisition polling (task SRD-207; book-acquisition spec "Pending
/// acquisitions", design D6/D7).
///
/// When the plugin answers `acquire` with `pending`, the title is NOT owned
/// yet. This service re-checks entitlement with `getDownload` on a back-off
/// schedule until the title is verified or [pendingCap] has passed, then
/// waits for the user's "Check again".
///
/// * **Never re-spends.** The service has no [AcquirePort] and nothing in this
///   file can reach `acquire`; the only plugin call it makes is the
///   entitlement probe.
/// * **Outlives a screen.** One service per app holds one [PendingWatch] per
///   title, so leaving the details screen (disposing its controller) does not
///   stop the checking and returning finds the same watch. The fact that a
///   spend is pending is the `pending` row of the audit store plus this
///   in-memory watch; no schema is added. A watch is lost when the process
///   dies (the row stays `pending`, never `failed`).
/// * **Fake-clock friendly.** All checks are timers on the injected [Clock],
///   laid out up front from the start time.
library;

import 'dart:async';

import '../playback/clock.dart';
import '../src/search/cancel_token.dart';
import 'acquisition_ports.dart';
import 'acquisition_state.dart';
import 'audit_store.dart';
import 'download_start.dart';

/// The first wait before a check.
const Duration pendingFirstDelay = Duration(seconds: 2);

/// The longest wait between two checks.
const Duration pendingMaxDelay = Duration(seconds: 30);

/// After this long since the start the host stops checking by itself.
const Duration pendingCap = Duration(minutes: 2);

/// When the scheduled checks fall, counted from the start: the delay starts
/// at [first], doubles up to [max], and the last check is at [cap]
/// (2, 6, 14, 30, 60, 90 and 120 seconds with the defaults).
List<Duration> pendingCheckOffsets({
  Duration first = pendingFirstDelay,
  Duration max = pendingMaxDelay,
  Duration cap = pendingCap,
}) {
  final offsets = <Duration>[];
  var at = Duration.zero;
  var delay = first;
  while (at + delay < cap) {
    at += delay;
    offsets.add(at);
    delay = delay * 2 > max ? max : delay * 2;
  }
  offsets.add(cap);
  return offsets;
}

/// Where a [PendingWatch] stands.
enum PendingPhase {
  /// Checking on the schedule.
  waiting,

  /// The cap passed without confirmation; "Check again" is offered.
  stillWaiting,

  /// `getDownload` verified the title; the download can start.
  verified,
}

/// Why the last check could not tell, shown beside the waiting message.
enum PendingIssue { offline, signInRequired, unreachable }

/// A pending acquisition of one title.
final class PendingWatch {
  PendingWatch._(
    this._service,
    this.title, {
    required this.attemptId,
    required this.bookTitle,
    required this.startedAt,
  });

  final PendingAcquisitions _service;
  final PluginTitle title;

  /// The `pending` audit row of the spend.
  final String attemptId;

  /// The book's title as the confirmation showed it.
  final String bookTitle;
  final DateTime startedAt;

  PendingPhase _phase = PendingPhase.waiting;
  PendingIssue? _issue;
  bool _checking = false;
  bool _denied = false;
  int _checks = 0;
  DateTime? _lastCheckedAt;

  final _changes = StreamController<PendingWatch>.broadcast();
  final _timers = <Timer>[];
  bool _stopped = false;
  bool _running = false;
  bool _due = false;
  bool _lastDue = false;
  CancelToken? _token;

  PendingPhase get phase => _phase;

  /// Why the last check could not tell, or null.
  PendingIssue? get issue => _issue;

  /// The last answered check said the account does not own the title (a
  /// store may say so for a while after `pending`). Cleared by any other
  /// answer.
  bool get lastCheckDenied => _denied;

  /// A check is in flight.
  bool get isChecking => _checking;

  /// How many entitlement checks were made.
  int get checks => _checks;
  DateTime? get lastCheckedAt => _lastCheckedAt;

  /// Fires after every change of [phase], [issue] or [isChecking].
  Stream<PendingWatch> get changes => _changes.stream;

  /// The user tapped "Check again": ONE check now. Only while
  /// [PendingPhase.stillWaiting]; the schedule is not restarted (a further
  /// check needs another tap). Completes when that check has finished.
  Future<void> checkAgain() {
    if (_phase != PendingPhase.stillWaiting || _stopped) {
      return Future.value();
    }
    _due = true;
    return _drain();
  }

  void _schedule(List<Duration> offsets) {
    for (var i = 0; i < offsets.length; i++) {
      final last = i == offsets.length - 1;
      _timers.add(
        _service._clock.schedule(offsets[i], () {
          if (_stopped || _phase != PendingPhase.waiting) return;
          _due = true;
          _lastDue = _lastDue || last;
          unawaited(_drain());
        }),
      );
    }
  }

  /// Runs due checks one at a time; checks that fell due meanwhile are
  /// coalesced into one (a check already reads the newest answer).
  Future<void> _drain() async {
    if (_running) return;
    _running = true;
    try {
      while (_due && !_stopped) {
        _due = false;
        final last = _lastDue;
        await _checkOnce();
        if (_stopped) return;
        if (last && _phase == PendingPhase.waiting) {
          _lastDue = false;
          _phase = PendingPhase.stillWaiting;
          _cancelTimers();
          _notify();
        }
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _checkOnce() async {
    if (!_service._connectivity.isOnline) {
      // No call is made offline; the cap keeps running.
      _issue = PendingIssue.offline;
      _notify();
      return;
    }
    _checking = true;
    _checks++;
    _lastCheckedAt = _service._clock.now();
    _notify();
    final token = _token = CancelToken();
    EntitlementAnswer answer;
    try {
      answer = await _service._entitlement.verify(title, token);
    } on Object {
      answer = const EntitlementUnknown('exception');
    }
    if (_stopped) return;
    _checking = false;
    _denied = answer is EntitlementDenied;
    switch (answer) {
      case EntitlementVerified():
        _issue = null;
        _phase = PendingPhase.verified;
        _cancelTimers();
        await _service._complete(this);
      case EntitlementDenied():
        _issue = null;
      case EntitlementUnknown(:final code):
        _issue = code == 'auth-required'
            ? PendingIssue.signInRequired
            : PendingIssue.unreachable;
    }
    if (!_stopped) _notify();
  }

  void _notify() {
    if (!_changes.isClosed) _changes.add(this);
  }

  void _cancelTimers() {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
  }

  void _stop() {
    if (_stopped) return;
    _stopped = true;
    _cancelTimers();
    _token?.cancel();
    unawaited(_changes.close());
  }

  @override
  String toString() => 'PendingWatch(${title.sourceId}, ${_phase.name})';
}

/// Holds the pending acquisitions of the app, one watch per title.
final class PendingAcquisitions {
  PendingAcquisitions({
    required this._entitlement,
    required this._connectivity,
    required this._clock,
    required this._audit,
    this.offsets,
    this.downloads,
  });

  final EntitlementPort _entitlement;
  final ConnectivityPort _connectivity;
  final Clock _clock;
  final AcquisitionAuditStore _audit;

  /// The check schedule; null is [pendingCheckOffsets].
  final List<Duration>? offsets;

  /// Starts the download of a title once it is verified (task SRD-214), so
  /// it is queued even when no screen is open. It never spends. Set by the
  /// wiring after the enqueuer is built (the enqueuer's `onEnqueued` is
  /// [forget]).
  DownloadStarter? downloads;

  final _watches = <String, PendingWatch>{};
  final _registry = StreamController<void>.broadcast();
  bool _disposed = false;

  /// Fires when a watch is added or removed (the Downloads list follows it).
  Stream<void> get watchesChanged => _registry.stream;

  void _registryChanged() {
    if (!_registry.isClosed) _registry.add(null);
  }

  static String _key(PluginTitle t) => '${t.pluginId}\u0000${t.sourceId}';

  /// Starts checking the title whose `acquire` answered `pending`, or
  /// returns the running watch of the same attempt. The audit row
  /// [attemptId] stays `pending` until the title is verified.
  PendingWatch watch(
    PluginTitle title, {
    required String attemptId,
    required String bookTitle,
  }) {
    final key = _key(title);
    final existing = _watches[key];
    if (existing != null && existing.attemptId == attemptId) return existing;
    existing?._stop();
    final watch = PendingWatch._(
      this,
      title,
      attemptId: attemptId,
      bookTitle: bookTitle,
      startedAt: _clock.now(),
    );
    _watches[key] = watch;
    if (_disposed) {
      watch._stop();
    } else {
      watch._schedule(offsets ?? pendingCheckOffsets());
    }
    _registryChanged();
    return watch;
  }

  /// The watch of [title], or null.
  PendingWatch? find(PluginTitle title) => _watches[_key(title)];

  /// Every watch, for the Downloads tab ("Waiting for confirmation").
  List<PendingWatch> get watches => List.unmodifiable(_watches.values);

  /// Drops the watch of [title] (the download hand-off took a verified
  /// title, or the user dismissed it) and stops its checks. The audit row is
  /// left as it is, except that a verified title's row is completed.
  void forget(PluginTitle title) {
    final watch = _watches.remove(_key(title));
    if (watch == null) return;
    // A verified title that reaches the queue (also by a later "Download
    // now") is a completed spend.
    if (watch.phase == PendingPhase.verified) unawaited(_completeAudit(watch));
    watch._stop();
    _registryChanged();
  }

  Future<void> _completeAudit(PendingWatch watch) async {
    try {
      await _audit.complete(watch.attemptId);
    } on Object {
      // Already final, or the store failed: the screen still shows the
      // verified title; the row is the record only.
    }
  }

  /// The title is verified: start its download. The audit row is completed
  /// once the download step does not need a retry; while it does, the row
  /// stays `pending`, so a restart verifies and starts the download again
  /// (the enqueuer never queues a title twice).
  Future<void> _complete(PendingWatch watch) async {
    final starter = downloads;
    if (starter == null) {
      await _completeAudit(watch);
      return;
    }
    try {
      final outcome = await starter.start(
        watch.title,
        bookTitle: watch.bookTitle,
      );
      // Only a queued or refused download ends the attempt; a retry, a
      // preparing download that took too long or was cancelled keep it.
      if (outcome is DownloadStarted || outcome is DownloadDescriptorRejected) {
        await _completeAudit(watch);
      }
    } on Object {
      // The starter reports its own failures as outcomes; the watch stays so
      // a retry is possible.
    }
  }

  /// Stops every check and timer.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final w in _watches.values) {
      w._stop();
    }
    _watches.clear();
    unawaited(_registry.close());
  }
}

/// The words for [PendingIssue].
String pendingIssueText(PendingIssue issue, String pluginName) =>
    switch (issue) {
      PendingIssue.offline => AcquisitionStrings.offlineAtAction,
      PendingIssue.signInRequired => AcquisitionStrings.signInToContinue(
        pluginName,
      ),
      PendingIssue.unreachable => AcquisitionStrings.network,
    };

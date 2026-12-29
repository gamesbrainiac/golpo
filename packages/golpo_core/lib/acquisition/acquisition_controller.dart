/// The acquisition controller for one title: details loading, account
/// refresh and the mapping of failures (task SRD-204), and the host's spend
/// confirmation (task SRD-205), and the acquire step with its outcomes and
/// entitlement verification (task SRD-206, [AcquisitionController.acquire]),
/// pending polling (SRD-207) and the sign-in hand-off (SRD-208). The download
/// hand-off belongs to a later task.
///
/// Sign-in (task SRD-208): `auth-required` from details, account refresh, the
/// cost check, the confirm-time refresh, `acquire`, entitlement verification
/// or pending polling all end in ONE signed-out state: [AcquisitionReady]
/// with `SignInAction` (and "Sign in to Mock Store to continue" after a
/// failure mid-flow) when details are known, else [AcquisitionSignInRequired].
/// Any sheet or unredeemed approval is void. [AcquisitionController.startSignIn]
/// hands over to the [SignInPort]; success reloads details and account of the
/// same title and never spends: a new tap and a new confirmation are needed.
/// Loading a title also reads the audit store: a newest `pending` attempt
/// shows the pending state (no spend), an `unknown` or `unverified` one
/// newer than the last `completed` makes every sheet carry the duplicate
/// warning, even after an app restart.
///
/// Confirmation rules (book-acquisition spec, "Host-owned confirmation
/// before spending", "Confirmation cannot be skipped", "Single-use
/// confirmation token"; design D5, D6):
/// * Only a tap on a credit spend ([UseCreditsAction]) opens the
///   confirmation. Free and owned titles download without one (spec,
///   "Free title skips the sheet"); nothing else changes entitlement.
/// * Before the sheet, details and balance older than [detailsFreshness] are
///   fetched again and the cost authority decides again on the fresh facts.
///   If the cost differs from the one tapped, the sheet shows the new cost
///   with "Cost changed"; if no spend is possible any more, the matching
///   state shows and there is nothing to confirm.
/// * [confirm] is the ONLY producer of a [SpendApproval], and only from the
///   confirming state. Nothing else (no setting, parameter or other method)
///   reaches it; `test/acquisition/confirmation_test.dart` enumerates the
///   public members and every call sequence without [confirm].
/// * An approval is single use, bound to the plugin, the source id, the cost
///   shown and the facts it was shown for, and expires after
///   [spendApprovalLifetime]. A second [confirm] while one is pending or
///   after it does nothing: one confirmation, one audit row, one token.
/// * Cancel (or leaving the screen with the sheet open) spends nothing and
///   records a `cancelled` attempt; confirming records a `pending` attempt
///   that the acquire step resolves.
///
/// Choices the spec leaves open, taken on the safe side:
/// * A failed account refresh never offers a spend: the balance is unknown
///   (`BalanceUnknownAction`) even if a last known balance exists; that old
///   balance is only shown, labelled.
/// * A failed library lookup never offers a spend (`LibraryUnknownAction`,
///   retryable): the user may already have the book.
/// * Facts exactly [detailsFreshness] old count as stale. A sheet left open
///   until its facts are stale is refreshed and must be confirmed again.
/// * Offline at [confirm]: no approval, no audit row, "You are offline".
/// * No deadline is added here: the plugin gateway's own deadline is the hard
///   limit and surfaces as a `plugin-fault` with reason `timeout`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import '../library/db/tables.dart' show AcquisitionOutcome;
import '../playback/clock.dart';
import '../src/search/cancel_token.dart';
import '../src/search/search_badge.dart';
import 'acquire_outcome.dart';
import 'acquisition_attempt.dart';
import 'acquisition_ports.dart';
import 'acquisition_state.dart';
import 'audit_store.dart';
import 'cost_authority.dart';
import 'download_start.dart';
import 'pending_acquisitions.dart';

/// Details and balance older than this are fetched again before the
/// confirmation is shown (spec: "older than 60 seconds"; design D5).
const Duration detailsFreshness = Duration(seconds: 60);

/// How long a [SpendApproval] stays redeemable after the user confirmed:
/// the same as the runtime's `spendConfirmationLifetime`.
const Duration spendApprovalLifetime = Duration(seconds: 60);

/// Random bytes in a confirmation token: 16 (128 bits), as the runtime's
/// `spendConfirmationTokenBytes`.
const int spendApprovalTokenBytes = 16;

/// Makes a fresh confirmation token. Must never repeat and must not be
/// predictable from public data; [secureConfirmationToken] is the default.
typedef ConfirmationTokenSource = String Function();

final Random _secureRandom = Random.secure();

/// 128 bits from `Random.secure`, base64url without padding (22 characters).
String secureConfirmationToken() => base64Url
    .encode([
      for (var i = 0; i < spendApprovalTokenBytes; i++)
        _secureRandom.nextInt(256), // the range of a byte
    ])
    .replaceAll('=', '');

/// The header taken from the search result, visible before details load.
final class AcquisitionHeader {
  const AcquisitionHeader({required this.title, this.authors = const []});

  final String title;
  final List<String> authors;
}

/// What a tap on the primary action may do next.
enum ActionGate {
  /// The title is in the library: play it.
  play,

  /// The host confirmation is shown ([AcquisitionConfirming]).
  confirm,

  /// The action may continue without a spend (download a free or owned
  /// title, sign in).
  proceed,

  /// The device is offline: nothing was started, "You are offline" shows.
  offline,

  /// There is no pressable action in the current state (or the refreshed
  /// facts no longer allow one).
  unavailable,
}

/// Why [AcquisitionController.redeemApproval] refused an approval.
enum ApprovalRefusal {
  /// Already presented once (whatever came of it), or its controller was
  /// disposed.
  spent('spent'),

  /// [spendApprovalLifetime] passed since the confirm, or the clock is
  /// before it.
  expired('expired'),

  /// Presented for another plugin.
  otherPlugin('other-plugin'),

  /// Presented for another title.
  otherTitle('other-title'),

  /// Presented for another cost than the one confirmed.
  costChanged('cost-changed'),

  /// The facts changed after the confirm.
  detailsChanged('details-changed'),

  /// The plugin was updated, or its account changed, since the sheet's facts
  /// were read.
  pluginChanged('plugin-changed'),

  /// Issued by another controller.
  foreign('foreign');

  const ApprovalRefusal(this.wireName);

  final String wireName;
}

/// The outcome of [AcquisitionController.redeemApproval].
sealed class ApprovalRedemption {
  const ApprovalRedemption();
}

/// The approval covers the acquire call: [token] goes to the plugin as the
/// `acquire` token parameter; [attemptId] is the audit row to resolve.
///
/// It is also what the plugin runtime verifies (design D6, task SRD-206):
/// the host's `AcquirePort` adapter mints the runtime's single-use
/// `SpendConfirmation` only from a redeemed approval, with exactly this
/// binding ([pluginId], [sourceId], [credits]), this [token] and this
/// [expiresAt], after [claim] said it was the first presentation. It cannot
/// be made outside this library, so no runtime confirmation for an
/// `acquire` exists without a user's confirm on the host sheet.
final class ApprovalRedeemed extends ApprovalRedemption {
  ApprovalRedeemed._(
    this.token,
    this.attemptId, {
    required this.pluginId,
    required this.sourceId,
    required this.title,
    required this.credits,
    required this.pluginGeneration,
    required this.issuedAt,
    required this.expiresAt,
  });

  final String token;
  final String attemptId;

  /// The plugin, title and cost the user confirmed.
  final String pluginId;
  final String sourceId;

  /// The title as the sheet showed it.
  final String title;
  final int credits;

  /// The [PluginGeneration.number] under which the sheet's details and
  /// account were read: the runtime refuses the spend under any other.
  final int pluginGeneration;

  /// When the user tapped Confirm, and the first instant the approval (and
  /// the runtime confirmation minted from it) is no longer valid.
  final DateTime issuedAt;
  final DateTime expiresAt;

  bool _claimed = false;

  /// Whether it was presented to the runtime already.
  bool get isClaimed => _claimed;

  /// Marks the one presentation to the runtime: true the first time, false
  /// ever after. Only the `AcquirePort` adapter calls it, right before it
  /// mints the runtime confirmation.
  bool claim() {
    if (_claimed) return false;
    _claimed = true;
    return true;
  }

  /// Never shows the token.
  @override
  String toString() => 'ApprovalRedeemed($attemptId)';
}

/// The approval does not cover the call: the plugin must not be called.
final class ApprovalRefused extends ApprovalRedemption {
  const ApprovalRefused(this.refusal);

  final ApprovalRefusal refusal;

  @override
  String toString() => 'ApprovalRefused(${refusal.wireName})';
}

/// The user's confirmed agreement, on the host's sheet, to spend [credits]
/// credits on [sourceId] through [pluginId]. Made only by
/// [AcquisitionController.confirm] (its constructor is private to this
/// library and called once); consumed by the first
/// [AcquisitionController.redeemApproval]. Holds its token privately and
/// never prints it.
final class SpendApproval {
  SpendApproval._(
    this._controller,
    this._token, {
    required this.pluginId,
    required this.sourceId,
    required this.title,
    required this.credits,
    required this.pluginGeneration,
    required this.issuedAt,
    required this.attemptId,
    required this._generation,
  }) : expiresAt = issuedAt.add(spendApprovalLifetime);

  final AcquisitionController _controller;
  final String _token;
  final int _generation;
  bool _used = false;

  final String pluginId;
  final String sourceId;

  /// The title the sheet showed.
  final String title;

  /// The cost the sheet showed and the user confirmed.
  final int credits;

  /// The [PluginGeneration.number] of the facts the sheet showed.
  final int pluginGeneration;

  /// When the user tapped Confirm.
  final DateTime issuedAt;

  /// The first instant at which it is no longer redeemable.
  final DateTime expiresAt;

  /// The `pending` audit row of this attempt.
  final String attemptId;

  /// Whether it was presented to [AcquisitionController.redeemApproval].
  bool get isUsed => _used;

  @override
  String toString() =>
      'SpendApproval($pluginId, $sourceId, ${creditsText(credits)}'
      '${_used ? ', used' : ''})';
}

/// Loads and holds the state of one plugin title.
final class AcquisitionController {
  AcquisitionController({
    required this.title,
    required this.header,
    required this._details,
    required this._account,
    required this._library,
    required this._connectivity,
    required this._clock,
    required this._audit,
    required this._acquirer,
    required this._entitlement,
    required this._generations,
    ConfirmationTokenSource? newToken,
    this.searchBadge,
    this._authority = const CostAuthority(),
    required this._pending,
    required this._signIn,
    this._downloads,
  }) : _newToken = newToken ?? secureConfirmationToken {
    _downloadSub = _downloads?.changes.listen(_onDownloadChanged);
    _generationSub = _generations.generationChanges.listen(_onPluginChanged);
  }

  final PluginTitle title;
  final AcquisitionHeader header;
  final SearchBadge? searchBadge;

  final DetailsPort _details;
  final AccountPort _account;
  final LibraryLookup _library;
  final ConnectivityPort _connectivity;
  final Clock _clock;
  final AcquisitionAuditStore _audit;
  final AcquirePort _acquirer;
  final EntitlementPort _entitlement;

  /// The host's counter of the plugin's versions and accounts: facts read
  /// under one number never back a spend under another.
  final PluginGenerationPort _generations;
  StreamSubscription<String>? _generationSub;
  final ConfirmationTokenSource _newToken;
  final CostAuthority _authority;

  /// Checks pending acquisitions (task SRD-207). Required (task SRD-208):
  /// production passes the app-wide service so checking outlives this
  /// controller ("Leave and return") and an unresolved earlier attempt found
  /// in the audit store is re-attached to it after a restart. The controller
  /// never owns or disposes it.
  final PendingAcquisitions _pending;

  /// Runs the plugin's sign-in (task SRD-208).
  final SignInPort _signIn;

  /// The download step (task SRD-214); null leaves a verified title in
  /// [AcquisitionEntitled] (nothing enqueues). It has no way to spend.
  final DownloadStarter? _downloads;
  StreamSubscription<PluginTitle>? _downloadSub;

  /// A [startDownload] of this controller is running: its changes (such as
  /// "Preparing download") show even from [AcquisitionReady].
  bool _startingDownload = false;
  bool _signingIn = false;

  /// A sign-in finished after the watch last reported `auth-required`: that
  /// old issue no longer shows until a new check starts.
  bool _authCleared = false;

  /// The latest account refresh was rejected with `auth-required`.
  bool _accountAuthRejected = false;
  PendingWatch? _watch;
  StreamSubscription<PendingWatch>? _watchSub;

  final _changes = StreamController<AcquisitionState>.broadcast();
  AcquisitionState _state = const AcquisitionLoading();

  AcquisitionDetails? _loadedDetails;
  DateTime? _detailsAt;
  AccountSnapshot? _snapshot;
  DateTime? _accountAt;
  bool _accountFailed = false;
  bool _inLibrary = false;
  bool _libraryKnown = false;

  /// The [PluginGeneration.number] before each read began.
  int? _detailsGeneration;
  int? _accountGeneration;

  /// The one the running load, and the running check or open sheet, began in.
  int? _loadGeneration;
  int? _flowGeneration;

  /// Why the last sheet was closed by the host, until the details show again.
  String? _changeNotice;

  /// The audit write of a running [confirm].
  Future<void>? _attemptStart;

  /// Changes whenever the facts behind a decision change.
  int _facts = 0;

  /// The ready state a check or a sheet was opened from.
  AcquisitionReady? _flowFrom;

  /// The facts the open sheet was built from.
  int _sheetFacts = -1;

  /// The approval handed out and not yet redeemed.
  SpendApproval? _approval;

  /// The cost of the last confirmed spend, for "Try again".
  int? _lastCredits;

  /// Set once a confirmed spend ended uncertain, unverified or pending: every
  /// later sheet of this screen carries [ConfirmationStrings.duplicateRisk].
  bool _mayHaveBeenCharged = false;

  int _generation = 0;
  CancelToken? _token;
  bool _disposed = false;

  /// The current state.
  AcquisitionState get state => _state;

  /// Every later state; closed by [dispose].
  Stream<AcquisitionState> get changes => _changes.stream;

  bool get _inFlow => switch (_state) {
    AcquisitionCheckingCost() ||
    AcquisitionConfirming() ||
    AcquisitionConfirmed() ||
    AcquisitionAcquiring() ||
    AcquisitionVerifying() => true,
    AcquisitionUncertain(:final checking) => checking,
    _ => false,
  };

  /// Loads details and the account concurrently. Completes when this load
  /// has finished (or been superseded). Does nothing while a confirmation
  /// is being prepared, shown or carried out.
  Future<void> load() => _inFlow || _signingIn ? Future.value() : _run();

  /// Repeats only what failed: details if they are missing, the account if
  /// its refresh failed, the library lookup if it failed. Does nothing for a
  /// terminal or non-retryable state.
  ///
  /// After a refused or uncertain spend, "Try again" asks for a NEW
  /// confirmation (stale facts are fetched again first); after an uncertain
  /// one the sheet carries [ConfirmationStrings.duplicateRisk]. Nothing is
  /// ever sent again without that confirmation.
  Future<void> retry() {
    final s = _state;
    if (_signingIn || s is AcquisitionLoading || !s.canRetry) {
      return Future.value();
    }
    final credits = _lastCredits;
    if ((s is AcquisitionUncertain || s is AcquisitionRefused) &&
        credits != null) {
      final ready = _compose();
      if (!_connectivity.isOnline) {
        _emit(ready.withNotice(AcquisitionStrings.offlineAtAction));
        return Future.value();
      }
      return _prepareConfirmation(ready, tapped: credits);
    }
    return _run();
  }

  /// "Check again" after the 2 minutes ran out: ONE `getDownload` check now.
  /// Only while [AcquisitionStillWaiting]; never calls `acquire`.
  Future<void> checkAgain() {
    final watch = _watch;
    if (_disposed || watch == null || _state is! AcquisitionStillWaiting) {
      return Future.value();
    }
    return watch.checkAgain();
  }

  /// The user tapped "Sign in" (task SRD-208): hands over to the plugin's
  /// sign-in. Only from the signed-out states ([AcquisitionSignInRequired], or
  /// [AcquisitionReady] whose action is `SignInAction`); a second tap while it
  /// runs, any other state and a disposed controller do nothing.
  ///
  /// * Success: everything of this title is read again (details AND account)
  ///   and the state becomes what the fresh facts say, normally
  ///   [AcquisitionReady] with a freshly derived action. Nothing confirmed,
  ///   redeemed or running before the sign-in survives it, and nothing is
  ///   spent: the user taps the action and confirms again. A title still
  ///   being checked (pending) shows that again, never a spend.
  /// * Cancelled: the same signed-out state, no notice, nothing recorded.
  /// * Failed: the same signed-out state with "Sign-in did not finish".
  /// * Offline: no call; the state stays with "You are offline".
  Future<void> startSignIn() async {
    final s = _state;
    final signedOut =
        s is AcquisitionSignInRequired ||
        (s is AcquisitionReady &&
            !s.accountRefreshing &&
            s.decision.action is SignInAction);
    if (_disposed || _signingIn || !signedOut) return;
    if (!_connectivity.isOnline) {
      _emit(_withNotice(s, AcquisitionStrings.offlineAtAction));
      return;
    }
    _signingIn = true;
    _generation++;
    _token?.cancel();
    SignInResult result;
    try {
      result = await _signIn.signIn(title);
    } on Object {
      result = const SignInFailed();
    }
    _signingIn = false;
    if (_disposed) return;
    switch (result) {
      case SignInCancelled():
        break;
      case SignInFailed():
        _emit(_withNotice(s, AcquisitionStrings.signInFailed));
      case SignInSucceeded():
        _dropApproval();
        _lastCredits = null;
        _generation++;
        _loadedDetails = null;
        _detailsAt = null;
        _snapshot = null;
        _accountAt = null;
        _accountFailed = false;
        _accountAuthRejected = false;
        _authCleared = true;
        _changeNotice = null;
        await _run();
    }
  }

  PluginGeneration get _pluginGeneration =>
      _generations.generationOf(title.pluginId);

  /// The plugin was updated, or its account changed. A sheet, a check or an
  /// approval of before is void; other screens read again at the next tap.
  void _onPluginChanged(String pluginId) {
    if (_disposed || pluginId != title.pluginId) return;
    final now = _pluginGeneration.number;
    if (_state is AcquisitionCheckingCost ||
        _state is AcquisitionConfirming ||
        _state is AcquisitionConfirmed) {
      if (_flowGeneration != now) unawaited(_restartAfterChange());
    } else if (_changeNotice != null && _loadGeneration != now) {
      // It changed again while the details were being read (a sign-in began,
      // then finished).
      unawaited(_restartAfterChange());
    }
  }

  /// Closes the sheet with the reason, voids its approval, and reads details
  /// and account again; the user must confirm afresh. Nothing is spent.
  Future<void> _restartAfterChange() async {
    final s = _state;
    final text = AcquisitionStrings.pluginChanged(
      _pluginGeneration.cause,
      title.pluginName,
    );
    final from =
        _flowFrom ??
        (s is AcquisitionReady
            ? s
            : _loadedDetails == null
            ? null
            : _compose());
    final approval = _approval;
    if (approval != null) approval._used = true;
    _dropApproval();
    final generation = ++_generation;
    _token?.cancel();
    _lastCredits = null;
    _changeNotice = text;
    _loadedDetails = null;
    _detailsAt = null;
    _snapshot = null;
    _accountAt = null;
    _accountFailed = false;
    _accountAuthRejected = false;
    final showing = from?.withNotice(text).refreshing();
    _emit(showing ?? const AcquisitionLoading());
    // Their rows must be closed before the history is read: an open one means
    // a spend that is still being checked.
    await _attemptStart;
    if (s is AcquisitionConfirming) await _quietly(_recordCancelled(s.sheet));
    if (approval != null) await _quietly(_audit.cancel(approval.attemptId));
    if (_disposed || generation != _generation) return;
    await _run(showing: showing);
  }

  AcquisitionState _withNotice(AcquisitionState s, String text) => switch (s) {
    AcquisitionReady() => s.withNotice(text),
    AcquisitionSignInRequired(:final pluginName, :final pendingBehind) =>
      AcquisitionSignInRequired(
        pluginName: pluginName,
        pendingBehind: pendingBehind,
        notice: text,
      ),
    _ => s,
  };

  /// Voids an approval handed out and not redeemed (its attempt becomes
  /// `cancelled`), and forgets the sheet it came from; every approval of
  /// the earlier facts is refused from here on.
  void _dropApproval() {
    final approval = _approval;
    _approval = null;
    _flowFrom = null;
    _facts++;
    if (approval != null && !approval._used) {
      approval._used = true;
      unawaited(_quietly(_audit.cancel(approval.attemptId)));
    }
  }

  /// The ONE signed-out state, whatever entry point saw `auth-required`
  /// (task SRD-208): with details at hand the ready state with the
  /// signed-out account (its action is `SignInAction`, or play for a title in
  /// the library), carrying "Sign in to Mock Store to continue" when
  /// [notice] is set; without details [AcquisitionSignInRequired]. Any
  /// approval or sheet is void.
  AcquisitionState _signedOutState({bool notice = true}) {
    _dropApproval();
    _generation++;
    _token?.cancel();
    if (_loadedDetails == null) {
      return AcquisitionSignInRequired(pluginName: title.pluginName);
    }
    _snapshot = AccountSnapshot(
      account: const AcquisitionAccount.signedOut(),
      updatedAt: _clock.now(),
    );
    _accountAt = _clock.now();
    _accountFailed = false;
    final ready = _compose();
    return notice
        ? ready.withNotice(
            AcquisitionStrings.signInToContinue(title.pluginName),
          )
        : ready;
  }

  /// Follows [watch] and shows its phase.
  void _attach(PendingWatch watch) {
    if (!identical(_watch, watch)) {
      unawaited(_watchSub?.cancel());
      _watch = watch;
      _watchSub = watch.changes.listen((_) {
        if (watch.isChecking) _authCleared = false;
        _emit(_stateOfWatch(watch));
      });
    }
    _emit(_stateOfWatch(watch));
  }

  /// The title is verified as the user's: shows it, then (when a download
  /// step is wired) starts the download at once. Never spends.
  Future<void> _entitled() async {
    _emit(const AcquisitionEntitled());
    if (_downloads != null) await startDownload();
  }

  /// [AcquisitionEntitled], or what the download step already came to.
  AcquisitionState _entitledState() {
    final outcome = _downloads?.statusOf(title);
    return outcome == null
        ? const AcquisitionEntitled()
        : AcquisitionDownload(outcome, pluginName: title.pluginName);
  }

  void _onDownloadChanged(PluginTitle changed) {
    final s = _state;
    if (changed != title ||
        (s is! AcquisitionEntitled &&
            s is! AcquisitionDownload &&
            !_startingDownload &&
            !_offersDownload(s))) {
      return;
    }
    // A download that the queue resumed (after a restart) shows on a screen
    // that offers Download; nothing else changes a state it does not own.
    if (_offersDownload(s)) {
      final outcome = _downloads?.statusOf(title);
      if (outcome is! DownloadPreparing && outcome is! DownloadPrepareTooLong) {
        return;
      }
    }
    _emit(_entitledState());
  }

  /// Whether [s] offers the Download action of a free or owned title.
  static bool _offersDownload(AcquisitionState s) =>
      s is AcquisitionReady &&
      (s.decision.action is DownloadFreeAction ||
          s.decision.action is DownloadOwnedAction);

  /// Starts the download step of a title that is the user's: after a verified
  /// spend (done by the controller itself), for a free or owned title (the
  /// screen after [ActionGate.proceed]) and for "Download now" after a
  /// failed start. Only repeats the download; `acquire` is not reachable from
  /// here. Does nothing without a download step, in another state, or while a
  /// rejected descriptor is shown.
  Future<void> startDownload() async {
    final starter = _downloads;
    final s = _state;
    final allowed =
        s is AcquisitionEntitled ||
        (s is AcquisitionDownload &&
            (s.outcome is DownloadWillRetry ||
                s.outcome is DownloadNeedsPluginSettings ||
                s.outcome is DownloadPrepareTooLong)) ||
        (s is AcquisitionReady &&
            (s.decision.action is DownloadOwnedAction ||
                s.decision.action is DownloadFreeAction));
    if (starter == null || _disposed || !allowed) return;
    _startingDownload = true;
    final DownloadStartOutcome outcome;
    try {
      outcome = await starter.start(
        title,
        bookTitle: header.title,
        authors: header.authors,
        coverUrl: _loadedDetails?.coverUrl,
      );
    } finally {
      _startingDownload = false;
    }
    if (_disposed) return;
    _emit(
      outcome is DownloadPrepareCancelled
          // Cancel while preparing: Download is offered again.
          ? const AcquisitionEntitled()
          : AcquisitionDownload(outcome, pluginName: title.pluginName),
    );
  }

  /// The download this screen shows as added is gone (cancelled or removed
  /// from anywhere): forgets it and offers Download again. Never spends:
  /// the title stays the user's ([AcquisitionEntitled]). Does nothing in any
  /// other state.
  void downloadWithdrawn() {
    final s = _state;
    if (_disposed ||
        s is! AcquisitionDownload ||
        s.outcome is! DownloadStarted) {
      return;
    }
    _downloads?.forget(title);
    _emit(const AcquisitionEntitled());
  }

  /// The download finished and the book is in the library: the action is
  /// "Play" ([PlayAction]) once the library confirms. A library that does not
  /// know the book (removed since) counts as [downloadWithdrawn].
  Future<void> downloadFinished() async {
    final s = _state;
    if (_disposed ||
        s is! AcquisitionDownload ||
        s.outcome is! DownloadStarted) {
      return;
    }
    bool inLibrary;
    try {
      inLibrary = await _library.contains(title);
    } on Object {
      inLibrary = false;
    }
    final now = _state;
    if (_disposed ||
        now is! AcquisitionDownload ||
        now.outcome is! DownloadStarted) {
      return;
    }
    if (!inLibrary) {
      downloadWithdrawn();
      return;
    }
    _downloads?.forget(title);
    _inLibrary = true;
    _libraryKnown = true;
    if (_loadedDetails != null) {
      _emit(_compose());
    } else {
      await _run();
    }
  }

  /// Cancel while "Preparing download" is shown: no further `getDownload`
  /// call; the screen offers Download again. False when nothing prepares.
  bool cancelPreparing() => _downloads?.cancelPreparing(title) ?? false;

  AcquisitionState _stateOfWatch(PendingWatch watch) {
    // A check rejected with `auth-required` is the same signed-out outcome as
    // everywhere else; the watch keeps going and shows again after sign-in.
    if (watch.issue == PendingIssue.signInRequired &&
        watch.phase != PendingPhase.verified &&
        !_authCleared) {
      return AcquisitionSignInRequired(
        pluginName: title.pluginName,
        pendingBehind: true,
      );
    }
    final issue = watch.issue == null
        ? null
        : pendingIssueText(watch.issue!, title.pluginName);
    return switch (watch.phase) {
      PendingPhase.waiting => AcquisitionPending(
        pluginName: title.pluginName,
        issue: issue,
      ),
      PendingPhase.stillWaiting => AcquisitionStillWaiting(
        pluginName: title.pluginName,
        issue: issue,
        checking: watch.isChecking,
      ),
      PendingPhase.verified => _entitledState(),
    };
  }

  /// Refreshes the account alone; details are kept. Does nothing while a
  /// confirmation is being prepared, shown or carried out.
  Future<void> refreshAccount() {
    if (_loadedDetails == null || _inFlow || _signingIn) return Future.value();
    return _run(accountOnly: true);
  }

  /// The user tapped the primary action. Never starts anything while
  /// offline: no call, no audit row; the state stays retryable.
  ///
  /// A credit spend opens the host confirmation: stale facts are fetched
  /// again first, and the future completes with [ActionGate.confirm] once
  /// the state is [AcquisitionConfirming], or with what the fresh facts
  /// allow instead.
  Future<ActionGate> tapPrimaryAction() async {
    final s = _state;
    if (_disposed ||
        _signingIn ||
        s is! AcquisitionReady ||
        s.accountRefreshing) {
      return ActionGate.unavailable;
    }
    final action = s.decision.action;
    if (action is PlayAction) return ActionGate.play;
    if (!action.isButton) return ActionGate.unavailable;
    if (!_connectivity.isOnline) {
      _emit(s.withNotice(AcquisitionStrings.offlineAtAction));
      return ActionGate.offline;
    }
    final shown = s.notice == null ? s : s.withoutNotice();
    if (action is! UseCreditsAction) {
      if (s.notice != null) _emit(shown);
      return ActionGate.proceed;
    }
    return _prepareConfirmation(shown, tapped: action.credits);
  }

  /// The user cancelled or dismissed the confirmation. While the sheet is
  /// shown: back to the details, nothing spent, a `cancelled` attempt
  /// recorded. While the cost is still being checked: back to the details,
  /// the check is dropped, nothing recorded (no sheet was shown).
  Future<void> cancelConfirmation() async {
    final s = _state;
    final from = _flowFrom;
    if (_disposed || from == null) return;
    if (s is AcquisitionCheckingCost) {
      _generation++;
      _token?.cancel();
      _flowFrom = null;
      _emit(from);
      return;
    }
    if (s is! AcquisitionConfirming) return;
    _flowFrom = null;
    _emit(s.ready);
    await _recordCancelled(s.sheet);
  }

  /// The user tapped Confirm on the host sheet. Returns the single-use
  /// [SpendApproval] the acquire step presents to [redeemApproval], or
  /// null when nothing may be spent: no sheet is open, a confirm is already
  /// running or done (double tap), the device went offline, the facts went
  /// stale (they are refreshed and the sheet asks again), or the attempt
  /// could not be recorded.
  Future<SpendApproval?> confirm() async {
    final s = _state;
    if (_disposed || s is! AcquisitionConfirming || _sheetFacts != _facts) {
      return null;
    }
    if (_flowGeneration != _pluginGeneration.number) {
      await _restartAfterChange();
      return null;
    }
    final now = _clock.now();
    if (!_connectivity.isOnline) {
      _flowFrom = null;
      _emit(s.ready.withNotice(AcquisitionStrings.offlineAtAction));
      return null;
    }
    if (_isStale(_detailsAt, now) || _isStale(_accountAt, now)) {
      await _prepareConfirmation(s.ready, tapped: s.sheet.credits);
      return null;
    }
    final confirmed = AcquisitionConfirmed(sheet: s.sheet);
    _emit(confirmed); // From here a second confirm finds no open sheet.
    final AcquisitionAttempt attempt;
    final settled = Completer<void>();
    _attemptStart = settled.future;
    try {
      attempt = await _audit.start(
        pluginId: title.pluginId,
        pluginName: title.pluginName,
        sourceId: title.sourceId,
        title: s.sheet.title,
        creditCost: s.sheet.credits,
      );
    } on Object {
      settled.complete();
      if (!_disposed && identical(_state, confirmed)) {
        _flowFrom = null;
        _emit(s.ready.withNotice(AcquisitionStrings.generic));
      }
      return null;
    }
    if (_disposed || !identical(_state, confirmed)) {
      // Closed, or the plugin changed, while the attempt was recorded.
      await _quietly(_audit.cancel(attempt.id));
      settled.complete();
      return null;
    }
    settled.complete();
    if (_flowGeneration != _pluginGeneration.number) {
      // Changed just now; the page has not heard of it yet.
      await _quietly(_audit.cancel(attempt.id));
      if (!_disposed && identical(_state, confirmed)) {
        await _restartAfterChange();
      }
      return null;
    }
    return _approval = SpendApproval._(
      this,
      _newToken(),
      pluginId: title.pluginId,
      sourceId: title.sourceId,
      title: s.sheet.title,
      credits: s.sheet.credits,
      pluginGeneration: _flowGeneration!,
      issuedAt: now,
      attemptId: attempt.id,
      generation: _sheetFacts,
    );
  }

  /// The acquire step (task SRD-206): spends [approval], the one [confirm]
  /// returned, on exactly one `acquire` call. Completes with the state the
  /// outcome led to.
  ///
  /// * Only from [AcquisitionConfirmed]; any other state (a second call, a
  ///   concurrent call, a disposed controller) does nothing and sends
  ///   nothing. The state leaves [AcquisitionConfirmed] synchronously, so
  ///   of two concurrent calls only the first reaches the plugin.
  /// * The approval is redeemed for this title, this plugin and the cost the
  ///   sheet showed; a refusal sends nothing and ends the attempt `failed`.
  /// * The audit row written at [confirm] is resolved; no new row is made.
  /// * Never retried automatically: any further spend needs a new [confirm].
  /// * Outcomes ([mapAcquireAnswer]): an ownership claim (`owned`, or
  ///   `already-owned`) is believed only once `getDownload` verifies it;
  ///   clean refusals refresh the balance; a call that was sent without a
  ///   clear answer is recorded `unknown`, the balance is refreshed, and only
  ///   a lower balance AND a verified `getDownload` count as owned. A failure
  ///   before the call was sent is never uncertain.
  Future<AcquisitionState> acquire(SpendApproval approval) async {
    final s = _state;
    if (_disposed || s is! AcquisitionConfirmed) return _state;
    final redemption = redeemApproval(
      approval,
      pluginId: title.pluginId,
      sourceId: title.sourceId,
      credits: s.sheet.credits,
    );
    if (redemption is! ApprovalRedeemed) return _state;
    _flowFrom = null;
    _generation++;
    _token?.cancel();
    _lastCredits = s.sheet.credits;
    _emit(AcquisitionAcquiring(sheet: s.sheet));
    AcquireAnswer answer;
    try {
      answer = await _acquirer.acquire(title, s.sheet.credits, redemption);
    } on Object {
      // The call may have left: never take a throw as "nothing happened".
      answer = const AcquireNoAnswer('exception');
    }
    await _settle(mapAcquireAnswer(answer), redemption.attemptId, s.sheet);
    return _state;
  }

  Future<void> _settle(
    AcquireOutcome outcome,
    String attemptId,
    ConfirmationSheet sheet,
  ) async {
    switch (outcome.kind) {
      case AcquireOutcomeKind.owned || AcquireOutcomeKind.alreadyOwned:
        _emit(const AcquisitionVerifying());
        final entitlement = await _verify();
        await _refreshAfterCall();
        if (entitlement is EntitlementVerified) {
          await _write(
            () => outcome.kind == AcquireOutcomeKind.owned
                ? _audit.complete(attemptId)
                // Already owned: this attempt spent nothing; the history
                // must not show a completed spend.
                : _audit.fail(
                    attemptId,
                    errorCode: outcome.auditCode!,
                    errorMessage: outcome.auditMessage,
                  ),
          );
          await _entitled();
        } else {
          _mayHaveBeenCharged = true;
          final authLost =
              _accountAuthRejected ||
              (entitlement is EntitlementUnknown &&
                  entitlement.code == 'auth-required');
          await _write(
            () => _audit.resolve(
              attemptId,
              AcquisitionOutcome.unverified,
              errorCode: switch (entitlement) {
                EntitlementUnknown(:final code) => code,
                _ => 'not-entitled',
              },
              errorMessage: 'getDownload did not confirm the title',
            ),
          );
          // Signed out while verifying: sign in first; the row stays
          // `unverified`, so the next sheet carries the duplicate warning.
          _emit(authLost ? _signedOutState() : const AcquisitionUnverified());
        }
      case AcquireOutcomeKind.pending:
        // The row stays `pending`; the pending service checks entitlement
        // and resolves it. `acquire` is never called again for it.
        _mayHaveBeenCharged = true;
        _attach(
          _pending.watch(title, attemptId: attemptId, bookTitle: sheet.title),
        );
      case AcquireOutcomeKind.uncertain:
        _mayHaveBeenCharged = true;
        await _write(
          () => _audit.resolve(
            attemptId,
            AcquisitionOutcome.unknown,
            errorCode: outcome.auditCode,
            errorMessage: outcome.auditMessage,
          ),
        );
        _emit(const AcquisitionUncertain(checking: true));
        final after = (await _refreshAfterCall())?.account.balance;
        var authLost = _accountAuthRejected;
        if (after != null && after < sheet.balanceBefore) {
          final probe = await _verify();
          if (probe is EntitlementVerified) {
            await _write(() => _audit.complete(attemptId));
            await _entitled();
            return;
          }
          authLost =
              authLost ||
              (probe is EntitlementUnknown && probe.code == 'auth-required');
        }
        _emit(authLost ? _signedOutState() : const AcquisitionUncertain());
      case AcquireOutcomeKind.pluginChanged:
        await _write(
          () => _audit.fail(
            attemptId,
            errorCode: outcome.auditCode!,
            errorMessage: outcome.auditMessage,
          ),
        );
        if (!_disposed) await _restartAfterChange();
      case AcquireOutcomeKind.notSent || AcquireOutcomeKind.signInRequired:
        final signIn =
            outcome.kind == AcquireOutcomeKind.signInRequired ||
            outcome.auditCode == 'auth-required';
        await _write(
          () => _audit.fail(
            attemptId,
            errorCode: outcome.auditCode ?? 'not-sent',
            errorMessage: outcome.auditMessage,
          ),
        );
        if (signIn) {
          // Clean rejection or never sent: nothing was spent. Signed out
          // is all that is known; no refresh could say otherwise.
          _emit(_signedOutState());
          return;
        }
        _emit(
          AcquisitionRefused(
            message: outcome.auditMessage == 'balance-unavailable'
                ? AcquisitionStrings.balanceNotChecked
                : AcquisitionStrings.generic,
            canRetry: true,
            retryAfterSeconds: saneRetryAfterSeconds(outcome.retryAfterSeconds),
          ),
        );
      case AcquireOutcomeKind.insufficientCredits ||
          AcquireOutcomeKind.notEntitled ||
          AcquireOutcomeKind.notFound ||
          AcquireOutcomeKind.rateLimited:
        await _write(
          () => _audit.fail(
            attemptId,
            errorCode: outcome.auditCode!,
            errorMessage: outcome.auditMessage,
          ),
        );
        final balance = (await _refreshAfterCall())?.account.balance;
        // The runtime keeps only `not-found` as a plugin's reason, so a
        // store's "insufficient credits" usually arrives without a reason;
        // a refreshed balance below the cost says it all the same.
        final short =
            outcome.kind == AcquireOutcomeKind.insufficientCredits ||
            (outcome.kind == AcquireOutcomeKind.notEntitled &&
                balance != null &&
                balance < sheet.credits);
        if (_accountAuthRejected) {
          _emit(_signedOutState());
          return;
        }
        _emit(switch (outcome.kind) {
          _ when short => const AcquisitionRefused(
            message: AcquisitionStrings.notEnoughCredits,
            canRetry: false,
          ),
          AcquireOutcomeKind.notFound => const AcquisitionNotFound(),
          AcquireOutcomeKind.rateLimited => AcquisitionRefused(
            message: AcquisitionStrings.rateLimited,
            canRetry: true,
            retryAfterSeconds: saneRetryAfterSeconds(outcome.retryAfterSeconds),
          ),
          _ => AcquisitionRefused(
            message: AcquisitionStrings.cannotGet,
            detail: outcome.detail,
            canRetry: false,
          ),
        });
    }
  }

  /// A `getDownload` probe; never throws.
  Future<EntitlementAnswer> _verify() async {
    if (_disposed) return const EntitlementUnknown('disposed');
    final token = _token = CancelToken();
    try {
      return await _entitlement.verify(title, token);
    } on Object {
      return const EntitlementUnknown('exception');
    }
  }

  /// Refreshes the account after the call; the new facts replace the old.
  Future<AccountSnapshot?> _refreshAfterCall() async {
    if (_disposed) return null;
    final token = _token = CancelToken();
    final under = _pluginGeneration.number;
    final result = await _attempt(() => _account.refresh(title, token));
    if (_disposed) return result.value;
    _applyAccount(result, under);
    _facts++;
    return result.value;
  }

  /// Consumes [approval] and says whether it covers an `acquire` of
  /// [sourceId] through [pluginId] for [credits] credits now. Only the
  /// acquire step calls it, right before the plugin call.
  ///
  /// The first call spends the approval whatever the answer, in one
  /// synchronous step, so of two concurrent callers only the first can get
  /// [ApprovalRedeemed]. A refused first presentation ends the attempt as
  /// `failed` (nothing was sent) and returns to the details: a new
  /// confirmation is needed.
  ApprovalRedemption redeemApproval(
    SpendApproval approval, {
    required String pluginId,
    required String sourceId,
    required int credits,
  }) {
    if (approval._used) return const ApprovalRefused(ApprovalRefusal.spent);
    approval._used = true;
    final owner = approval._controller;
    final now = _clock.now();
    final ApprovalRefusal? refusal;
    if (!identical(owner, this)) {
      refusal = ApprovalRefusal.foreign;
    } else if (_disposed) {
      refusal = ApprovalRefusal.spent;
    } else if (now.isBefore(approval.issuedAt) ||
        !now.isBefore(approval.expiresAt)) {
      refusal = ApprovalRefusal.expired;
    } else if (pluginId != approval.pluginId) {
      refusal = ApprovalRefusal.otherPlugin;
    } else if (sourceId != approval.sourceId) {
      refusal = ApprovalRefusal.otherTitle;
    } else if (credits != approval.credits) {
      refusal = ApprovalRefusal.costChanged;
    } else if (approval.pluginGeneration != _pluginGeneration.number) {
      refusal = ApprovalRefusal.pluginChanged;
    } else if (approval._generation != _facts ||
        !identical(_approval, approval)) {
      refusal = ApprovalRefusal.detailsChanged;
    } else {
      refusal = null;
    }
    if (refusal == null) {
      _approval = null;
      return ApprovalRedeemed._(
        approval._token,
        approval.attemptId,
        pluginId: approval.pluginId,
        sourceId: approval.sourceId,
        title: approval.title,
        credits: approval.credits,
        pluginGeneration: approval.pluginGeneration,
        issuedAt: approval.issuedAt,
        expiresAt: approval.expiresAt,
      );
    }
    owner._voidApproval(approval, refusal);
    return ApprovalRefused(refusal);
  }

  /// A refused first presentation: nothing was sent, so the attempt ends
  /// `failed` and the details show again; a new confirmation is needed.
  void _voidApproval(SpendApproval approval, ApprovalRefusal refusal) {
    if (!identical(_approval, approval) || _disposed) return;
    _approval = null;
    final from = _flowFrom;
    _flowFrom = null;
    final recorded = _quietly(
      _audit.fail(
        approval.attemptId,
        errorCode: 'confirmation-${refusal.wireName}',
      ),
    );
    if (refusal == ApprovalRefusal.pluginChanged) {
      _attemptStart = recorded;
      _flowFrom = from;
      unawaited(_restartAfterChange());
      return;
    }
    if (from != null) _emit(from.withoutNotice());
    unawaited(recorded);
  }

  /// Cancels what is running and emits nothing more. An open sheet counts as
  /// dismissed (a `cancelled` attempt); an approval not yet redeemed is void
  /// and its attempt `cancelled`.
  void dispose() {
    if (_disposed) return;
    final s = _state;
    if (s is AcquisitionConfirming) {
      unawaited(_quietly(_recordCancelled(s.sheet)));
    }
    final approval = _approval;
    if (approval != null && !approval._used) {
      approval._used = true;
      unawaited(_quietly(_audit.cancel(approval.attemptId)));
    }
    _approval = null;
    _disposed = true;
    _generation++;
    _token?.cancel();
    unawaited(_watchSub?.cancel());
    unawaited(_downloadSub?.cancel());
    unawaited(_generationSub?.cancel());
    unawaited(_changes.close());
  }

  bool _isStale(DateTime? at, DateTime now) =>
      at == null || now.difference(at) >= detailsFreshness;

  Future<ActionGate> _prepareConfirmation(
    AcquisitionReady shown, {
    required int tapped,
  }) async {
    final generation = ++_generation;
    _flowFrom = shown;
    _emit(const AcquisitionCheckingCost());
    final now = _clock.now();
    final under = _flowGeneration = _pluginGeneration.number;
    final detailsStale =
        _isStale(_detailsAt, now) || _detailsGeneration != under;
    final accountStale =
        _isStale(_accountAt, now) || _accountGeneration != under;
    if (detailsStale || accountStale) {
      _token?.cancel();
      final token = _token = CancelToken();
      final detailsFuture = detailsStale
          ? _attempt(() => _details.fetch(title, token))
          : null;
      final accountFuture = accountStale
          ? _attempt(() => _account.refresh(title, token))
          : null;
      final detailsResult = await detailsFuture;
      final accountResult = await accountFuture;
      if (generation != _generation || _disposed) return ActionGate.unavailable;
      if (_pluginGeneration.number != under) {
        // One of these answers may be of the old version or account.
        await _restartAfterChange();
        return ActionGate.unavailable;
      }
      _flowFrom = null;
      if (accountResult != null) _applyAccount(accountResult, under);
      _facts++;
      if (detailsResult != null) {
        final value = detailsResult.value;
        if (value == null) {
          final failure = mapAcquisitionError(detailsResult.error!);
          if (failure.notFound) {
            _emit(const AcquisitionNotFound());
          } else if (failure.reason ==
              AcquisitionFailureReason.signInRequired) {
            _emit(_signedOutState());
          } else {
            // Never a sheet with a cost that could not be confirmed fresh.
            _emit(_compose().withNotice(failure.message));
          }
          return ActionGate.unavailable;
        }
        _loadedDetails = value;
        _detailsAt = _clock.now();
        _detailsGeneration = under;
      }
    }
    final fresh = _compose();
    final action = fresh.decision.action;
    if (action is! UseCreditsAction) {
      _flowFrom = null;
      _emit(fresh);
      return ActionGate.unavailable;
    }
    final balance = fresh.account.balance!;
    _flowFrom = fresh;
    _sheetFacts = _facts;
    _emit(
      AcquisitionConfirming(
        ready: fresh,
        sheet: ConfirmationSheet(
          title: _loadedDetails!.title ?? header.title,
          pluginName: title.pluginName,
          credits: action.credits,
          balanceBefore: balance,
          previousCredits: action.credits == tapped ? null : tapped,
          warning: _mayHaveBeenCharged
              ? ConfirmationStrings.duplicateRisk
              : null,
        ),
      ),
    );
    return ActionGate.confirm;
  }

  Future<void> _recordCancelled(ConfirmationSheet sheet) async {
    final attempt = await _audit.start(
      pluginId: title.pluginId,
      pluginName: title.pluginName,
      sourceId: title.sourceId,
      title: sheet.title,
      creditCost: sheet.credits,
    );
    await _audit.cancel(attempt.id);
  }

  /// [under] is the plugin generation before the read began.
  void _applyAccount(_Result<AccountSnapshot> result, int under) {
    _accountGeneration = under;
    _accountAt = _clock.now();
    _accountAuthRejected = false;
    if (result.value != null) {
      _snapshot = result.value;
      _accountFailed = false;
    } else if (mapAcquisitionError(result.error!).reason ==
        AcquisitionFailureReason.signInRequired) {
      _snapshot = AccountSnapshot(
        account: const AcquisitionAccount.signedOut(),
        updatedAt: _clock.now(),
      );
      _accountFailed = false;
      _accountAuthRejected = true;
    } else {
      _snapshot = null;
      _accountFailed = true;
    }
  }

  /// [showing] stays on the screen, instead of "loading", while the details
  /// are read again.
  Future<void> _run({
    bool accountOnly = false,
    AcquisitionReady? showing,
  }) async {
    if (_disposed) return;
    // A title still being checked (the user left and came back) shows that,
    // never an action that would spend again.
    final watch = _pending.find(title);
    if (watch != null) {
      _attach(watch);
      return;
    }
    if (_state case final AcquisitionReady ready
        when accountOnly && !ready.accountRefreshing) {
      _emit(ready.refreshing()); // At once, before the history is read.
    }
    // After a restart, or without a shared service, the audit store is the
    // memory of an unresolved earlier attempt (task SRD-208).
    final AcquisitionAttempt? unresolved;
    try {
      unresolved = await _unresolvedAttempt();
    } on Object {
      // Unreadable history: never offer a spend on a guess.
      if (!_disposed) {
        _emit(
          const AcquisitionFailed(
            MappedFailure(
              reason: AcquisitionFailureReason.unknown,
              message: AcquisitionStrings.generic,
              retryable: true,
            ),
          ),
        );
      }
      return;
    }
    if (_disposed) return;
    if (unresolved != null) {
      _attach(
        _pending.find(title) ??
            _pending.watch(
              title,
              attemptId: unresolved.id,
              bookTitle: unresolved.title,
            ),
      );
      return;
    }
    final generation = ++_generation;
    _token?.cancel();
    final token = _token = CancelToken();

    final under = _loadGeneration = _pluginGeneration.number;
    final needDetails = _loadedDetails == null;
    final needAccount = accountOnly || _snapshot == null;
    final needLibrary = !_libraryKnown;

    if (!_connectivity.isOnline) {
      if (needDetails) {
        _emit(const AcquisitionOffline());
        return;
      }
      // Only the balance is missing: no call, the balance stays unknown.
      _snapshot = null;
      _accountFailed = true;
      _facts++;
      _emit(_compose());
      return;
    }

    if (needDetails) {
      _emit(showing ?? const AcquisitionLoading());
    } else if (_state case final AcquisitionReady ready
        when !ready.accountRefreshing) {
      _emit(ready.refreshing());
    }

    final detailsFuture = needDetails
        ? _attempt(() => _details.fetch(title, token))
        : null;
    final accountFuture = needAccount
        ? _attempt(() => _account.refresh(title, token))
        : null;
    final libraryFuture = needLibrary
        ? _attempt(() => _library.contains(title))
        : null;

    final detailsResult = await detailsFuture;
    final accountResult = await accountFuture;
    final libraryResult = await libraryFuture;
    if (generation != _generation || _disposed) return;

    _facts++;
    if (accountResult != null) _applyAccount(accountResult, under);
    if (libraryResult != null) {
      _inLibrary = libraryResult.value ?? false;
      _libraryKnown = libraryResult.value != null;
    }
    if (detailsResult != null) {
      final value = detailsResult.value;
      if (value == null) {
        final failure = mapAcquisitionError(detailsResult.error!);
        _emit(
          failure.notFound
              ? const AcquisitionNotFound()
              : failure.reason == AcquisitionFailureReason.signInRequired
              ? _withChangeNotice(
                  AcquisitionSignInRequired(pluginName: title.pluginName),
                )
              : AcquisitionFailed(failure),
        );
        return;
      }
      _loadedDetails = value;
      _detailsAt = _clock.now();
      _detailsGeneration = under;
    }
    _emit(_withChangeNotice(_compose()));
  }

  /// [s] with the reason the host closed the last sheet, said once.
  AcquisitionState _withChangeNotice(AcquisitionState s) {
    final text = _changeNotice;
    _changeNotice = null;
    return text == null ? s : _withNotice(s, text);
  }

  /// Reads this title's attempts (newest first). Sets
  /// [_mayHaveBeenCharged] when an `unknown` or `unverified` attempt came
  /// after the last `completed` one (the spend may have happened; the next
  /// sheet warns). Returns the newest attempt when it is still `pending`: no
  /// spend is offered for it, it is checked instead.
  Future<AcquisitionAttempt?> _unresolvedAttempt() async {
    final rows = await _audit.list(
      pluginId: title.pluginId,
      sourceId: title.sourceId,
    );
    for (final row in rows) {
      if (row.outcome == AcquisitionOutcome.completed) break;
      if (row.outcome == AcquisitionOutcome.unknown ||
          row.outcome == AcquisitionOutcome.unverified) {
        _mayHaveBeenCharged = true;
      }
    }
    final newest = rows.isEmpty ? null : rows.first;
    return newest != null && newest.outcome == AcquisitionOutcome.pending
        ? newest
        : null;
  }

  AcquisitionReady _compose() {
    final details = _loadedDetails!;
    final snapshot = _snapshot;
    final known = _account.lastKnown(title.pluginId);
    final account = snapshot?.account ?? const AcquisitionAccount.signedIn();
    final decision = _authority.derive(
      details: details,
      account: account,
      inLibrary: _libraryKnown ? _inLibrary : null,
      searchBadge: searchBadge,
    );
    String? label;
    if (_accountFailed) {
      label = known == null
          ? AcquisitionStrings.balanceUnknown
          : AcquisitionStrings.lastKnownBalance(
              known.credits,
              AcquisitionStrings.when(known.updatedAt, _clock.now()),
            );
    } else if (account.hasAccount && account.signedIn) {
      final balance = account.balance;
      label = balance == null
          ? AcquisitionStrings.balanceUnknown
          : creditsText(balance);
    }
    return AcquisitionReady(
      details: details,
      account: account,
      decision: decision,
      balanceLabel: label,
      accountUnavailable: _accountFailed,
      libraryUnavailable: !_libraryKnown,
    );
  }

  void _emit(AcquisitionState next) {
    if (_disposed) return;
    var shown = next;
    // A title whose download is preparing (the queue kept it across a
    // restart) shows that, not the Download action (design D15).
    if (_offersDownload(next)) {
      final outcome = _downloads?.statusOf(title);
      if (outcome is DownloadPreparing) {
        shown = AcquisitionDownload(outcome, pluginName: title.pluginName);
      }
    }
    _state = shown;
    _changes.add(shown);
  }
}

final class _Result<T> {
  const _Result(this.value, this.error);
  final T? value;
  final Object? error;
}

Future<_Result<T>> _attempt<T>(Future<T> Function() call) async {
  try {
    return _Result(await call(), null);
  } on Object catch (e) {
    return _Result(null, e);
  }
}

/// Runs an audit write after a call whose outcome is already decided: a
/// failing store must not change what the screen shows.
Future<void> _write(Future<Object?> Function() write) async {
  try {
    await write();
  } on Object {
    // Recorded nowhere else; the screen still shows the true outcome.
  }
}

/// Runs an audit write whose failure must not surface (a dispose, a void
/// approval): nothing is spent either way.
Future<void> _quietly(Future<Object?> write) =>
    write.then<void>((_) {}, onError: (Object _, StackTrace _) {});

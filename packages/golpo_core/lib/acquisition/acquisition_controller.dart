/// The acquisition controller for one title: details loading, account
/// refresh and the mapping of failures (task SRD-204), and the host's spend
/// confirmation (task SRD-205). The acquire call, its outcomes and the
/// entitlement check belong to later tasks; this controller hands them a
/// [SpendApproval] and nothing else can.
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

import '../playback/clock.dart';
import '../src/search/cancel_token.dart';
import '../src/search/search_badge.dart';
import 'acquisition_attempt.dart';
import 'acquisition_ports.dart';
import 'acquisition_state.dart';
import 'audit_store.dart';
import 'cost_authority.dart';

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
final class ApprovalRedeemed extends ApprovalRedemption {
  const ApprovalRedeemed._(this.token, this.attemptId);

  final String token;
  final String attemptId;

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
    required this.credits,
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

  /// The cost the sheet showed and the user confirmed.
  final int credits;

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
    ConfirmationTokenSource? newToken,
    this.searchBadge,
    this._authority = const CostAuthority(),
  }) : _newToken = newToken ?? secureConfirmationToken;

  final PluginTitle title;
  final AcquisitionHeader header;
  final SearchBadge? searchBadge;

  final DetailsPort _details;
  final AccountPort _account;
  final LibraryLookup _library;
  final ConnectivityPort _connectivity;
  final Clock _clock;
  final AcquisitionAuditStore _audit;
  final ConfirmationTokenSource _newToken;
  final CostAuthority _authority;

  final _changes = StreamController<AcquisitionState>.broadcast();
  AcquisitionState _state = const AcquisitionLoading();

  AcquisitionDetails? _loadedDetails;
  DateTime? _detailsAt;
  AccountSnapshot? _snapshot;
  DateTime? _accountAt;
  bool _accountFailed = false;
  bool _inLibrary = false;
  bool _libraryKnown = false;

  /// Changes whenever the facts behind a decision change.
  int _facts = 0;

  /// The ready state a check or a sheet was opened from.
  AcquisitionReady? _flowFrom;

  /// The facts the open sheet was built from.
  int _sheetFacts = -1;

  /// The approval handed out and not yet redeemed.
  SpendApproval? _approval;

  int _generation = 0;
  CancelToken? _token;
  bool _disposed = false;

  /// The current state.
  AcquisitionState get state => _state;

  /// Every later state; closed by [dispose].
  Stream<AcquisitionState> get changes => _changes.stream;

  bool get _inFlow =>
      _state is AcquisitionCheckingCost ||
      _state is AcquisitionConfirming ||
      _state is AcquisitionConfirmed;

  /// Loads details and the account concurrently. Completes when this load
  /// has finished (or been superseded). Does nothing while a confirmation
  /// is being prepared, shown or carried out.
  Future<void> load() => _inFlow ? Future.value() : _run();

  /// Repeats only what failed: details if they are missing, the account if
  /// its refresh failed, the library lookup if it failed. Does nothing for a
  /// terminal or non-retryable state.
  Future<void> retry() {
    final s = _state;
    if (s is AcquisitionLoading || !s.canRetry) return Future.value();
    return _run();
  }

  /// Refreshes the account alone; details are kept. Does nothing while a
  /// confirmation is being prepared, shown or carried out.
  Future<void> refreshAccount() {
    if (_loadedDetails == null || _inFlow) return Future.value();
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
    if (_disposed || s is! AcquisitionReady || s.accountRefreshing) {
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
    try {
      attempt = await _audit.start(
        pluginId: title.pluginId,
        pluginName: title.pluginName,
        sourceId: title.sourceId,
        title: s.sheet.title,
        creditCost: s.sheet.credits,
      );
    } on Object {
      if (!_disposed && identical(_state, confirmed)) {
        _flowFrom = null;
        _emit(s.ready.withNotice(AcquisitionStrings.generic));
      }
      return null;
    }
    if (_disposed) {
      await _quietly(_audit.cancel(attempt.id));
      return null;
    }
    return _approval = SpendApproval._(
      this,
      _newToken(),
      pluginId: title.pluginId,
      sourceId: title.sourceId,
      credits: s.sheet.credits,
      issuedAt: now,
      attemptId: attempt.id,
      generation: _sheetFacts,
    );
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
    } else if (approval._generation != _facts ||
        !identical(_approval, approval)) {
      refusal = ApprovalRefusal.detailsChanged;
    } else {
      refusal = null;
    }
    if (refusal == null) {
      _approval = null;
      return ApprovalRedeemed._(approval._token, approval.attemptId);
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
    if (from != null) _emit(from.withoutNotice());
    unawaited(
      _quietly(
        _audit.fail(
          approval.attemptId,
          errorCode: 'confirmation-${refusal.wireName}',
        ),
      ),
    );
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
    final detailsStale = _isStale(_detailsAt, now);
    final accountStale = _isStale(_accountAt, now);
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
      _flowFrom = null;
      if (accountResult != null) _applyAccount(accountResult);
      _facts++;
      if (detailsResult != null) {
        final value = detailsResult.value;
        if (value == null) {
          final failure = mapAcquisitionError(detailsResult.error!);
          if (failure.notFound) {
            _emit(const AcquisitionNotFound());
          } else {
            // Never a sheet with a cost that could not be confirmed fresh.
            _emit(_compose().withNotice(failure.message));
          }
          return ActionGate.unavailable;
        }
        _loadedDetails = value;
        _detailsAt = _clock.now();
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

  void _applyAccount(_Result<AccountSnapshot> result) {
    _accountAt = _clock.now();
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
    } else {
      _snapshot = null;
      _accountFailed = true;
    }
  }

  Future<void> _run({bool accountOnly = false}) async {
    if (_disposed) return;
    final generation = ++_generation;
    _token?.cancel();
    final token = _token = CancelToken();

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
      _emit(const AcquisitionLoading());
    } else if (_state case final AcquisitionReady ready) {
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
    if (accountResult != null) _applyAccount(accountResult);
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
              : AcquisitionFailed(failure),
        );
        return;
      }
      _loadedDetails = value;
      _detailsAt = _clock.now();
    }
    _emit(_compose());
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
    _state = next;
    _changes.add(next);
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

/// Runs an audit write whose failure must not surface (a dispose, a void
/// approval): nothing is spent either way.
Future<void> _quietly(Future<Object?> write) =>
    write.then<void>((_) {}, onError: (Object _, StackTrace _) {});

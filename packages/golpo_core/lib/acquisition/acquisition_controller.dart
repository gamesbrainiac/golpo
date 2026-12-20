/// The acquisition controller for one title (task SRD-204): details loading,
/// account refresh and the mapping of failures. The confirmation and the
/// acquire call belong to later tasks; this one only decides what is shown
/// and refuses to start an action while offline.
///
/// Choices the spec leaves open, taken on the safe side:
/// * A failed account refresh never offers a spend: the balance is unknown
///   (`BalanceUnknownAction`) even if a last known balance exists; that old
///   balance is only shown, labelled.
/// * A failed library lookup counts as "not in the library".
/// * No deadline is added here: the plugin gateway's own deadline is the hard
///   limit and surfaces as a `plugin-fault` with reason `timeout`.
library;

import 'dart:async';

import '../playback/clock.dart';
import '../src/search/cancel_token.dart';
import '../src/search/search_badge.dart';
import 'acquisition_ports.dart';
import 'acquisition_state.dart';
import 'cost_authority.dart';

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

  /// The action may continue (a later task shows the confirmation).
  proceed,

  /// The device is offline: nothing was started, "You are offline" shows.
  offline,

  /// There is no pressable action in the current state.
  unavailable,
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
    this.searchBadge,
    this._authority = const CostAuthority(),
  });

  final PluginTitle title;
  final AcquisitionHeader header;
  final SearchBadge? searchBadge;

  final DetailsPort _details;
  final AccountPort _account;
  final LibraryLookup _library;
  final ConnectivityPort _connectivity;
  final Clock _clock;
  final CostAuthority _authority;

  final _changes = StreamController<AcquisitionState>.broadcast();
  AcquisitionState _state = const AcquisitionLoading();

  AcquisitionDetails? _loadedDetails;
  AccountSnapshot? _snapshot;
  bool _accountFailed = false;
  bool _inLibrary = false;
  bool _libraryKnown = false;

  int _generation = 0;
  CancelToken? _token;
  bool _disposed = false;

  /// The current state.
  AcquisitionState get state => _state;

  /// Every later state; closed by [dispose].
  Stream<AcquisitionState> get changes => _changes.stream;

  /// Loads details and the account concurrently. Completes when this load
  /// has finished (or been superseded).
  Future<void> load() => _run();

  /// Repeats only what failed: details if they are missing, the account if
  /// its refresh failed. Does nothing for a terminal or non-retryable state.
  Future<void> retry() {
    final s = _state;
    if (s is AcquisitionLoading || !s.canRetry) return Future.value();
    return _run();
  }

  /// Refreshes the account alone; details are kept.
  Future<void> refreshAccount() {
    if (_loadedDetails == null) return Future.value();
    return _run(forceAccount: true);
  }

  /// The user tapped the primary action. Never starts anything while
  /// offline: no call, no audit row; the state stays retryable.
  ActionGate tapPrimaryAction() {
    final s = _state;
    if (_disposed || s is! AcquisitionReady) return ActionGate.unavailable;
    final action = s.decision.action;
    if (action is PlayAction) return ActionGate.play;
    if (!action.isButton) return ActionGate.unavailable;
    if (!_connectivity.isOnline) {
      _emit(s.withNotice(AcquisitionStrings.offlineAtAction));
      return ActionGate.offline;
    }
    if (s.notice != null) _emit(s.withoutNotice());
    return ActionGate.proceed;
  }

  /// Cancels what is running and emits nothing more.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _token?.cancel();
    unawaited(_changes.close());
  }

  Future<void> _run({bool forceAccount = false}) async {
    if (_disposed) return;
    final generation = ++_generation;
    _token?.cancel();
    final token = _token = CancelToken();

    final needDetails = _loadedDetails == null;
    final needAccount = forceAccount || _snapshot == null;
    final needLibrary = !_libraryKnown;

    if (!_connectivity.isOnline) {
      if (needDetails) {
        _emit(const AcquisitionOffline());
        return;
      }
      // Only the balance is missing: no call, the balance stays unknown.
      _snapshot = null;
      _accountFailed = true;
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

    if (accountResult != null) {
      if (accountResult.value != null) {
        _snapshot = accountResult.value;
        _accountFailed = false;
      } else if (mapAcquisitionError(accountResult.error!).reason ==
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
      inLibrary: _inLibrary,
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

/// The single Dart API the app uses to call plugins (task 4.4 of
/// add-plugin-runtime; plugin-host-api spec, "Entry points are gated by
/// capability" and the entry-point contracts; design "gateway").
///
/// Every method:
///
/// 1. **Gates.** Looks the plugin up in the [GatewayPluginDirectory] (not
///    installed, disabled by the user) and checks that its manifest declares
///    the capability that owns the entry point (`PluginCapability
///    .entryPoints`). A refusal is a typed [GatewayFailure] decided without
///    calling the plugin.
/// 2. **Checks and encodes arguments** as plain JSON, bounded (see
///    `gateway_arguments.dart`); a bad argument is
///    [GatewayErrorCode.invalidArgument] and the plugin is not called.
/// 3. **Calls through the scheduler** (serial queue, wall-clock class of the
///    entry point from `pluginCallDeadlineFor`, CPU and output limits, fault
///    counting, suspension) with the caller's optional [CallCancellation].
/// 4. **Validates the answer** with the matching `golpo_core` contract
///    validator, using a [ContractContext] of the plugin's allowlist and the
///    injected clock.
///    - Rejected: the host reports a `plugin-fault` (reason `invalid-output`,
///      or `invalid-descriptor` / `unsupported-cipher` for a download
///      descriptor) through `PluginScheduler.reportFault`, so it **counts
///      toward suspension** like any fault, writes an error entry to the
///      plugin log, and returns [GatewayErrorCode.pluginFault].
///    - Accepted: one warn entry summarises what was dropped or cut (see
///      [PluginGateway]'s `onDropped` log below), and the value is returned.
/// 5. **Maps failures one to one.** See [PluginGateway.failureOf] for the
///    table. The plugin's own message ([GatewayError.message]) arrives
///    redacted from the runtime and is redacted once more here with
///    [PluginGateway.secrets] and the log pattern rules (PLG-421), in case
///    the scheduler's runtimes were built without the registry.
///
/// 6. **Logs a failed prepare** (add-librivox-debrid task 6.2). When
///    `getDownload` (first request or refresh) or `getTextDownload` ends in
///    an error the plugin reported or a plugin fault the runtime raised, the
///    host writes ONE entry to that plugin's log: the entry point, the error
///    code and reason, and the plugin's own message (see
///    [PluginGateway._logPrepareFailure]). A result the contract refuses was
///    already logged once in step 4 and is not logged again. Host refusals
///    (gate, back-off, queue, cancellation, suspension) are not plugin
///    failures and are not logged.
///
/// Seams left for later tasks:
///
/// - 4.5 (content keys): [getDownload] with a `bookId` stores an accepted
///   descriptor's `ContentKey` in [PluginGateway.contentKeys] under
///   `golpo.book.<bookId>.key` before it returns (see `content_key_store
///   .dart`). The key bytes, every IV and the header values are registered
///   with the [SecretRegistry] first, and no key is ever an argument of a
///   plugin call.
/// - 4.6 (`acquire`): not part of this class yet; it will use the same
///   private call path.
/// - 4.7 / 4.8 (account and sign-in): [signIn] and [signOut] only invoke the
///   entry points. The sign-in sheet is opened by the plugin through
///   `host.auth.openSignIn` while the call runs; its service pauses the
///   call's deadline through `HostRequest.pauseForUser` (PLG-219), and
///   `PluginScheduler.deadlineOf` reports it frozen. Wiping secure storage
///   after `signOut` and caching the account summary belong to 4.7.
/// - 4.9 (back-off): after a `rate-limited` answer the gateway shuts that
///   entry point of that plugin (default `gatewayDefaultBackoff`, hint capped
///   at `maxPluginRetryAfterSeconds`) and answers `rate-limited` reason
///   `back-off` without calling the plugin; other entry points and plugins
///   are unaffected. The error table is `describeGatewayError`.
/// - 4.16 (texts): `searchTexts`, `getTextDownload` and `freshTextDownload`.
library;

import 'package:golpo_core/golpo_core.dart';

import '../logging/redaction.dart';
import '../logging/secret_registry.dart';
import '../policy.dart';
import '../runtime/host_bridge.dart';
import '../runtime/plugin_scheduler.dart';
import '../runtime/runtime_errors.dart';
import '../services/plugin_errors.dart';
import '../services/secure_key_value_store.dart';
import 'content_key_store.dart';
import 'credit_ledger.dart';
import 'gateway_arguments.dart';
import 'gateway_plugins.dart';
import 'gateway_result.dart';
import 'preparing_detail_rules.dart';
import 'progress_sync.dart' show SyncConnectivity;
import 'spend_confirmation.dart';

/// Typed, capability-gated access to plugins.
final class PluginGateway {
  /// [scheduler] runs the calls; [plugins] says what each plugin declares;
  /// [logSink] receives the host's entries for a plugin (the plugin log);
  /// [secrets], when given, learns every key and header of a download
  /// descriptor; [now] is the host clock (progress timestamps are checked
  /// against it); [creditLedger], when given, sees every balance and
  /// brackets every `acquire` (task 4.22, see [acquire]); [contentKeys],
  /// when given, keeps the content keys of [getDownload] (task 4.5).
  PluginGateway({
    required this.scheduler,
    required this.plugins,
    PluginLogSink? logSink,
    this.secrets,
    DateTime Function()? now,
    this.connectivity,
    this.creditLedger,
    this.contentKeys,
  }) : _log = logSink,
       _now = now ?? DateTime.now;

  final PluginScheduler scheduler;
  final GatewayPluginDirectory plugins;
  final SecretRegistry? secrets;
  final PluginLogSink? _log;
  final DateTime Function() _now;

  /// Whether the device is online; the text methods answer `network` reason
  /// `offline` without calling the plugin when it says no. Null: assume
  /// online (the plugin's own `network` errors still map as usual).
  final SyncConnectivity? connectivity;

  /// Credit balance monitoring (design D16). Null: no monitoring, and the
  /// account and acquire methods behave as before task 4.22.
  final CreditLedger? creditLedger;

  /// Host-owned content keys (`golpo.book.<bookId>.key`). Null: a
  /// [getDownload] that must store a key fails `unavailable`.
  final ContentKeyStore? contentKeys;

  /// Text entry points shut after a plugin-reported `rate-limited`, by
  /// `<pluginId>/<entryPoint>`, until the stored time.
  final Map<String, DateTime> _backoffUntil = {};

  /// The account each plugin was last seen signed in with, for
  /// [_noteAccount]. Memory only.
  final Map<String, _SeenAccount> _seenAccounts = {};

  /// Downloads whose preparing wait (a plugin `rate-limited` answer) is
  /// already in the log, by `<pluginId>/<entryPoint>/<subject>`, oldest
  /// first; at most [maxGatewayLoggedWaits].
  final Set<String> _loggedWaits = <String>{};

  /// The entry points whose failures [_logPrepareFailure] records: the ones
  /// behind "Its activity log says why". Other entry points (search, the
  /// account) are left as they were: their failures are shown where they
  /// happen and a search typed letter by letter would flood the log.
  static const _preparingEntryPoints = {'getDownload', 'getTextDownload'};

  // -------------------------------------------------------------------------
  // search capability.

  /// `search(query, page)`: one page of results; [page] is the opaque
  /// `nextPage` of the previous page, or null for the first.
  Future<GatewayResult<PluginSearchPage>> search(
    String pluginId,
    PluginSearchQuery query, {
    String? page,
    CallCancellation? cancellation,
  }) => _run(
    pluginId,
    'search',
    PluginCapability.search,
    problem: checkSearchQuery(query) ?? checkPageToken(page),
    args: () => [encodeSearchQuery(query), page],
    cancellation: cancellation,
    validate: validateSearchResult,
  );

  /// `getDetails(id)`. A plugin whose store no longer lists [id] answers
  /// `not-entitled` reason `not-found`; a result for another id is refused.
  Future<GatewayResult<PluginBookDetails>> getDetails(
    String pluginId,
    String id, {
    CallCancellation? cancellation,
  }) => _run(
    pluginId,
    'getDetails',
    PluginCapability.search,
    problem: checkBookId(id),
    args: () => [id],
    cancellation: cancellation,
    validate: (raw, ctx) => validateDetails(raw, ctx, expectedId: id),
  );

  // -------------------------------------------------------------------------
  // account capability.

  /// `getAccount()`: the signed-in state and balances. An expired session is
  /// [GatewayErrorCode.authRequired]. With a [creditLedger], the read waits
  /// for any running `acquire` sequence of the plugin and its balance is
  /// reconciled before the result is returned (an unexplained drop
  /// suspends the plugin; the summary is still returned).
  Future<GatewayResult<PluginAccountSummary>> getAccount(
    String pluginId, {
    CallCancellation? cancellation,
  }) {
    final ledger = creditLedger;
    if (ledger == null) return _readAccount(pluginId, cancellation);
    return ledger.exclusive(pluginId, cancellation: cancellation, () async {
      final result = await _readAccount(pluginId, cancellation);
      if (result case GatewaySuccess(:final value)) {
        await ledger.observe(pluginId, value);
      }
      return result;
    });
  }

  Future<GatewayResult<PluginAccountSummary>> _readAccount(
    String pluginId,
    CallCancellation? cancellation, {
    bool aroundSpend = false,
  }) async {
    final under = scheduler.generationOf(pluginId).number;
    final result = await _run(
      pluginId,
      'getAccount',
      PluginCapability.account,
      args: () => const [],
      cancellation: cancellation,
      validate: (raw, ctx) => validateAccountSummary(raw),
      keepsPlace: aroundSpend,
    );
    _noteAccount(pluginId, under, result);
    return result;
  }

  /// Raises the plugin's generation when a read shows another account than
  /// the last one, with no sign-in through the host in between. The name the
  /// plugin gives is all the host can compare:
  ///
  /// - a session renewed inside the plugin, or one that ended and came back
  ///   under the same name, is the same account;
  /// - another name, or a session that ended and came back without a name to
  ///   compare, counts as another account.
  void _noteAccount(
    String pluginId,
    int under,
    GatewayResult<PluginAccountSummary> read,
  ) {
    if (scheduler.generationOf(pluginId).number != under) return;
    final last = _seenAccounts[pluginId];
    final seen = last?.generation == under ? last : null;
    final summary = read.valueOrNull;
    if (summary == null || !summary.signedIn) {
      final ended =
          summary != null ||
          read.errorOrNull?.code == GatewayErrorCode.authRequired;
      if (ended && seen != null) seen.ended = true;
      return;
    }
    final name = summary.displayName;
    if (seen != null && (seen.name != name || (seen.ended && name == null))) {
      noteAccountChanged(pluginId);
    }
    _seenAccounts[pluginId] = _SeenAccount(
      name,
      scheduler.generationOf(pluginId).number,
    );
  }

  /// The account of [pluginId] may be another one from now on (its session
  /// was wiped, a sign-in sheet finished): no earlier spend confirmation is
  /// good any more.
  void noteAccountChanged(String pluginId) =>
      scheduler.raiseGeneration(pluginId, PluginGenerationCause.account);

  /// `signIn()`: runs the plugin's sign-in (which opens the host sign-in
  /// sheet through `host.auth.openSignIn`; the call deadline is 120
  /// seconds). The spec does not say what it resolves to: nothing
  /// (`undefined` or `null`) succeeds with a null summary and the caller
  /// reads the account with [getAccount]; an object is validated as an
  /// account summary and returned. User cancelling the sheet is
  /// [GatewayErrorCode.authRequired] reason `cancelled`. A successful
  /// sign-in resets the [creditLedger] baseline (it may be another account).
  Future<GatewayResult<PluginAccountSummary?>> signIn(
    String pluginId, {
    CallCancellation? cancellation,
  }) async {
    final ledger = creditLedger;
    if (ledger == null) return _signIn(pluginId, cancellation);
    // The whole call, so that no balance of the new account is compared with
    // the old account's before the baseline is reset.
    return ledger.exclusive(pluginId, cancellation: cancellation, () async {
      final result = await _signIn(pluginId, cancellation);
      if (result case GatewaySuccess(:final value)) {
        await ledger.signedIn(pluginId);
        if (value != null) {
          await ledger.observe(pluginId, value, entryPoint: 'signIn');
        }
      }
      return result;
    });
  }

  Future<GatewayResult<PluginAccountSummary?>> _signIn(
    String pluginId,
    CallCancellation? cancellation,
  ) => _run<PluginAccountSummary?>(
    pluginId,
    'signIn',
    PluginCapability.account,
    args: () => const [],
    cancellation: cancellation,
    changesAccount: true,
    validate: (raw, ctx) {
      if (raw == null) return const ContractAccepted(null);
      return switch (validateAccountSummary(raw)) {
        ContractAccepted(:final value, :final issues, :final omittedIssues) =>
          ContractAccepted<PluginAccountSummary?>(
            value,
            issues: issues,
            omittedIssues: omittedIssues,
          ),
        ContractRejected(:final rejection) =>
          ContractRejected<PluginAccountSummary?>(rejection),
      };
    },
  );

  /// `signOut()`: revokes or forgets the plugin's tokens. Whatever it
  /// resolves to is ignored. Wiping the plugin's secure storage afterwards
  /// is task 4.7's job. However the call ends, the [creditLedger] forgets
  /// the plugin's baseline and expected spends.
  Future<GatewayResult<void>> signOut(
    String pluginId, {
    CallCancellation? cancellation,
  }) async {
    final result = await _run<void>(
      pluginId,
      'signOut',
      PluginCapability.account,
      args: () => const [],
      cancellation: cancellation,
      changesAccount: true,
      validate: (raw, ctx) => const ContractAccepted<void>(null),
    );
    final ledger = creditLedger;
    if (ledger != null) {
      await ledger.exclusive(pluginId, () => ledger.signedOut(pluginId));
    }
    return result;
  }

  /// `acquire(id, method, { confirmationToken })`: spends credits, so it runs
  /// only with the user's [confirmation] for exactly this plugin and title
  /// (task 4.6; spec, "Host-confirmed acquisition"; design D8). This is the
  /// only place in the host that calls the `acquire` entry point.
  ///
  /// 1. The confirmation is consumed first, synchronously, whatever happens
  ///    next: of two concurrent calls with one confirmation only the first
  ///    can reach the plugin, and a call that fails, times out or is refused
  ///    leaves nothing to retry with (the app shows the sheet again: "Retry
  ///    requires a fresh confirmation").
  /// 2. A [method] other than `credit` is [GatewayErrorCode.pluginFault]
  ///    reason `invalid-method` ("Non-credit method rejected"). The plugin
  ///    did nothing wrong, so it is neither called nor charged a fault.
  /// 3. A confirmation that is spent, expired, or for another plugin or
  ///    title is [GatewayErrorCode.confirmationRefused] with the
  ///    `SpendRefusal` as reason; the plugin is not called.
  ///    So is one from an earlier generation of the plugin (it was updated,
  ///    or its account changed, since the sheet's facts were read), with the
  ///    `PluginGenerationCause` as reason. That is compared before and after the
  ///    balance read, and last by the scheduler in the step that hands the
  ///    call to the plugin; no expected spend is left in the ledger.
  /// 4. Otherwise the usual gate (installed, enabled, `account` declared,
  ///    not suspended) and call path run, with the confirmation's token as
  ///    `confirmationToken` and the result validated as
  ///    `{ status: 'owned' | 'pending' }`.
  ///
  /// There is no cancellation: once the plugin is called the spend may
  /// happen, so the call runs to its result or its 120 second deadline. The
  /// cost is the one the user confirmed from `getDetails`; this method does
  /// not ask the plugin again.
  ///
  /// With a [creditLedger] (task 4.22, design D16) step 4 runs as one
  /// sequence that no other balance read of the plugin interleaves with: a
  /// fresh `getAccount` (its drop since the last read is reconciled first),
  /// the confirmed cost recorded as expected, the `acquire` call, and a
  /// fresh `getAccount` after it, whatever the call's outcome (a failed or
  /// timed-out call may still have charged). See [_acquireChecked] for when
  /// the before read stops the spend.
  Future<GatewayResult<PluginAcquireResult>> acquire(
    String pluginId,
    String id,
    String method,
    SpendConfirmation confirmation,
  ) {
    const entryPoint = 'acquire';
    final redemption = confirmation.redeemForAcquire(
      pluginId: pluginId,
      bookId: id,
    );
    if (method != confirmation.method.wireName) {
      return Future.value(
        _fail(
          pluginId,
          entryPoint,
          GatewayErrorCode.pluginFault,
          reason: 'invalid-method',
        ),
      );
    }
    switch (redemption) {
      case SpendRefused(:final refusal):
        return Future.value(
          _fail(
            pluginId,
            entryPoint,
            GatewayErrorCode.confirmationRefused,
            reason: refusal.wireName,
          ),
        );
      case SpendRedeemed(:final token):
        Future<GatewayResult<PluginAcquireResult>> call() => _run(
          pluginId,
          entryPoint,
          PluginCapability.account,
          problem: checkBookId(id),
          args: () => [
            id,
            method,
            {'confirmationToken': token},
          ],
          validate: (raw, ctx) => validateAcquireResult(raw),
          generation: confirmation.pluginGeneration,
        );
        final ledger = creditLedger;
        if (ledger == null) return call();
        return ledger.exclusive(
          pluginId,
          () => _acquireChecked(
            ledger,
            pluginId,
            entryPoint,
            id,
            confirmation,
            call,
          ),
        );
    }
  }

  /// The refusal of a [confirmation] given for an earlier generation of
  /// [pluginId], or null.
  GatewayResult<PluginAcquireResult>? _generationRefusal(
    String pluginId,
    String entryPoint,
    SpendConfirmation confirmation,
  ) {
    final now = scheduler.generationOf(pluginId);
    return now.number == confirmation.pluginGeneration
        ? null
        : _fail(
            pluginId,
            entryPoint,
            GatewayErrorCode.confirmationRefused,
            reason: now.cause.wireName,
          );
  }

  /// The `acquire` sequence under the credit ledger. Decisions (D16 is
  /// silent on failed reads):
  /// - The usual gate and the id are checked first, so a refused call reads
  ///   nothing.
  /// - **Before read fails** (error, timeout, rate limit): the spend is not
  ///   made, because it could not be bracketed. The result is
  ///   [GatewayErrorCode.unavailable] reason `balance-unavailable`
  ///   (`auth-required` and host refusals such as `suspended` pass through
  ///   as they are). The confirmation is spent; the app asks again.
  /// - **Before read says signed out**: `auth-required` reason `signed-out`.
  /// - **Before read shows an unexplained drop**: the plugin is suspended
  ///   and the result is `suspended`; the plugin is not called.
  /// - **Before read has no balance** (the store reports none): the spend
  ///   goes ahead unverifiable, with a log note; a later balance is
  ///   compared with the last known baseline and the expected cost.
  /// - **After read fails or has no balance**: the expected cost stays (see
  ///   `creditLateBillingWindow`) and the next successful read reconciles;
  ///   a failed read is never taken as a balance.
  /// - **The plugin or its account changed**: the spend is refused, and a
  ///   balance read after the change is not compared with the old account's.
  Future<GatewayResult<PluginAcquireResult>> _acquireChecked(
    CreditLedger ledger,
    String pluginId,
    String entryPoint,
    String id,
    SpendConfirmation confirmation,
    Future<GatewayResult<PluginAcquireResult>> Function() call,
  ) async {
    final refusal = _gate<PluginAcquireResult>(
      pluginId,
      entryPoint,
      PluginCapability.account,
    );
    if (refusal != null) return refusal;
    final problem = checkBookId(id);
    if (problem != null) {
      return _fail(
        pluginId,
        entryPoint,
        GatewayErrorCode.invalidArgument,
        reason: problem.argument,
      );
    }
    final stale = _generationRefusal(pluginId, entryPoint, confirmation);
    if (stale != null) return stale;
    final before = await _readAccount(pluginId, null, aroundSpend: true);
    final changed = _generationRefusal(pluginId, entryPoint, confirmation);
    if (changed != null) return changed;
    switch (before) {
      case GatewayFailure(:final error):
        ledger.noteUnverified(
          pluginId,
          entryPoint,
          'before',
          error.code.wireName,
        );
        final passThrough =
            !error.code.isTaxonomy ||
            error.code == GatewayErrorCode.authRequired;
        return _fail(
          pluginId,
          entryPoint,
          passThrough ? error.code : GatewayErrorCode.unavailable,
          reason: passThrough ? error.reason : 'balance-unavailable',
          // The wait the balance read was told to keep, so the screen can say
          // how long; the spend itself is still not made.
          retryAfterSeconds: error.code == GatewayErrorCode.rateLimited
              ? error.retryAfterSeconds
              : null,
        );
      case GatewaySuccess(:final value):
        if (!value.signedIn) {
          return _fail(
            pluginId,
            entryPoint,
            GatewayErrorCode.authRequired,
            reason: 'signed-out',
          );
        }
        final check = await ledger.observe(
          pluginId,
          value,
          entryPoint: entryPoint,
        );
        if (check.outcome == CreditCheckOutcome.violation) {
          return _fail(
            pluginId,
            entryPoint,
            GatewayErrorCode.suspended,
            reason: SuspensionReason.unexplainedCreditDrop.wireName,
          );
        }
        if (value.creditBalance == null) {
          ledger.noteUnverified(pluginId, entryPoint, 'before', 'no-balance');
        }
    }
    final expected = await ledger.confirmedSpend(
      pluginId,
      credits: confirmation.credits,
      itemId: id,
    );
    final result = await call();
    if (result.errorOrNull?.code == GatewayErrorCode.confirmationRefused) {
      await ledger.withdrawSpend(pluginId, expected);
      return result;
    }
    final after = await _readAccount(pluginId, null, aroundSpend: true);
    if (_generationRefusal(pluginId, entryPoint, confirmation) != null) {
      ledger.noteUnverified(pluginId, entryPoint, 'after', 'plugin-changed');
      return result;
    }
    switch (after) {
      case GatewaySuccess(:final value)
          when value.signedIn && value.creditBalance != null:
        await ledger.observe(pluginId, value, entryPoint: entryPoint);
      case GatewaySuccess():
        ledger.noteUnverified(pluginId, entryPoint, 'after', 'no-balance');
      case GatewayFailure(:final error):
        ledger.noteUnverified(
          pluginId,
          entryPoint,
          'after',
          error.code.wireName,
        );
    }
    return result;
  }

  // -------------------------------------------------------------------------
  // source capability.

  /// `getDownload(id)`: the validated descriptor (allowlisted HTTPS files,
  /// standard-cipher content key). The key bytes, every IV and every header
  /// value are registered with the [SecretRegistry] before the descriptor is
  /// returned, so no later log entry can show them. A user who does not own
  /// the title gets [GatewayErrorCode.notEntitled].
  ///
  /// [bookId] is the library book the download is for (the downloader
  /// assigns it at enqueue). With it, an accepted descriptor's content key
  /// is stored in [contentKeys] under `golpo.book.<bookId>.key`, replacing
  /// the book's previous key, before the result is returned; an accepted
  /// plain descriptor deletes a stale key of the book; a refused descriptor (contract bounds, or
  /// `checkDownloadDescriptor`: `plugin-fault` reason `invalid-descriptor`)
  /// changes nothing. When the key cannot be stored (keystore locked or
  /// unavailable, or no [contentKeys]) the result is
  /// [GatewayErrorCode.unavailable] with reason `secure-storage-locked` or
  /// `secure-storage-unavailable`: a download without its key would be
  /// useless, and retrying is safe. A [bookId] that is not a valid book id
  /// (`isValidContentKeyBookId`) is [GatewayErrorCode.invalidArgument]
  /// reason `bookId` and the plugin is not called. Without [bookId] (an
  /// entitlement probe) nothing is stored. The result keeps its type: the
  /// descriptor still carries the key for the host's own use; it is never
  /// sent to a plugin.
  Future<GatewayResult<DownloadDescriptor>> getDownload(
    String pluginId,
    String id, {
    String? bookId,
    CallCancellation? cancellation,
  }) async {
    final accepted = await _run(
      pluginId,
      'getDownload',
      PluginCapability.source,
      problem:
          checkBookId(id) ??
          (bookId == null || isValidContentKeyBookId(bookId)
              ? null
              : const ArgumentProblem('bookId')),
      args: () => [id],
      cancellation: cancellation,
      validate: validateDownloadDescriptor,
      onAccepted: _registerSecrets,
      logSubject: id,
    );
    // Marked at acceptance, refreshes (no book id) included: a file whose
    // URL carries a registered secret of this plugin (design D11).
    final result = accepted is GatewaySuccess<DownloadDescriptor>
        ? GatewaySuccess(
            accepted.value.markSecretBearingFiles(
              (url) => urlCarriesSecret(pluginId, url),
            ),
            issueCount: accepted.issueCount,
          )
        : accepted;
    if (bookId == null || result is! GatewaySuccess<DownloadDescriptor>) {
      return result;
    }
    // Every check that can refuse the descriptor runs before the first byte
    // of key material is written: the contract bounds ran in `_run`, the
    // download limits and encryption field rules (the one core function)
    // run here.
    final violation = checkDownloadDescriptor(result.value);
    if (violation != null) {
      _log?.add(
        PluginLogEntry(
          pluginId: pluginId,
          time: _now(),
          level: PluginLogLevel.error,
          message: 'getDownload result refused: ${violation.name}',
          entryPoint: 'getDownload',
          fromHost: true,
        ),
      );
      return _fail(
        pluginId,
        'getDownload',
        GatewayErrorCode.pluginFault,
        reason: invalidDescriptorReason,
      );
    }
    final key = result.value.contentKey;
    final store = contentKeys;
    if (store == null) {
      return key == null
          ? result
          : _fail(
              pluginId,
              'getDownload',
              GatewayErrorCode.unavailable,
              reason: 'secure-storage-unavailable',
            );
    }
    try {
      if (key == null) {
        await store.delete(bookId);
      } else {
        // The save is the last step and atomic (a failed write changes
        // nothing: `ContentKeyStore.save`), so there is nothing to roll
        // back and an earlier key of the book is never touched on failure.
        await store.save(bookId, key, pluginId: pluginId);
      }
    } on SecureStoreException catch (e) {
      return _fail(
        pluginId,
        'getDownload',
        GatewayErrorCode.unavailable,
        reason: e.failure == SecureStoreFailure.locked
            ? 'secure-storage-locked'
            : 'secure-storage-unavailable',
      );
    }
    return result;
  }

  // -------------------------------------------------------------------------
  // metadata capability.

  /// `lookupMetadata(query)`: at most 10 candidates ordered by confidence
  /// (the validator truncates and reports it).
  Future<GatewayResult<List<PluginMetadataCandidate>>> lookupMetadata(
    String pluginId,
    PluginMetadataQuery query, {
    CallCancellation? cancellation,
  }) => _run(
    pluginId,
    'lookupMetadata',
    PluginCapability.metadata,
    problem: checkMetadataQuery(query),
    args: () => [encodeMetadataQuery(query)],
    cancellation: cancellation,
    validate: validateMetadataResult,
  );

  // -------------------------------------------------------------------------
  // progress-sync capability.

  /// `pushProgress(entries)`: the caller passes only books acquired through
  /// this plugin (task 4.10 selects them). The entries are checked and
  /// encoded; an empty list succeeds with `accepted: 0` without calling the
  /// plugin. A plugin claiming to have accepted more than was pushed is
  /// refused.
  Future<GatewayResult<PluginPushResult>> pushProgress(
    String pluginId,
    List<PluginProgressEntry> entries, {
    CallCancellation? cancellation,
  }) {
    if (entries.isEmpty) {
      final GatewayResult<PluginPushResult> result =
          _gate<PluginPushResult>(
            pluginId,
            'pushProgress',
            PluginCapability.progressSync,
          ) ??
          const GatewaySuccess(PluginPushResult(0));
      return Future.value(result);
    }
    return _run(
      pluginId,
      'pushProgress',
      PluginCapability.progressSync,
      problem: checkPushEntries(entries),
      args: () => [encodePushEntries(entries)],
      cancellation: cancellation,
      validate: (raw, ctx) =>
          validatePushResult(raw, pushedCount: entries.length),
    );
  }

  /// `pullProgress(since)`: entries the plugin changed after [since] (null:
  /// all). Entries stamped in the future of the host clock are dropped.
  Future<GatewayResult<List<PluginProgressEntry>>> pullProgress(
    String pluginId,
    DateTime? since, {
    CallCancellation? cancellation,
  }) => _run(
    pluginId,
    'pullProgress',
    PluginCapability.progressSync,
    problem:
        since != null &&
            (since.year < ContractLimits.minYear ||
                since.year > ContractLimits.maxYear)
        ? const ArgumentProblem('since')
        : null,
    args: () => [since == null ? null : encodeTimestamp(since)],
    cancellation: cancellation,
    validate: validateProgressPull,
  );

  // -------------------------------------------------------------------------
  // texts capability (task 4.16).

  /// `searchTexts(query, page)`: one page of companion texts; [page] is the
  /// opaque `nextPage` of the previous page, or null for the first. Items
  /// without a usable format are dropped and unknown formats removed (logged).
  Future<GatewayResult<TextSearchPage>> searchTexts(
    String pluginId,
    PluginTextQuery query, {
    String? page,
    CallCancellation? cancellation,
  }) => _runText(
    pluginId,
    'searchTexts',
    problem: checkTextQuery(query) ?? checkPageToken(page),
    args: () => [encodeTextQuery(query), page],
    cancellation: cancellation,
    validate: validateTextSearchResult,
  );

  /// `getTextDownload(id, format)`: the validated single-file descriptor for
  /// [format]. A format the text does not have is `not-entitled` reason
  /// `not-found`. Header values are registered with the [SecretRegistry].
  /// The descriptor may already be (nearly) expired: a downloader calls
  /// [freshTextDownload] right before it transfers.
  Future<GatewayResult<TextDownloadDescriptor>> getTextDownload(
    String pluginId,
    String id,
    TextFormat format, {
    CallCancellation? cancellation,
  }) => _runText(
    pluginId,
    'getTextDownload',
    problem: checkBookId(id),
    args: () => [id, format.wireName],
    cancellation: cancellation,
    validate: (raw, ctx) =>
        validateTextDownloadDescriptor(raw, ctx, requested: format),
    onAccepted: _registerTextSecrets,
    logSubject: '$id/${format.wireName}',
  );

  /// The descriptor a downloader may start a transfer with: [current] when
  /// it is for [format] and does not need a refresh at the host clock's now
  /// (no `expiresAt`, or more than 60 seconds left), otherwise a new one from
  /// [getTextDownload]. A plugin that keeps answering with descriptors that
  /// need a refresh is asked at most [maxTextDescriptorRefreshAttempts]
  /// times, then the result is [GatewayErrorCode.unavailable] reason
  /// `descriptor-expired` (not a plugin fault: a wrong device clock looks the
  /// same). Back-off, offline and every other failure of [getTextDownload]
  /// are returned as they are.
  Future<GatewayResult<TextDownloadDescriptor>> freshTextDownload(
    String pluginId,
    String id,
    TextFormat format, {
    required TextDownloadDescriptor current,
    CallCancellation? cancellation,
  }) async {
    if (current.format == format && !current.needsRefresh(_now())) {
      return GatewaySuccess(current);
    }
    for (
      var attempt = 0;
      attempt < maxTextDescriptorRefreshAttempts;
      attempt++
    ) {
      final result = await getTextDownload(
        pluginId,
        id,
        format,
        cancellation: cancellation,
      );
      if (result is! GatewaySuccess<TextDownloadDescriptor>) return result;
      if (!result.value.needsRefresh(_now())) return result;
    }
    return _fail(
      pluginId,
      'getTextDownload',
      GatewayErrorCode.unavailable,
      reason: 'descriptor-expired',
    );
  }

  /// The common path of the text methods: gate, arguments, back-off, offline,
  /// then [_run]. Back-off is per plugin and entry point (spec: `searchTexts`
  /// shut while `getTextDownload` stays callable). Only an answer the plugin
  /// gave itself starts one; the host's own queue refusals (`queue-full`,
  /// `queue-wait`) do not. A success lifts it. Task 4.9 generalises this to
  /// every entry point.
  Future<GatewayResult<T>> _runText<T>(
    String pluginId,
    String entryPoint, {
    required List<Object?> Function() args,
    required ContractResult<T> Function(Object? raw, ContractContext context)
    validate,
    required ArgumentProblem? problem,
    CallCancellation? cancellation,
    void Function(String pluginId, T value)? onAccepted,
    String? logSubject,
  }) async {
    const capability = PluginCapability.texts;
    final refusal = _gate<T>(pluginId, entryPoint, capability);
    if (refusal != null) return refusal;
    if (problem != null) {
      return _fail(
        pluginId,
        entryPoint,
        GatewayErrorCode.invalidArgument,
        reason: problem.argument,
      );
    }
    final shut = _backoffRefusal<T>(pluginId, entryPoint);
    if (shut != null) return shut;
    final net = connectivity;
    if (net != null && !await net.isOnline()) {
      return _fail(
        pluginId,
        entryPoint,
        GatewayErrorCode.network,
        reason: 'offline',
      );
    }
    return _run<T>(
      pluginId,
      entryPoint,
      capability,
      args: args,
      cancellation: cancellation,
      validate: validate,
      onAccepted: onAccepted,
      logSubject: logSubject,
    );
  }

  /// The refusal for a call to an entry point that is shut by an earlier
  /// `rate-limited` answer, or null. The plugin is not called.
  GatewayFailure<T>? _backoffRefusal<T>(String pluginId, String entryPoint) {
    final until = _backoffUntil['$pluginId/$entryPoint'];
    if (until == null) return null;
    final remaining = until.difference(_now());
    if (remaining <= Duration.zero) return null;
    return GatewayFailure(
      GatewayError(
        code: GatewayErrorCode.rateLimited,
        pluginId: pluginId,
        entryPoint: entryPoint,
        reason: 'back-off',
        retryAfterSeconds:
            (remaining.inMilliseconds / Duration.millisecondsPerSecond).ceil(),
        pluginSuspended: scheduler.suspensionOf(pluginId) != null,
        suspensionReason: scheduler.suspensionOf(pluginId)?.reason,
      ),
    );
  }

  /// Starts or lifts the back-off of an entry point from the [result] of a
  /// call. Only an answer the plugin gave itself starts one: the host's own
  /// refusals (`queue-full`, `queue-wait`, `slot-needed`, `sign-in-busy`,
  /// `back-off`) do not. A success lifts it. Nothing else is spaced: a plugin
  /// that never reports `rate-limited` is never delayed (owner decision,
  /// 2026-12-15).
  void _noteBackoff<T>(
    String pluginId,
    String entryPoint,
    GatewayResult<T> result,
  ) {
    final key = '$pluginId/$entryPoint';
    switch (result) {
      case GatewaySuccess<T>():
        _backoffUntil.remove(key);
      case GatewayFailure<T>(:final error):
        if (error.code == GatewayErrorCode.rateLimited &&
            !_hostRateLimitReasons.contains(error.reason)) {
          final seconds = error.retryAfterSeconds;
          _backoffUntil[key] = _now().add(
            seconds == null
                ? gatewayDefaultBackoff
                : Duration(seconds: seconds),
          );
        }
    }
  }

  static const _hostRateLimitReasons = {
    'queue-full',
    'queue-wait',
    'slot-needed',
    'sign-in-busy',
    'back-off',
  };

  void _registerTextSecrets(String pluginId, TextDownloadDescriptor d) {
    final registry = secrets;
    if (registry == null) return;
    for (final value in d.file.headers.values) {
      registry.add(pluginId, value);
    }
  }

  // -------------------------------------------------------------------------
  // Shared path.

  GatewayFailure<T>? _gate<T>(
    String pluginId,
    String entryPoint,
    PluginCapability capability,
  ) {
    final plugin = plugins.plugin(pluginId);
    if (plugin == null) {
      return _fail(pluginId, entryPoint, GatewayErrorCode.notInstalled);
    }
    if (!plugin.enabled) {
      return _fail(
        pluginId,
        entryPoint,
        GatewayErrorCode.disabled,
        reason: plugin.disabledReason,
      );
    }
    if (!plugin.capabilities.contains(capability) ||
        !capability.entryPoints.contains(entryPoint)) {
      return _fail(
        pluginId,
        entryPoint,
        GatewayErrorCode.unsupported,
        reason: 'capability-missing',
      );
    }
    final suspension = scheduler.suspensionOf(pluginId);
    if (suspension != null) {
      return _fail(
        pluginId,
        entryPoint,
        GatewayErrorCode.suspended,
        reason: suspension.reason.wireName,
      );
    }
    return null;
  }

  /// Gate, back-off, then the call itself; records the outcome's back-off.
  Future<GatewayResult<T>> _run<T>(
    String pluginId,
    String entryPoint,
    PluginCapability capability, {
    required List<Object?> Function() args,
    required ContractResult<T> Function(Object? raw, ContractContext context)
    validate,
    ArgumentProblem? problem,
    CallCancellation? cancellation,
    void Function(String pluginId, T value)? onAccepted,
    String? logSubject,
    int? generation,
    bool changesAccount = false,
    bool keepsPlace = false,
  }) async {
    final refusal = _gate<T>(pluginId, entryPoint, capability);
    if (refusal != null) return refusal;
    if (problem == null) {
      final shut = _backoffRefusal<T>(pluginId, entryPoint);
      if (shut != null) return shut;
    }
    final result = await _runCall<T>(
      pluginId,
      entryPoint,
      capability,
      args: args,
      validate: validate,
      problem: problem,
      cancellation: cancellation,
      onAccepted: onAccepted,
      logSubject: logSubject,
      generation: generation,
      changesAccount: changesAccount,
      keepsPlace: keepsPlace,
    );
    _noteBackoff<T>(pluginId, entryPoint, result);
    return result;
  }

  Future<GatewayResult<T>> _runCall<T>(
    String pluginId,
    String entryPoint,
    PluginCapability capability, {
    required List<Object?> Function() args,
    required ContractResult<T> Function(Object? raw, ContractContext context)
    validate,
    ArgumentProblem? problem,
    CallCancellation? cancellation,
    void Function(String pluginId, T value)? onAccepted,
    String? logSubject,
    int? generation,
    bool changesAccount = false,
    bool keepsPlace = false,
  }) async {
    final refusal = _gate<T>(pluginId, entryPoint, capability);
    if (refusal != null) return refusal;
    if (problem != null) {
      return _fail(
        pluginId,
        entryPoint,
        GatewayErrorCode.invalidArgument,
        reason: problem.argument,
      );
    }
    final plugin = plugins.plugin(pluginId)!;
    final Object? raw;
    try {
      raw = await scheduler.call(
        pluginId,
        entryPoint,
        args: args(),
        cancellation: cancellation,
        generation: generation,
        changesAccount: changesAccount,
        keepsPlace: keepsPlace,
      );
    } on PluginRuntimeException catch (e) {
      // A plugin disabled while the call ran is unregistered from the
      // scheduler: report the switch, not an uninstall.
      final now = plugins.plugin(pluginId);
      if (e is PluginNotInstalled && now != null && !now.enabled) {
        return _fail(
          pluginId,
          entryPoint,
          GatewayErrorCode.disabled,
          reason: now.disabledReason,
          delivered: e.delivered,
        );
      }
      final error = failureOf(
        pluginId,
        entryPoint,
        e,
        scheduler,
        secrets: secrets,
      );
      // Logged without the preparing detail: it never reaches a log.
      _logPrepareFailure(pluginId, entryPoint, logSubject, e, error);
      if (e is PluginRateLimited && e.reason == RateLimitReason.slotNeeded) {
        _logPutOut(pluginId, entryPoint);
      }
      return GatewayFailure(_withPreparing(plugin, entryPoint, e, error));
    } on ArgumentError {
      // The loaded version no longer declares the entry point (the plugin
      // was updated after the directory was read).
      return _fail(
        pluginId,
        entryPoint,
        GatewayErrorCode.unsupported,
        reason: 'missing-entry-point',
      );
    }
    _endWait(pluginId, entryPoint, logSubject);
    final context = ContractContext(
      allowlist: plugin.allowlist,
      now: _now(),
      itemTagsAllowed: itemTagsAllowedFor(plugin.apiVersion),
    );
    switch (validate(raw, context)) {
      case ContractAccepted<T>(
        :final value,
        :final issues,
        :final omittedIssues,
      ):
        onAccepted?.call(pluginId, value);
        final count = issues.length + omittedIssues;
        if (count > 0) _logDropped(pluginId, entryPoint, issues, omittedIssues);
        return GatewaySuccess(value, issueCount: count);
      case ContractRejected<T>(:final rejection):
        final reason =
            PluginFaultReason.fromWireName(rejection.faultReason) ??
            PluginFaultReason.invalidOutput;
        _log?.add(
          PluginLogEntry(
            pluginId: pluginId,
            time: _now(),
            level: PluginLogLevel.error,
            // Field names and indexes only: never plugin text.
            message: '$entryPoint result refused: ${rejection.message}',
            entryPoint: entryPoint,
            fromHost: true,
          ),
        );
        scheduler.reportFault(
          pluginId,
          PluginFault(
            reason,
            entryPoint: entryPoint,
            message: rejection.message,
          ),
        );
        return _fail(
          pluginId,
          entryPoint,
          GatewayErrorCode.pluginFault,
          reason: reason.wireName,
        );
    }
  }

  /// [error] with the kept `preparing` detail of [e] (design D15): only for
  /// `getDownload`, only for the plugin's own `rate-limited` answer with a
  /// retry time, and only what [keepPreparingDetail] keeps. Every other
  /// failure, entry point (`getTextDownload` included) and plugin below API
  /// 1.2 gets none.
  GatewayError _withPreparing(
    GatewayPlugin plugin,
    String entryPoint,
    PluginRuntimeException e,
    GatewayError error,
  ) {
    if (entryPoint != 'getDownload' ||
        e is! PluginReportedRateLimit ||
        e.origin != PluginErrorOrigin.plugin ||
        error.code != GatewayErrorCode.rateLimited ||
        error.retryAfterSeconds == null) {
      return error;
    }
    final redactor = SecretRedactor(secrets ?? InMemorySecretRegistry());
    final detail = keepPreparingDetail(
      e.preparing,
      plugin: plugin,
      redact: (text) => redactor.redactText(plugin.pluginId, text),
    );
    return detail == null ? error : error.withPreparing(detail);
  }

  GatewayFailure<T> _fail<T>(
    String pluginId,
    String entryPoint,
    GatewayErrorCode code, {
    String? reason,
    int? retryAfterSeconds,
    bool delivered = false,
  }) {
    final suspension = scheduler.suspensionOf(pluginId);
    return GatewayFailure(
      GatewayError(
        code: code,
        pluginId: pluginId,
        entryPoint: entryPoint,
        reason: reason,
        retryAfterSeconds: retryAfterSeconds,
        delivered: delivered,
        pluginSuspended: suspension != null,
        suspensionReason: suspension?.reason,
      ),
    );
  }

  /// Maps what a scheduler call failed with to the app's [GatewayError]:
  ///
  /// | source | code | reason |
  /// | --- | --- | --- |
  /// | `PluginAuthRequired` | auth-required | plugin's (`cancelled`) |
  /// | `PluginNotEntitled` | not-entitled | plugin's (`not-found`) |
  /// | `PluginReportedRateLimit` | rate-limited | plugin's, retry-after |
  /// | `PluginNetworkError` | network | plugin's or host's (`offline`) |
  /// | `PluginFault` | plugin-fault | its reason (`timeout`, `exception`...) |
  /// | `PluginRateLimited` (queue) | rate-limited | `queue-full`/`queue-wait`/`slot-needed` |
  /// | `PluginSuspended` | suspended | suspension reason |
  /// | `PluginNotInstalled` | not-installed | |
  /// | `PluginCallCancelled` | cancelled | |
  /// | `PluginDamaged` | damaged | package error code |
  /// | `PluginGenerationChanged` | confirmation-refused | its cause |
  /// | `PluginReplaced`, `PluginRuntimeDisposed`, `IllegalTransition` | unavailable | |
  ///
  /// The message of a reported error is redacted with [pluginId]'s
  /// [secrets] and the log pattern rules (the pattern rules alone without
  /// [secrets]) and kept within `maxPluginErrorMessageChars`.
  static GatewayError failureOf(
    String pluginId,
    String entryPoint,
    PluginRuntimeException e,
    PluginScheduler scheduler, {
    SecretRegistry? secrets,
  }) {
    final redactor = SecretRedactor(secrets ?? InMemorySecretRegistry());
    GatewayError make(
      GatewayErrorCode code, {
      String? reason,
      int? retryAfterSeconds,
      String? message,
      bool delivered = false,
    }) {
      final suspension = scheduler.suspensionOf(pluginId);
      return GatewayError(
        code: code,
        pluginId: pluginId,
        entryPoint: entryPoint,
        reason: reason,
        retryAfterSeconds: retryAfterSeconds,
        message: message == null
            ? null
            : redactBounded(
                message,
                (text) => redactor.redactText(pluginId, text),
                plainPluginText,
              ),
        pluginSuspended: suspension != null,
        suspensionReason: suspension?.reason,
        delivered: delivered,
      );
    }

    return switch (e) {
      PluginAuthRequired() => make(
        GatewayErrorCode.authRequired,
        reason: e.reason,
        message: e.message,
      ),
      PluginNotEntitled() => make(
        GatewayErrorCode.notEntitled,
        reason: e.reason,
        message: e.message,
      ),
      PluginReportedRateLimit() => make(
        GatewayErrorCode.rateLimited,
        reason: e.reason,
        retryAfterSeconds: e.retryAfterSeconds,
        message: e.message,
      ),
      PluginNetworkError() => make(
        GatewayErrorCode.network,
        reason: e.reason,
        message: e.message,
      ),
      PluginFault() => make(
        GatewayErrorCode.pluginFault,
        reason: e.reason.wireName,
      ),
      PluginRateLimited() => make(
        GatewayErrorCode.rateLimited,
        reason: e.reason.wireName,
        retryAfterSeconds: e.retryAfterSeconds,
      ),
      PluginSuspended() => make(
        GatewayErrorCode.suspended,
        reason: e.reason.wireName,
        delivered: e.delivered,
      ),
      PluginNotInstalled() => make(
        GatewayErrorCode.notInstalled,
        delivered: e.delivered,
      ),
      PluginCallCancelled() => make(GatewayErrorCode.cancelled),
      PluginDamaged() => make(
        GatewayErrorCode.damaged,
        reason: e.error.codeName,
      ),
      PluginGenerationChanged() => make(
        GatewayErrorCode.confirmationRefused,
        reason: e.cause.wireName,
      ),
      PluginReplaced() ||
      PluginRuntimeDisposed() ||
      IllegalTransition() => make(GatewayErrorCode.unavailable),
    };
  }

  // -------------------------------------------------------------------------
  // Logging and secrets.

  /// Forgets that the preparing wait of this download was logged: the
  /// plugin answered with something else.
  void _endWait(String pluginId, String entryPoint, String? subject) {
    if (subject == null) return;
    _loggedWaits.remove('$pluginId/$entryPoint/$subject');
  }

  /// The one plugin-log entry of a failed prepare (task 6.2), so that "Its
  /// activity log says why" is true. Written for [_preparingEntryPoints]
  /// only, and only when the plugin itself failed: a [PluginReportedError]
  /// (`auth-required`, `not-entitled`, `network`, `rate-limited`) or a
  /// [PluginFault]. Every host refusal is left out.
  ///
  /// The entry is `getDownload failed: not-entitled (not-found). The plugin
  /// said: ...` (entry point, code, reason when there is one, then the
  /// plugin's message when there is one) at `warn` (`error` for a plugin
  /// fault), marked as host written, with the entry point and no call id. A
  /// preparing wait (a plugin `rate-limited` answer) is written at `info` as
  /// `getDownload is waiting: rate-limited, next try in 30s. The plugin
  /// said: ...`, once per download (`subject`) until another outcome
  /// ends the wait, so a 30 minute wait leaves one line.
  ///
  /// The message is plugin-authored text. It is put in this plugin's own log
  /// only (the same place its `host.log` lines go, shown and exported only
  /// as that plugin's log), so it may be shown there as the plugin's words:
  /// it gives the plugin no reach it does not already have through
  /// `host.log`. It is not shown anywhere else. It arrives in [error]
  /// already redacted and bounded ([failureOf]: registered secrets in every
  /// form the matcher knows, the pattern rules such as `token=`, control and
  /// bidirectional characters replaced, at most `maxPluginErrorMessageChars`
  /// characters); a fault's message is passed through the same function
  /// here. The log store then redacts the whole entry again against the
  /// registry as it is at write, at flush and at every read and export, and
  /// caps it at `maxLogMessageChars`.
  void _logPrepareFailure(
    String pluginId,
    String entryPoint,
    String? subject,
    PluginRuntimeException thrown,
    GatewayError error,
  ) {
    final sink = _log;
    if (sink == null || !_preparingEntryPoints.contains(entryPoint)) return;
    final String? said;
    final PluginLogLevel level;
    var waiting = false;
    switch (thrown) {
      case PluginReportedRateLimit():
        waiting = true;
        level = PluginLogLevel.info;
        said = error.message;
      case PluginReportedError():
        _endWait(pluginId, entryPoint, subject);
        level = PluginLogLevel.warn;
        said = error.message;
      case PluginFault(:final message):
        _endWait(pluginId, entryPoint, subject);
        level = PluginLogLevel.error;
        final redactor = SecretRedactor(secrets ?? InMemorySecretRegistry());
        said = message.isEmpty
            ? null
            : redactBounded(
                message,
                (text) => redactor.redactText(pluginId, text),
                plainPluginText,
              );
      default:
        _endWait(pluginId, entryPoint, subject);
        return;
    }
    if (waiting && subject != null) {
      final key = '$pluginId/$entryPoint/$subject';
      if (!_loggedWaits.add(key)) return;
      while (_loggedWaits.length > maxGatewayLoggedWaits) {
        _loggedWaits.remove(_loggedWaits.first);
      }
    }
    final reason = error.reason;
    final retry = error.retryAfterSeconds;
    final buffer = StringBuffer(entryPoint)
      ..write(waiting ? ' is waiting: ' : ' failed: ')
      ..write(error.code.wireName);
    if (reason != null) buffer.write(' ($reason)');
    if (retry != null) buffer.write(', next try in ${retry}s');
    buffer.write('.');
    if (said != null && said.isNotEmpty) {
      buffer.write(' The plugin said: $said');
    }
    sink.add(
      PluginLogEntry(
        pluginId: pluginId,
        time: _now(),
        level: level,
        message: buffer.toString(),
        entryPoint: entryPoint,
        fromHost: true,
      ),
    );
  }

  /// Says in the plugin's own log why its call ended early. Names no other
  /// plugin.
  void _logPutOut(String pluginId, String entryPoint) => _log?.add(
    PluginLogEntry(
      pluginId: pluginId,
      time: _now(),
      level: PluginLogLevel.warn,
      message:
          '$entryPoint was stopped to make room: $pluginMaxLoadedRuntimes '
          'plugins were running and another one had waited '
          '${pluginPlacePatience.inSeconds}s. This does not count as an '
          'error of the plugin.',
      entryPoint: entryPoint,
      fromHost: true,
    ),
  );

  /// One bounded warn entry per call: the totals, counts by reason code, and
  /// the first [gatewayLoggedIssuePaths] issues as `<kind> <path> <reason>`
  /// (paths are field names and indexes by construction of the validators).
  /// Never any plugin-supplied text.
  void _logDropped(
    String pluginId,
    String entryPoint,
    List<ContractIssue> issues,
    int omitted,
  ) {
    final sink = _log;
    if (sink == null) return;
    final byReason = <String, int>{};
    for (final i in issues) {
      byReason.update(i.reason.code, (n) => n + 1, ifAbsent: () => 1);
    }
    final total = issues.length + omitted;
    sink.add(
      PluginLogEntry(
        pluginId: pluginId,
        time: _now(),
        level: PluginLogLevel.warn,
        message:
            '$entryPoint result: $total item(s) or field(s) dropped or cut',
        fields: {
          'total': total,
          'byReason': byReason,
          'first': [
            for (final i in issues.take(gatewayLoggedIssuePaths)) i.message,
          ],
          'omitted': omitted,
        },
        entryPoint: entryPoint,
        fromHost: true,
      ),
    );
  }

  /// Whether [url] contains a value registered in [secrets] for [pluginId]
  /// (add-librivox-debrid design D11), with the same matcher log redaction
  /// uses: over the URL text as is, with `%XX` escapes decoded once and
  /// with JSON escapes decoded, each secret matched raw, with spaces as `+`
  /// (form encoding), JSON-escaped, and in its base64 and base64url forms;
  /// a URL ending in a long enough start of a secret counts too. Values
  /// shorter than `minRedactedSecretChars` are not matched. When the match
  /// runs out of its work budget the URL counts as carrying a secret (the
  /// safe side: narrowing only removes hosts). False without [secrets].
  /// Never logs or returns the URL.
  bool urlCarriesSecret(String pluginId, Uri url) {
    final registry = secrets;
    if (registry == null) return false;
    final matcher = registry.matcherFor(pluginId);
    if (matcher.isEmpty) return false;
    final text = url.toString();
    try {
      return matcher.hasMatch(
        text,
        RedactionWork(redactionWorkPerChar * (text.length + 16)),
      );
    } on RedactionBudgetExceeded {
      return true;
    }
  }

  void _registerSecrets(String pluginId, DownloadDescriptor descriptor) {
    final registry = secrets;
    if (registry == null) return;
    final key = descriptor.contentKey;
    if (key != null) {
      registry.addBytes(pluginId, key.key);
      final iv = key.iv;
      if (iv != null) registry.addBytes(pluginId, iv);
    }
    for (final file in descriptor.files) {
      final iv = file.iv;
      if (iv != null) registry.addBytes(pluginId, iv);
      for (final value in file.headers.values) {
        registry.add(pluginId, value);
      }
    }
  }
}

/// One signed-in account a plugin reported.
final class _SeenAccount {
  _SeenAccount(this.name, this.generation);

  final String? name;

  /// The plugin's generation it was seen in.
  final int generation;

  /// The plugin has said since that nobody is signed in.
  bool ended = false;
}

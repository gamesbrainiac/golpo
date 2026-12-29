/// The ports the [AcquisitionController] depends on (task SRD-204).
///
/// Pure Dart: the real adapters (over the plugin host's `getDetails` and
/// `getAccount`, the library index and the platform connectivity probe) are
/// written by later tasks. Core never imports the plugin host.
library;

import '../src/search/cancel_token.dart';
import 'acquisition_controller.dart' show ApprovalRedeemed;
import 'cost_authority.dart';

/// One plugin title: which plugin, which source id, and the plugin's
/// display name (from its manifest, kept out of every message).
final class PluginTitle {
  const PluginTitle({
    required this.pluginId,
    required this.pluginName,
    required this.sourceId,
  });

  final String pluginId;
  final String pluginName;
  final String sourceId;

  @override
  bool operator ==(Object other) =>
      other is PluginTitle &&
      other.pluginId == pluginId &&
      other.pluginName == pluginName &&
      other.sourceId == sourceId;

  @override
  int get hashCode => Object.hash(pluginId, pluginName, sourceId);

  @override
  String toString() => 'PluginTitle($pluginId, $sourceId)';
}

/// What a port throws when the plugin call fails, in the plugin API's error
/// taxonomy: `code` is `auth-required`, `not-entitled`, `rate-limited`,
/// `network` or `plugin-fault`; `reason` refines it (for example `not-found`
/// or `timeout`). Any other thrown object maps to a generic retryable
/// failure. The plugin's own message is deliberately not carried.
final class AcquisitionCallError implements Exception {
  const AcquisitionCallError(this.code, {this.reason, this.retryAfterSeconds});

  final String code;
  final String? reason;
  final int? retryAfterSeconds;

  @override
  String toString() =>
      'AcquisitionCallError($code${reason == null ? '' : ', $reason'})';
}

/// Fetches the validated details of one title (`getDetails`).
abstract interface class DetailsPort {
  /// Throws [AcquisitionCallError] on a plugin error. [cancel] is cancelled
  /// when the result is no longer wanted.
  Future<AcquisitionDetails> fetch(PluginTitle title, CancelToken cancel);
}

/// A refreshed account (`getAccount`) as the cost authority needs it.
final class AccountSnapshot {
  const AccountSnapshot({required this.account, required this.updatedAt});

  final AcquisitionAccount account;
  final DateTime updatedAt;
}

/// The last balance seen for a plugin account.
final class KnownBalance {
  const KnownBalance({required this.credits, required this.updatedAt});

  final int credits;
  final DateTime updatedAt;
}

/// Refreshes the plugin account and remembers the last good balance.
abstract interface class AccountPort {
  /// Refreshes the account for [title] (signed-in state, balance, whether the
  /// title is owned). A plugin without the account capability answers
  /// `AcquisitionAccount.none()`. Throws [AcquisitionCallError].
  Future<AccountSnapshot> refresh(PluginTitle title, CancelToken cancel);

  /// The last balance a refresh of [pluginId] returned, or null.
  KnownBalance? lastKnown(String pluginId);
}

/// Whether the title is already in the library (by recorded source).
abstract interface class LibraryLookup {
  Future<bool> contains(PluginTitle title);
}

/// Whether the device can reach the network right now.
abstract interface class ConnectivityPort {
  bool get isOnline;
}

/// What `acquire` came back with, as the host adapter classified it (task
/// SRD-206). The adapter decides whether the call reached the plugin; the
/// controller never guesses. A port must not throw: anything thrown anyway
/// is taken as [AcquireNoAnswer] (the spend may have happened).
sealed class AcquireAnswer {
  const AcquireAnswer();
}

/// The plugin answered `{ status: 'owned' }` or `{ status: 'pending' }`.
/// A claim only: ownership is believed after `getDownload` verifies it.
final class AcquireAccepted extends AcquireAnswer {
  const AcquireAccepted({required this.pending});

  /// True for `pending`, false for `owned`.
  final bool pending;
}

/// The plugin answered with a clean rejection (`not-entitled`,
/// `auth-required` or `rate-limited`): the store refused, nothing was
/// spent by this call.
final class AcquireRejected extends AcquireAnswer {
  const AcquireRejected(
    this.code, {
    this.reason,
    this.message,
    this.retryAfterSeconds,
  });

  /// The taxonomy code.
  final String code;

  /// The taxonomy reason (`not-found`, or a word the host does not know).
  final String? reason;

  /// The plugin's own message, already redacted by the host adapter.
  /// Plugin-controlled: shown only as plain, truncated text.
  final String? message;

  /// For `rate-limited`: how long the store asked to wait. Untrusted: the
  /// controller keeps it only when it is sane.
  final int? retryAfterSeconds;
}

/// Nothing reached the plugin: the runtime refused the call before sending
/// it (confirmation refused, plugin disabled, suspended or removed, the
/// call queue full, the balance read before the spend failed). Never
/// uncertain.
final class AcquireNotSent extends AcquireAnswer {
  const AcquireNotSent(this.code, {this.reason, this.retryAfterSeconds});

  final String code;
  final String? reason;

  /// When the balance read before the spend was told to wait: for how long.
  /// Untrusted: the controller keeps it only when it is sane.
  final int? retryAfterSeconds;
}

/// The call was sent and no clear answer came back (deadline exceeded,
/// network failure, plugin fault): the spend may or may not have happened.
final class AcquireNoAnswer extends AcquireAnswer {
  const AcquireNoAnswer(this.code, {this.reason});

  final String code;
  final String? reason;
}

/// Why a plugin is no longer the one a confirmation was given for.
enum PluginGenerationCause {
  /// Another version of it runs.
  updated('plugin-updated'),

  /// Its account was signed in, signed out or is another one.
  account('account-changed'),

  /// It was installed, removed, turned off or turned on.
  availability('plugin-restarted');

  const PluginGenerationCause(this.wireName);

  /// The refusal reason in [AcquireNotSent.reason] and the audit record.
  final String wireName;
}

/// The host's counter of one plugin: [number] rises with every update,
/// sign-in, sign-out, removal, install and switch off or on. Details and an
/// account read under one number belong to one version and one account.
final class PluginGeneration {
  const PluginGeneration(this.number, this.cause);

  final int number;

  /// What raised it last.
  final PluginGenerationCause cause;
}

/// The host's [PluginGeneration] of each plugin.
abstract interface class PluginGenerationPort {
  /// The current one; never goes back while the app runs.
  PluginGeneration generationOf(String pluginId);

  /// The id of a plugin whose generation rose, after the fact.
  Stream<String> get generationChanges;
}

/// Calls the plugin's `acquire` for one confirmed spend.
abstract interface class AcquirePort {
  /// Calls `acquire` on [title] for [credits] credits with the token of
  /// [approval], which the controller has just redeemed for exactly this
  /// call. The adapter presents [approval] to the runtime once
  /// ([ApprovalRedeemed.claim]); the runtime refuses it for any other
  /// plugin, title or cost, after its expiry, a second time, or once the
  /// plugin's generation is not [ApprovalRedeemed.pluginGeneration] any more
  /// ([AcquireNotSent] `confirmation-refused` with the
  /// [PluginGenerationCause] as reason).
  Future<AcquireAnswer> acquire(
    PluginTitle title,
    int credits,
    ApprovalRedeemed approval,
  );
}

/// What a `getDownload` entitlement probe said.
sealed class EntitlementAnswer {
  const EntitlementAnswer();
}

/// `getDownload` returned a descriptor the host validated for the title.
final class EntitlementVerified extends EntitlementAnswer {
  const EntitlementVerified();
}

/// `getDownload` rejected with `not-entitled`: the account does not own it.
final class EntitlementDenied extends EntitlementAnswer {
  const EntitlementDenied({this.reason});
  final String? reason;
}

/// `getDownload` failed otherwise; ownership is not known.
final class EntitlementUnknown extends EntitlementAnswer {
  const EntitlementUnknown(this.code, {this.reason});
  final String code;
  final String? reason;
}

/// Verifies ownership through `getDownload` (a probe: nothing is stored or
/// downloaded).
abstract interface class EntitlementPort {
  /// Must not throw; anything thrown counts as [EntitlementUnknown].
  Future<EntitlementAnswer> verify(PluginTitle title, CancelToken cancel);
}

/// How a sign-in ended (task SRD-208).
sealed class SignInResult {
  const SignInResult();
}

/// The account is signed in. The controller still re-reads details and
/// account itself; this result carries no account data.
final class SignInSucceeded extends SignInResult {
  const SignInSucceeded();
}

/// The user closed the sign-in without finishing.
final class SignInCancelled extends SignInResult {
  const SignInCancelled();
}

/// The sign-in failed (unavailable, rejected, timed out).
final class SignInFailed extends SignInResult {
  const SignInFailed();
}

/// Runs the plugin's own sign-in flow (the app adapter wraps the plugin
/// account service's `signIn`; a later wiring task).
abstract interface class SignInPort {
  /// Must not throw; anything thrown counts as [SignInFailed].
  Future<SignInResult> signIn(PluginTitle title);
}

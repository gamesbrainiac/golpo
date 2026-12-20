/// States and user-facing words of the acquisition controller (task SRD-204).
///
/// Every message is a fixed host string: no plugin-supplied text (which could
/// carry a secret or a price) is ever put into one. The plugin is attributed
/// through [PluginTitle.pluginName], shown by the UI beside the message.
library;

import 'acquisition_ports.dart';
import 'cost_authority.dart';

/// The words the detail screen shows for loading outcomes.
abstract final class AcquisitionStrings {
  static const notFound = 'This title is no longer available';
  static const offline = 'Connect to see details and get this book';
  static const offlineAtAction = 'You are offline';
  static const network = 'Could not reach the plugin. Try again.';
  static const timeout = 'The plugin took too long to answer. Try again.';
  static const rateLimited = 'The plugin is busy. Try again in a moment.';
  static const signInRequired = 'Sign in to see details and get this book';
  static const notEntitled = 'You do not have access to this title';
  static const pluginFault = 'The plugin could not load this title. Try again.';
  static const generic = 'Something went wrong. Try again.';
  static const balanceUnknown = 'Balance unknown';

  /// "2 credits, last updated yesterday".
  static String lastKnownBalance(int credits, String when) =>
      '${creditsText(credits)}, last updated $when';

  /// "today", "yesterday" or "N days ago" for [updatedAt] seen at [now].
  static String when(DateTime updatedAt, DateTime now) {
    DateTime day(DateTime t) {
      final u = t.toUtc();
      return DateTime.utc(u.year, u.month, u.day);
    }

    final days = day(now).difference(day(updatedAt)).inDays;
    if (days <= 0) return 'today';
    if (days == 1) return 'yesterday';
    return '$days days ago';
  }
}

/// Why details could not be shown.
enum AcquisitionFailureReason {
  network,
  timeout,
  rateLimited,
  signInRequired,
  notEntitled,
  pluginFault,
  unknown,
}

/// One plugin error mapped to what the screen does about it.
final class MappedFailure {
  const MappedFailure({
    required this.reason,
    required this.message,
    required this.retryable,
    this.notFound = false,
    this.retryAfterSeconds,
  });

  final AcquisitionFailureReason reason;
  final String message;
  final bool retryable;

  /// True for `not-entitled` with reason `not-found`: the title is gone.
  final bool notFound;

  /// The plugin's back-off hint, when it gave a sane one.
  final int? retryAfterSeconds;
}

/// The ONE place a plugin error becomes a screen outcome.
MappedFailure mapAcquisitionError(Object error) {
  if (error is! AcquisitionCallError) {
    return const MappedFailure(
      reason: AcquisitionFailureReason.unknown,
      message: AcquisitionStrings.generic,
      retryable: true,
    );
  }
  switch (error.code) {
    case 'not-entitled':
      if (error.reason == 'not-found') {
        return const MappedFailure(
          reason: AcquisitionFailureReason.notEntitled,
          message: AcquisitionStrings.notFound,
          retryable: false,
          notFound: true,
        );
      }
      return const MappedFailure(
        reason: AcquisitionFailureReason.notEntitled,
        message: AcquisitionStrings.notEntitled,
        retryable: false,
      );
    case 'auth-required':
      return const MappedFailure(
        reason: AcquisitionFailureReason.signInRequired,
        message: AcquisitionStrings.signInRequired,
        retryable: false,
      );
    case 'rate-limited':
      final after = error.retryAfterSeconds;
      return MappedFailure(
        reason: AcquisitionFailureReason.rateLimited,
        message: AcquisitionStrings.rateLimited,
        retryable: true,
        retryAfterSeconds: after != null && after > 0 && after <= 3600
            ? after
            : null,
      );
    case 'network':
      return const MappedFailure(
        reason: AcquisitionFailureReason.network,
        message: AcquisitionStrings.network,
        retryable: true,
      );
    case 'plugin-fault':
      return error.reason == 'timeout'
          ? const MappedFailure(
              reason: AcquisitionFailureReason.timeout,
              message: AcquisitionStrings.timeout,
              retryable: true,
            )
          : const MappedFailure(
              reason: AcquisitionFailureReason.pluginFault,
              message: AcquisitionStrings.pluginFault,
              retryable: true,
            );
    default:
      return const MappedFailure(
        reason: AcquisitionFailureReason.unknown,
        message: AcquisitionStrings.generic,
        retryable: true,
      );
  }
}

/// What the controller shows for one title.
sealed class AcquisitionState {
  const AcquisitionState();

  /// The state's name in the feature files.
  String get name;

  /// The message shown, or null.
  String? get message => null;

  /// True when "Try again" is offered.
  bool get canRetry => false;
}

/// Details are loading.
final class AcquisitionLoading extends AcquisitionState {
  const AcquisitionLoading();
  @override
  String get name => 'loading';
}

/// Details loaded; the cost authority decided.
final class AcquisitionReady extends AcquisitionState {
  const AcquisitionReady({
    required this.details,
    required this.account,
    required this.decision,
    required this.balanceLabel,
    required this.accountUnavailable,
    this.accountRefreshing = false,
    this.notice,
  });

  final AcquisitionDetails details;
  final AcquisitionAccount account;
  final CostDecision decision;

  /// "2 credits", "2 credits, last updated yesterday" or "Balance unknown";
  /// null when the plugin has no account or the account is signed out.
  final String? balanceLabel;

  /// The last account refresh failed: the balance is unknown, no spend is
  /// offered, and [AcquisitionController.refreshAccount] tries again.
  final bool accountUnavailable;

  /// A balance-only refresh is running.
  final bool accountRefreshing;

  /// A transient line such as "You are offline" after a tap.
  final String? notice;

  @override
  String get name => 'ready';

  @override
  String? get message => notice;

  @override
  bool get canRetry => accountUnavailable;

  AcquisitionReady _with({
    bool? accountRefreshing,
    String? notice,
    bool clearNotice = false,
  }) => AcquisitionReady(
    details: details,
    account: account,
    decision: decision,
    balanceLabel: balanceLabel,
    accountUnavailable: accountUnavailable,
    accountRefreshing: accountRefreshing ?? this.accountRefreshing,
    notice: clearNotice ? null : (notice ?? this.notice),
  );

  /// A copy with a balance refresh marked as running.
  AcquisitionReady refreshing() => _with(accountRefreshing: true);

  /// A copy carrying [text].
  AcquisitionReady withNotice(String text) => _with(notice: text);

  /// A copy without a notice.
  AcquisitionReady withoutNotice() => _with(clearNotice: true);
}

/// The title is gone from the store. Terminal: no retry, no action.
final class AcquisitionNotFound extends AcquisitionState {
  const AcquisitionNotFound();
  @override
  String get name => 'not-found';
  @override
  String get message => AcquisitionStrings.notFound;
}

/// The device is offline. Retryable; no call was made.
final class AcquisitionOffline extends AcquisitionState {
  const AcquisitionOffline();
  @override
  String get name => 'offline';
  @override
  String get message => AcquisitionStrings.offline;
  @override
  bool get canRetry => true;
}

/// Details failed with a mapped error.
final class AcquisitionFailed extends AcquisitionState {
  const AcquisitionFailed(this.failure);

  final MappedFailure failure;

  @override
  String get name => 'error';
  @override
  String get message => failure.message;
  @override
  bool get canRetry => failure.retryable;
}

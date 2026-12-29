/// States and user-facing words of the acquisition controller (tasks SRD-204
/// and SRD-205).
///
/// Every message is a fixed host string: no plugin-supplied text (which could
/// carry a secret or a price) is ever put into one. The plugin is attributed
/// through [PluginTitle.pluginName], shown by the UI beside the message.
library;

import 'acquisition_ports.dart';
import 'cost_authority.dart';
import 'download_start.dart';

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

  /// After a confirmed spend (task SRD-206).
  static const notEnoughCredits = 'Not enough credits';
  static const cannotGet = "You can't get this title with this account";

  /// The host reads the balance right before a spend; it could not.
  static const balanceNotChecked =
      'Nothing was spent: your credit balance could not be checked. '
      'Try again.';
  static const uncertain = 'We could not confirm whether this went through';
  static const unverified = 'The store did not confirm this title';

  /// A confirmation is void because the plugin or its account changed.
  static String pluginChanged(PluginGenerationCause cause, String pluginName) =>
      'Nothing was spent: ${switch (cause) {
        PluginGenerationCause.updated => '$pluginName was updated',
        PluginGenerationCause.account => 'your $pluginName account may have changed',
        PluginGenerationCause.availability => '$pluginName was turned off or reinstalled',
      }}. Confirm again.';

  /// Sign-in hand-off (task SRD-208).
  static const signIn = 'Sign in';
  static const signInFailed = 'Sign-in did not finish. Try again.';

  /// Pending acquisitions (task SRD-207).
  static const stillWaiting = 'Still waiting';
  static const checkAgain = 'Check again';

  /// The Downloads list's words for a title being checked.
  static const waitingForConfirmation = 'Waiting for confirmation';

  /// "Sign in to Mock Store to continue".
  static String signInToContinue(String pluginName) =>
      'Sign in to $pluginName to continue';

  /// "Waiting for Mock Store to confirm".
  static String waitingFor(String pluginName) =>
      'Waiting for $pluginName to confirm';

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

/// The longest wait a store or plugin may ask for that Golpo believes.
const maxBelievedRetryAfterSeconds = 3600;

/// [seconds] as a wait to show and to keep "Try again" off for, or null when
/// it is missing, zero, negative or longer than an hour: the hint comes from
/// a plugin or a store and is never trusted (a missing or absurd one leaves
/// the plain text).
int? saneRetryAfterSeconds(int? seconds) =>
    seconds != null && seconds > 0 && seconds <= maxBelievedRetryAfterSeconds
    ? seconds
    : null;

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
        retryAfterSeconds: saneRetryAfterSeconds(after),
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

  /// The label of the one action this state offers besides the details'
  /// own actions (for example "Check again"), or null.
  String? get actionLabel => null;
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
    this.libraryUnavailable = false,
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

  /// The library lookup failed: whether the book is already in the library
  /// is unknown, so no spend is offered and [AcquisitionController.retry]
  /// asks again.
  final bool libraryUnavailable;

  /// A balance-only refresh is running.
  final bool accountRefreshing;

  /// A transient line such as "You are offline" after a tap.
  final String? notice;

  @override
  String get name => 'ready';

  @override
  String? get message => notice;

  @override
  bool get canRetry => accountUnavailable || libraryUnavailable;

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
    libraryUnavailable: libraryUnavailable,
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

/// The words of the host's spend confirmation sheet. Fixed host strings
/// filled only with the host-checked title, the manifest's plugin name and
/// validated credit counts; no plugin markup or message.
abstract final class ConfirmationStrings {
  static const confirm = 'Confirm';
  static const cancel = 'Cancel';
  static const costChanged = 'Cost changed';

  /// Added to every sheet after an uncertain outcome on the same screen.
  static const duplicateRisk =
      'You may already have been charged. Check your account first.';

  /// "Use 1 credit for Dracula from Mock Store?"
  static String question({
    required int credits,
    required String title,
    required String pluginName,
  }) => 'Use ${creditsText(credits)} for $title from $pluginName?';

  /// "Confirm, use 1 credit" (the button's accessible label).
  static String confirmLabel(int credits) =>
      '$confirm, use ${creditsText(credits)}';

  /// "Cancel, do not use 1 credit" (the button's accessible label).
  static String cancelLabel(int credits) =>
      '$cancel, do not use ${creditsText(credits)}';

  /// "Your balance: 3 credits. After this: 2 credits."
  static String balance(int before, int after) =>
      'Your balance: ${creditsText(before)}. '
      'After this: ${creditsText(after)}.';
}

/// What the host's confirmation sheet shows, built by the controller from
/// validated details, the refreshed account and the plugin's manifest name.
final class ConfirmationSheet {
  const ConfirmationSheet({
    required this.title,
    required this.pluginName,
    required this.credits,
    required this.balanceBefore,
    this.previousCredits,
    this.warning,
  });

  /// The title, plain text.
  final String title;

  /// The plugin's display name from its manifest.
  final String pluginName;

  /// The exact cost from the most recent details.
  final int credits;

  /// The refreshed balance; it covers [credits].
  final int balanceBefore;

  /// The cost the user tapped, when the refreshed cost differs from it.
  final int? previousCredits;

  /// [ConfirmationStrings.duplicateRisk] after an uncertain outcome, or
  /// null.
  final String? warning;

  int get balanceAfter => balanceBefore - credits;

  /// True when the cost differs from what the screen showed.
  bool get costChanged => previousCredits != null;

  /// "Cost changed", or null.
  String? get notice => costChanged ? ConfirmationStrings.costChanged : null;

  String get question => ConfirmationStrings.question(
    credits: credits,
    title: title,
    pluginName: pluginName,
  );

  String get confirmLabel => ConfirmationStrings.confirmLabel(credits);

  String get cancelLabel => ConfirmationStrings.cancelLabel(credits);

  String get balanceText =>
      ConfirmationStrings.balance(balanceBefore, balanceAfter);

  /// Every text the sheet shows.
  List<String> get texts => [
    question,
    ?notice,
    ?warning,
    balanceText,
    ConfirmationStrings.confirm,
    ConfirmationStrings.cancel,
    confirmLabel,
    cancelLabel,
  ];
}

/// The user tapped a credit spend; stale details and balance are being
/// fetched again before the sheet. No sheet is shown yet.
final class AcquisitionCheckingCost extends AcquisitionState {
  const AcquisitionCheckingCost();
  @override
  String get name => 'checking';
}

/// The host confirmation sheet is shown with [sheet]. Only
/// `AcquisitionController.confirm` leaves it towards a spend.
final class AcquisitionConfirming extends AcquisitionState {
  const AcquisitionConfirming({required this.sheet, required this.ready});

  final ConfirmationSheet sheet;

  /// The refreshed details behind the sheet, shown again on cancel.
  final AcquisitionReady ready;

  @override
  String get name => 'confirming';

  @override
  String? get message => sheet.notice;
}

/// The user confirmed [sheet]; the acquire step takes over.
final class AcquisitionConfirmed extends AcquisitionState {
  const AcquisitionConfirmed({required this.sheet});

  final ConfirmationSheet sheet;

  @override
  String get name => 'confirmed';
}

/// The acquire call is running. Nothing can start another one.
final class AcquisitionAcquiring extends AcquisitionState {
  const AcquisitionAcquiring({required this.sheet});

  final ConfirmationSheet sheet;

  @override
  String get name => 'acquiring';
}

/// The plugin claimed ownership; `getDownload` is checking it.
final class AcquisitionVerifying extends AcquisitionState {
  const AcquisitionVerifying();
  @override
  String get name => 'verifying';
}

/// Ownership is verified by `getDownload`: the download can start. Nothing
/// more is spent.
final class AcquisitionEntitled extends AcquisitionState {
  const AcquisitionEntitled();
  @override
  String get name => 'entitled';
}

/// The download step after the title became the user's (task SRD-214): what
/// the enqueuer came to. [DownloadStarted] reads "Added to downloads";
/// [DownloadWillRetry] says the title is owned and offers "Download now"
/// (nothing is spent again); [DownloadDescriptorRejected] is a host sentence
/// the screen attributes to [pluginName].
final class AcquisitionDownload extends AcquisitionState {
  const AcquisitionDownload(this.outcome, {required this.pluginName});

  final DownloadStartOutcome outcome;
  final String pluginName;

  @override
  String get name => switch (outcome) {
    DownloadStarted() => 'download-added',
    DownloadWillRetry() => 'download-retry',
    DownloadDescriptorRejected() => 'download-rejected',
    DownloadPreparing() => 'download-preparing',
    DownloadPrepareTooLong() => 'download-prepare-too-long',
    DownloadNeedsPluginSettings() => 'download-plugin-settings',
    DownloadPrepareCancelled() => 'download-prepare-cancelled',
  };

  @override
  String get message => switch (outcome) {
    DownloadStarted() => DownloadStartStrings.added,
    DownloadWillRetry() => DownloadStartStrings.willRetry,
    DownloadDescriptorRejected(:final message) => message,
    DownloadPreparing() => DownloadStartStrings.preparing,
    DownloadPrepareTooLong() => DownloadStartStrings.takingLonger,
    DownloadNeedsPluginSettings(:final failure) => failure.message(pluginName),
    // Never shown: the controller shows [AcquisitionEntitled] after Cancel.
    DownloadPrepareCancelled() => '',
  };

  @override
  String? get actionLabel =>
      outcome is DownloadWillRetry ? DownloadStartStrings.downloadNow : null;
}

/// The plugin claimed ownership but `getDownload` did not confirm it. No
/// library entry, no retry of the spend.
final class AcquisitionUnverified extends AcquisitionState {
  const AcquisitionUnverified();
  @override
  String get name => 'unverified';
  @override
  String get message => AcquisitionStrings.unverified;
}

/// The plugin answered `pending`; entitlement checking (task SRD-207)
/// takes over. `acquire` is never called again for it.
final class AcquisitionPending extends AcquisitionState {
  const AcquisitionPending({required this.pluginName, this.issue});

  final String pluginName;

  /// Why the last check could not tell (offline, signed out, plugin not
  /// reachable) as plain host text, shown beside the message; checking goes
  /// on. Null when the last check simply got "not yet".
  final String? issue;

  @override
  String get name => 'pending';
  @override
  String get message => AcquisitionStrings.waitingFor(pluginName);
}

/// The 2 minutes passed without `getDownload` confirming the title. The
/// attempt stays `pending` in the history (never `failed`); "Check again"
/// makes ONE more check. `acquire` is never called again.
final class AcquisitionStillWaiting extends AcquisitionState {
  const AcquisitionStillWaiting({
    required this.pluginName,
    this.issue,
    this.checking = false,
  });

  final String pluginName;
  final String? issue;

  /// A "Check again" is running.
  final bool checking;

  @override
  String get name => 'still-waiting';
  @override
  String get message => AcquisitionStrings.stillWaiting;
  @override
  String? get actionLabel => AcquisitionStrings.checkAgain;
}

/// The spend did not happen: the store refused it cleanly, or the call was
/// never sent. No action is offered beyond "Try again" when [canRetry],
/// and that asks for a new confirmation.
final class AcquisitionRefused extends AcquisitionState {
  const AcquisitionRefused({
    required this.message,
    required this.canRetry,
    this.detail,
    this.retryAfterSeconds,
  });

  @override
  final String message;

  /// The plugin's reason as plain text (at most 200 characters), shown
  /// attributed to the plugin beside [message]; null when none.
  final String? detail;

  /// How long the store asked to wait (already checked with
  /// [saneRetryAfterSeconds]); null when it gave none. The screen says how
  /// long and keeps "Try again" off until then. Nothing else depends on it:
  /// a new confirmation is asked for in every case.
  final int? retryAfterSeconds;

  @override
  final bool canRetry;

  @override
  String get name => 'refused';
}

/// The call was sent and no clear answer came back: the spend may have
/// happened. "Try again" asks for a new confirmation that carries
/// [ConfirmationStrings.duplicateRisk].
final class AcquisitionUncertain extends AcquisitionState {
  const AcquisitionUncertain({this.checking = false});

  /// The account is being refreshed to look for the spend.
  final bool checking;

  @override
  String get name => 'uncertain';
  @override
  String get message => AcquisitionStrings.uncertain;
  @override
  bool get canRetry => !checking;
}

/// The plugin account needs sign-in and there are no details to show behind
/// it (details, or a check of a pending acquisition, rejected with
/// `auth-required`). With details at hand the same situation is an
/// [AcquisitionReady] whose action is `SignInAction` (task SRD-208); either
/// way the screen offers [AcquisitionStrings.signIn] and
/// `AcquisitionController.startSignIn`.
final class AcquisitionSignInRequired extends AcquisitionState {
  const AcquisitionSignInRequired({
    required this.pluginName,
    this.pendingBehind = false,
    this.notice,
  });

  final String pluginName;

  /// A pending acquisition of this title keeps being tracked behind this
  /// state; after sign-in it shows again and nothing is spent.
  final bool pendingBehind;

  /// A transient line, for example after a sign-in that did not finish.
  final String? notice;

  @override
  String get name => 'sign-in-required';
  @override
  String get message =>
      notice ?? AcquisitionStrings.signInToContinue(pluginName);
  @override
  String get actionLabel => AcquisitionStrings.signIn;
}

import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

// Every word the plugin detail screen shows or announces. Host-supplied text
// (a plugin's name, publisher, account display name, a revocation message,
// a plugin's error message) is passed through as plain text and never
// interpreted. The status wording lives in `plugin_list_text.dart` so the
// list and this screen never disagree.

/// The section headings, each announced as a heading.
const accountHeading = 'Account';
const alertsHeading = 'Credit alerts';
const accessHeading = 'What this plugin can access';
const aboutHeading = 'About this plugin';
const activityHeading = 'Activity';
const acquisitionHeading = 'Acquisition history';

/// Shown under the heading when the history holds more records than the list.
String acquisitionMoreText(int shown, int total) =>
    'Showing the $shown most recent of $total records.';

/// "5 minutes ago", "yesterday", "3 days ago"; older than 30 days "on 3 Nov
/// 2026". [now] is passed in so tests do not depend on the clock.
String relativeAge(DateTime then, DateTime now) {
  final diff = now.difference(then);
  if (diff.isNegative || diff.inSeconds < 60) return 'just now';
  if (diff.inMinutes < 60) {
    final m = diff.inMinutes;
    return m == 1 ? '1 minute ago' : '$m minutes ago';
  }
  if (diff.inHours < 24) {
    final h = diff.inHours;
    return h == 1 ? '1 hour ago' : '$h hours ago';
  }
  if (diff.inDays == 1) return 'yesterday';
  if (diff.inDays <= 30) return '${diff.inDays} days ago';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final local = then.toLocal();
  return 'on ${local.day} ${months[local.month - 1]} ${local.year}';
}

/// "Last updated 5 minutes ago", or that nothing was read yet.
String lastUpdatedText(DateTime? updatedAt, DateTime now) => updatedAt == null
    ? 'Not updated yet'
    : 'Last updated ${relativeAge(updatedAt, now)}';

/// The line for a plugin that is signed in, out, or needs signing in again.
String signInStateText(AccountSignIn s) => switch (s) {
  AccountSignIn.unknown => 'Account status unknown',
  AccountSignIn.signedOut => 'Not signed in',
  AccountSignIn.signedIn => 'Signed in',
  AccountSignIn.authRequired => 'Sign-in expired',
};

/// Why the values on the card may be old.
String refreshFailureText(AccountRefreshFailure f) => switch (f.kind) {
  AccountRefreshFailureKind.offline =>
    "Couldn't reach the store. Showing the last known values.",
  AccountRefreshFailureKind.signInNeeded =>
    'Sign in again to refresh. Showing the last known values.',
  AccountRefreshFailureKind.rateLimited =>
    'Refreshed too often. Try again in a moment.',
  AccountRefreshFailureKind.unavailable =>
    'Turn the plugin on to refresh. Showing the last known values.',
  AccountRefreshFailureKind.other =>
    "Couldn't refresh. Showing the last known values.",
};

/// The plain-language line of a capability under "What this plugin can
/// access". The first three are the consent screen's wording (spec,
/// "Consent lists what the plugin can access").
String capabilityAccessLine(PluginCapability c) => switch (c) {
  PluginCapability.search => 'Search its catalogue',
  PluginCapability.account =>
    'Sign in to your account and use credits with your confirmation',
  PluginCapability.texts =>
    'Texts: find and download ebooks to read alongside audiobooks',
  PluginCapability.source => 'Source: find and download audiobooks',
  PluginCapability.metadata =>
    'Metadata: look up book details such as covers and descriptions',
  PluginCapability.progressSync =>
    'Progress sync: save your listening progress with its service',
};

/// Shown on the detail screen of a plugin that declares `metadata`: what is
/// sent when a book is imported or the user looks for its details (design W10,
/// open question Q4; complete-book-details D5).
const metadataDisclosureLine =
    'Looks up books you import or ask about by their title and author, and '
    'their ISBN if known';

const noNetworkAccessLine = "This plugin can't connect to any website.";
const networkHeading = 'Connects to these websites';
const secureStorageLine = 'Stores sign-in tokens securely on this device';
const noCapabilitiesLine = 'This plugin does not declare any capabilities.';

/// Under "What this plugin can access" for a plugin whose only declared
/// capability is one the app does not show yet (progress sync).
const noFeaturesYetLine = 'No features available yet';

/// "Signs in at login.mockstore.test".
String signInDomainLine(String domain) => 'Signs in at $domain';

/// The line of a plugin whose network permissions include `*`
/// ([anyHostPermission]): the consent sheets, the detail screen and the
/// search sources sheet all show this one.
const anyWebsiteLine = 'Can contact any website';

/// What [anyWebsiteLine] means. [keys]: the plugin has secret settings or
/// secure storage, so it may hold keys the user entered.
String anyWebsiteExplanation({required bool keys}) => keys
    ? "This plugin isn't limited to a list of websites. It can send what you "
          'type into it, including keys you enter, to any site.'
    : "This plugin isn't limited to a list of websites. It can send what you "
          'type into it to any site.';

/// [anyWebsiteLine] for a plugin that lists its websites and that the user
/// allowed any other one (allow-any-host design D12).
const anyWebsiteByUserLine = '$anyWebsiteLine (allowed by you)';

/// The switch in the access card, the line under it, and the button that
/// confirms the warning.
const allowAnyWebsiteLabel = 'Allow any website';
const allowAnyWebsiteHint = "Lets this plugin contact websites it doesn't list";

/// The warning before the switch goes on.
String allowAnyWebsiteTitle(String name) => 'Let $name contact any website?';

/// What the warning says: everything the plugin knows, not only what comes
/// later. [keys] as in [anyWebsiteExplanation].
String allowAnyWebsiteBody(String name, {required bool keys}) =>
    '$name can then send anything it knows to any website: what you type into '
    'it${keys ? ', the books it looks up, and your keys, also those you entered '
              'earlier' : ' and the books it looks up'}. Golpo does not check '
    'those websites.';
const allowAnyWebsiteAdvice = 'Allow this only for a plugin you trust.';
const allowAnyWebsiteCancelLabel = 'Cancel';

/// On the update sheets, when the update ends the choice.
const allowAnyWebsiteEndsLine =
    'After this update, you need to allow any website again.';

/// When the choice could not be stored; the switch stays as it was.
String allowAnyWebsiteFailedText(String name) =>
    "Couldn't change which websites $name can contact. Try again.";

/// The declared [domains] that name a website: all but `*`.
List<String> namedDomains(List<String> domains) => [
  for (final d in domains)
    if (d != anyHostPermission) d,
];

/// Whether [domain] is a wildcard pattern such as `*.example.com`.
bool isWildcardDomain(String domain) => domain.startsWith('*.');

/// The explanation under a wildcard: "Any subdomain of example.com".
String wildcardExplanation(String domain) =>
    'Any subdomain of ${domain.substring(2)}';

/// What the trust badge means, in a sentence.
String trustExplanation(PluginTrust trust) => switch (trust) {
  PluginTrust.firstParty => 'Made and signed by Golpo.',
  PluginTrust.unverified =>
    "Golpo can't confirm who made this plugin. Only use it if you trust "
        'its author.',
};

/// The Remove button's label, and what a screen reader says for it.
const removeLabel = 'Remove plugin';
String removeSpoken(String name) => 'Remove $name';

String removeDialogTitle(String name) => 'Remove $name?';

/// The confirmation text: what goes and what stays.
String removeDialogBody({required bool hasAccount}) {
  final start = hasAccount
      ? 'Golpo signs you out of the store first, then deletes '
      : 'Golpo deletes ';
  return '${start}the plugin and everything it stored on this device: '
      'settings, sign-in details and its log. Books you already downloaded '
      'stay in your library.';
}

/// The switch of the remove question, shown only when the plugin added
/// details to [books] books (off by default; design D9 of
/// complete-book-details).
String removeDetailsSwitchLabel(int books) =>
    'Also remove the details it added to ${books == 1 ? "1 book" : "$books books"}';

/// What the remove question says about the details when the switch is off.
const removeDetailsStaySentence = 'Details it added to your books stay.';

/// The same with the switch on.
const removeDetailsGoSentence =
    'Details it added to your books are removed too.';

/// Said after the removal when the details could not be removed.
const removeDetailsFailedSentence =
    "Couldn't remove the details it added to your books. They stay.";

/// "1 download" / "3 downloads".
String downloadsCountText(int n) => n == 1 ? '1 download' : '$n downloads';

/// The extra sentence of the remove confirmation, only when [inProgress] is
/// above zero. Downloads already being added to the library are not in the
/// count: those books stay (the body says finished books stay).
String? removeDownloadsSentence(int inProgress) => inProgress <= 0
    ? null
    : inProgress == 1
    ? '1 download from this plugin is in progress and will be cancelled.'
    : '$inProgress downloads from this plugin are in progress and will be '
          'cancelled.';

/// " 2 downloads cancelled." or empty.
String _cancelledSuffix(int n) =>
    n <= 0 ? '' : ' ${downloadsCountText(n)} cancelled.';

const removeConfirmLabel = 'Remove';
const removeCancelLabel = 'Cancel';
const removingLabel = 'Removing…';

const _signOutFailedSentence =
    "Couldn't sign out of the store, so your session there may still be "
    "active. You can sign out on the store's website.";

/// The message after a removal, or null when the plugin is still installed
/// (a failure, shown on the screen instead).
String? removeOutcomeMessage(String name, PluginRemoveOutcome outcome) {
  final c = _cancelledSuffix(outcome.cancelledDownloads);
  final d = outcome.detailsNotRemoved ? ' $removeDetailsFailedSentence' : '';
  final text = switch (outcome) {
    PluginRemoved(:final remoteSession) =>
      remoteSession.mayRemain
          ? 'Removed $name.$c $_signOutFailedSentence'
          : c.isEmpty
          ? 'Removed $name'
          : 'Removed $name.$c',
    PluginRemovedWithLeftovers(:final remoteSession) =>
      'Removed $name, but some of its data could not be deleted yet. Golpo '
          'will try again the next time it starts.$c'
          '${remoteSession.mayRemain ? " $_signOutFailedSentence" : ""}',
    PluginRemoveNotInstalled() || PluginRemoveSuperseded() =>
      '$name was already removed${c.isEmpty ? "" : ".$c"}',
    PluginRemoveFailed() => null,
  };
  return text == null ? null : '$text$d';
}

/// What the screen says when removal failed and the plugin stays.
String removeFailedText(String name, {int cancelled = 0}) =>
    "Couldn't remove $name. It is still installed."
    '${cancelled > 0 ? " ${downloadsCountText(cancelled)} ${cancelled == 1 ? "was" : "were"} cancelled." : ""}'
    ' Try again.';

/// The account card's text while plugins cannot start.
const accountsUnavailableText =
    'Accounts are unavailable while plugins cannot start';

const unknownPluginTitle = "This plugin isn't installed";
const unknownPluginBody = 'It may have been removed.';
const backToPluginsLabel = 'Back to plugins';
const logLinkLabel = 'Activity log';
const logLinkHint = 'What this plugin did and any errors';

/// Reporting a problem with a plugin (open-store-plugins design D15).
const reportHeading = 'Help';
const reportLabel = 'Report a problem with this plugin';
const reportSpoken = '$reportLabel, opens GitHub in your browser';
const reportHint =
    'Opens GitHub in your browser. You need a GitHub account, and reports are '
    'public.';

/// On the sheet that shows the address first.
const reportSheetText =
    "GitHub gets this address when you choose Open. It holds only the plugin's "
    'name and version. Your report is public, needs a GitHub account and is '
    'sent only when you post it there.';

/// When no browser took the address; the page's address follows as text.
const reportFailedTitle = 'GitHub could not be opened';
const reportFailedText =
    'There may be no browser on this device. Open this address on another one '
    'and name the plugin and its version:';

const signInLabel = 'Sign in';
const signOutLabel = 'Sign out';

/// The sign-out confirmation: "Sign out of NAME?", one line of body, Cancel
/// as the safe default.
String signOutDialogTitle(String name) => 'Sign out of $name?';
const signOutDialogBody =
    'You will need to sign in again to use your account with this plugin.';
const signOutCancelLabel = 'Cancel';
const refreshLabel = 'Refresh';
const retryLabel = 'Try again';
const acknowledgeLabel = 'Got it';
const accountSeamMessage = "Signing in and out isn't available yet.";

/// Cuts [text] to [max] characters, ending with an ellipsis when it was cut.
/// Plugin text is only ever shown as plain text; this only limits its length.
String shortenShown(String text, int max) =>
    text.length <= max ? text : '${text.substring(0, max - 1)}\u2026';

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// "5 March", or "5 March 2025" when [when] is in an earlier year than [now]
/// (local time). The spec's example reads "5 March, Dracula, ..."; the app's
/// relative-age helper does not produce that, so records use this one.
String acquisitionDateText(DateTime when, DateTime now) {
  final w = when.toLocal();
  final n = now.toLocal();
  final day = '${w.day} ${_monthNames[w.month - 1]}';
  return w.year == n.year ? day : '$day ${w.year}';
}

String _attemptCost(int credits) => switch (credits) {
  <= 0 => 'free',
  1 => '1 credit',
  _ => '$credits credits',
};

String _attemptOutcome(AcquisitionOutcome o) => switch (o) {
  AcquisitionOutcome.pending => 'pending',
  AcquisitionOutcome.completed => 'completed',
  AcquisitionOutcome.failed => 'failed',
  AcquisitionOutcome.cancelled => 'cancelled',
  AcquisitionOutcome.unknown => 'result unknown',
  AcquisitionOutcome.unverified => 'not verified',
};

/// One record as one sentence, also what a screen reader says: "5 March,
/// Dracula, 1 credit, completed", with the error code when there is one.
/// [now] is passed in so tests do not depend on the clock.
String acquisitionRecordSentence(AcquisitionAttempt a, DateTime now) {
  final title = shortenShown(
    a.title,
    AcquisitionHistoryLimits.maxShownTitleChars,
  );
  final code = a.errorCode;
  final error = code == null || code.isEmpty
      ? ''
      : ', error ${shortenShown(code, AcquisitionHistoryLimits.maxShownCodeChars)}';
  return '${acquisitionDateText(a.startedAt, now)}, $title, '
      '${_attemptCost(a.creditCost)}, '
      '${_attemptOutcome(a.outcome)}$error';
}

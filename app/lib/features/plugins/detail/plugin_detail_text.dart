import 'package:golpo/features/plugins/providers/plugin_models.dart';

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
/// sent when a book is imported (design W10, open question Q4).
const metadataDisclosureLine =
    'Looks up the title and author of books you import';

const noNetworkAccessLine = "This plugin can't connect to any website.";
const networkHeading = 'Connects to these websites';
const secureStorageLine = 'Stores sign-in tokens securely on this device';
const noCapabilitiesLine = 'This plugin does not declare any capabilities.';

/// "Signs in at login.mockstore.test".
String signInDomainLine(String domain) => 'Signs in at $domain';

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

const removeConfirmLabel = 'Remove';
const removeCancelLabel = 'Cancel';
const removingLabel = 'Removing…';

const _signOutFailedSentence =
    "Couldn't sign out of the store, so your session there may still be "
    "active. You can sign out on the store's website.";

/// The message after a removal, or null when the plugin is still installed
/// (a failure, shown on the screen instead).
String? removeOutcomeMessage(String name, PluginRemoveOutcome outcome) =>
    switch (outcome) {
      PluginRemoved(:final remoteSession) =>
        remoteSession.mayRemain
            ? 'Removed $name. $_signOutFailedSentence'
            : 'Removed $name',
      PluginRemovedWithLeftovers(:final remoteSession) =>
        'Removed $name, but some of its data could not be deleted yet. Golpo '
            'will try again the next time it starts.'
            '${remoteSession.mayRemain ? " $_signOutFailedSentence" : ""}',
      PluginRemoveNotInstalled() ||
      PluginRemoveSuperseded() => '$name was already removed',
      PluginRemoveFailed() => null,
    };

/// What the screen says when removal failed and the plugin stays.
String removeFailedText(String name) =>
    "Couldn't remove $name. It is still installed. Try again.";

/// The account card's text while plugins cannot start.
const accountsUnavailableText =
    'Accounts are unavailable while plugins cannot start';

const unknownPluginTitle = "This plugin isn't installed";
const unknownPluginBody = 'It may have been removed.';
const backToPluginsLabel = 'Back to plugins';
const logLinkLabel = 'Activity log';
const logLinkHint = 'What this plugin did and any errors';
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

// Every word the Notifications section of Settings shows or announces, in
// one place (add-playback task 4.9).

/// The section heading.
const notificationsHeading = 'Notifications';

/// The switch's title. Reads as "Sleep timer notifications, on" to a screen
/// reader.
const sleepTimerNotificationsTitle = 'Sleep timer';

/// What the switch is for.
const sleepTimerNotificationsSubtitle =
    'Shows the time left in the last minutes of a sleep timer.';

/// The spoken label of the switch (its state is added by the platform).
const sleepTimerNotificationsLabel = 'Sleep timer notifications';

/// Shown under the switch when it is on but the system blocks notifications
/// for Golpo (the prompt was answered with no and is not asked again).
const notificationsBlockedHint =
    'Notifications are off for Golpo. You can allow them in the system '
    'settings. Playback and its lock-screen controls, the sleep timer and '
    'downloads work without them.';

/// The title of the "Download progress" switch.
const downloadProgressNotificationsTitle = 'Download progress';

/// What the "Download progress" switch is for.
const downloadProgressNotificationsSubtitle =
    'Shows the queue while titles download in the background.';

/// The spoken label of the "Download progress" switch.
const downloadProgressNotificationsLabel = 'Download progress notifications';

/// Shown in place of the "Download progress" switch when this install has no
/// Live Activity part (the platform answered `unsupported`), so the missing
/// row is explained and not just gone (open-distribution-ios, "Entitlements
/// that sideloading cannot grant degrade gracefully").
const downloadProgressAbsentLine =
    'Progress on the lock screen is not available in this install. '
    'Download progress shows in the app, and Download finished and Needs '
    'attention still work.';

/// The title of the "Download finished" switch.
const downloadFinishedNotificationsTitle = 'Download finished';

/// What the "Download finished" switch is for.
const downloadFinishedNotificationsSubtitle =
    'Tells you when a title is ready to play.';

/// The spoken label of the "Download finished" switch.
const downloadFinishedNotificationsLabel = 'Download finished notifications';

/// The title of the "Needs attention" switch.
const downloadAttentionNotificationsTitle = 'Needs attention';

/// What the "Needs attention" switch is for.
const downloadAttentionNotificationsSubtitle =
    'Tells you when a download needs you, for example to sign in.';

/// The spoken label of the "Needs attention" switch.
const downloadAttentionNotificationsLabel = 'Needs attention notifications';

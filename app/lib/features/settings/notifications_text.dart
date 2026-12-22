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
    'settings. The sleep timer works without them.';

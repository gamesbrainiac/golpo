// Every word the "Find the place by listening" part of Settings shows or
// announces, in one place (locate-by-listening task 6.1).

/// The section heading.
const listeningHeading = 'Companion text';

/// The switch's title.
const listeningTitle = 'Find the place by listening';

/// The one sentence beside the switch: what it does, whose recognition it
/// uses, that the audio stays, and that the microphone is not used.
const listeningSentence =
    'Finds your place in the text by letting this device\'s own speech '
    'recognition read a few seconds of the audiobook; the audio stays on '
    'this device and the microphone is not used.';

/// The spoken label of the switch (its state is added by the platform).
const listeningLabel = 'Find the place by listening';

/// Shown while the device is asked what it can do.
const listeningChecking = 'Checking what this device can do...';

/// Shown while the system asks for its permission or loads language data.
const listeningLoading = 'Getting speech recognition ready...';

/// What the progress indicator says to a screen reader.
const listeningLoadingLabel = 'Getting speech recognition ready';

/// The question before language data is loaded.
String listeningDownloadQuestion(String? language) =>
    'To recognise ${language ?? 'this language'}, iOS has to download '
    'language data from Apple. Other apps on this device share it. '
    'Download it now?';

/// The answer that loads the language data.
const listeningDownloadYes = 'Download';

/// The answer that does not.
const listeningDownloadNo = 'Not now';

/// The language data is missing (refused, offline or gone).
String listeningDownloadMissing(String? language) =>
    'The language data for ${language ?? 'this language'} is missing, so '
    'listening cannot work. Go online and try again.';

/// The way to load it again.
const listeningTryAgain = 'Try again';

/// The listener refused the permission.
const listeningPermissionRefused =
    'Speech recognition is not allowed for Golpo. Allow it in the system '
    'settings to use this.';

/// The way to the system settings.
const listeningOpenSettings = 'Open settings';

/// The permission was there and is gone.
const listeningPermissionLost =
    'Golpo no longer has your permission for speech recognition, so listening '
    'cannot work.';

/// The way to ask for the permission again.
const listeningAllow = 'Allow';

/// The device does not know the language. A note: the switch still works for
/// books in other languages.
String listeningLanguageUnsupported(String? language) =>
    'This device does not recognise ${language ?? 'this language'} by '
    'itself; it works for books in other languages.';

/// The device or system version cannot do it.
const listeningDeviceUnsupported =
    'This device or system version cannot recognise speech by itself, so this '
    'cannot be turned on. Updating iOS may help.';

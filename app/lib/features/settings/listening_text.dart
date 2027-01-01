// Every word the "Find the place by listening" part of Settings shows or
// announces, in one place (locate-by-listening task 6.1).

/// The name of the row in Settings and of its page.
const listeningHeading = 'Finding your place';

/// The switch's title.
const listeningTitle = 'Find the place by listening';

/// The one sentence beside the switch: what it does, whose recognition it
/// uses, that the audio stays, and that the microphone is not used.
const listeningSentence =
    'Finds your place in the text by letting this device\'s own speech '
    'recognition read a few seconds of the audiobook; the audio stays on '
    'this device and the microphone is not used.';

/// The same on Android (owner's terms of 2026-12-28, design D6): what Android
/// asks for, what could happen on some devices, and that nothing is recorded.
const listeningSentenceAndroid =
    'Finds your place in the text by letting this device\'s own speech '
    'recognition read a few seconds of the audiobook; the audio stays on '
    'this device. Android asks for the microphone permission for this. Golpo '
    'does not use the microphone, and records and stores nothing. On some '
    'devices the microphone could open for up to 3 seconds. Golpo stops at '
    'once when Android reports a recording, and switches this off when the '
    'speech recognition does not keep to the audiobook.';

/// Below the switch while the listener has not been asked yet.
const listeningAsksOnce =
    'Golpo asks you once before it listens, when you first open the text of a '
    'book.';

/// Golpo's question, once, when the text of a book is first shown.
const listeningOffer =
    'When you play or pause, Golpo can find your place in the text by letting '
    'this device recognise a few seconds of the audiobook; the audio stays on '
    'this device.';

/// Yes to [listeningOffer]. "Not now" is [listeningDownloadNo].
const listeningOfferYes = 'Turn on';

/// Said after a no to any of the questions in the Text tab.
const listeningStaysOff =
    'Golpo does not listen. You can turn it on in Settings.';

/// Said after a no to the data of [language] while listening is on: the
/// estimate serves for that language, and listening goes on for the others.
String listeningLanguageDeclined(String language) =>
    'Golpo will not listen to books in $language, and uses its estimate '
    'there. It still listens to books in other languages. You can change this '
    'in Settings.';

/// Golpo's explanation, before Android asks whether Golpo may record audio.
const listeningExplanation =
    'Android will now ask whether Golpo may record audio. Its speech '
    'recognition needs that permission, although Golpo gives it only the '
    'sound of your audiobook. Golpo records and stores nothing. On some '
    'devices the microphone could open for up to 3 seconds. Golpo stops at '
    'once when Android reports a recording, and switches this off when the '
    'speech recognition does not keep to the audiobook.';

/// Goes on to Android's question.
const listeningExplanationYes = 'Continue';

/// A safeguard ended listening on this device.
const listeningMicrophoneRisk =
    'Golpo has switched this off, and it cannot be used on this device: the '
    'speech recognition of this device did not keep to the sound of the '
    'audiobook and may have opened the microphone. Golpo stopped it, and '
    'recorded and stored nothing.';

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

/// The same on Android.
String listeningDownloadQuestionAndroid(String? language) =>
    'To recognise ${language ?? 'this language'}, Android has to download '
    'language data. Other apps on this device share it. Download it now?';

/// The answer that loads the language data.
const listeningDownloadYes = 'Download';

/// The answer that does not.
const listeningDownloadNo = 'Not now';

/// The language data is missing (refused, offline or gone).
String listeningDownloadMissing(String? language) =>
    'The language data for ${language ?? 'this language'} is missing, so '
    'listening cannot work. Go online and try again.';

/// The same on Android, which may load it when it suits the device.
String listeningDownloadMissingAndroid(String? language) =>
    'The language data for ${language ?? 'this language'} is not here, so '
    'listening cannot work yet. Android may still be loading it. Go online '
    'and try again later.';

/// The way to load it again.
const listeningTryAgain = 'Try again';

/// The listener refused the permission.
const listeningPermissionRefused =
    'Speech recognition is not allowed for Golpo. Allow it in the system '
    'settings to use this.';

/// The same on Android.
const listeningPermissionRefusedAndroid =
    'Golpo does not have the microphone permission, which Android\'s speech '
    'recognition needs, so this stays off. You can allow it in the system '
    'settings.';

/// The way to the system settings.
const listeningOpenSettings = 'Open settings';

/// The permission was there and is gone.
const listeningPermissionLost =
    'Golpo no longer has your permission for speech recognition, so listening '
    'cannot work.';

/// The same on Android.
const listeningPermissionLostAndroid =
    'Golpo no longer has the microphone permission, which Android\'s speech '
    'recognition needs, so listening cannot work.';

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

/// The same on Android 13 and later; older ones have no switch.
const listeningDeviceUnsupportedAndroid =
    'This device cannot recognise speech by itself, so this cannot be turned '
    'on.';

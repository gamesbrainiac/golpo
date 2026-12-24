// Every word of the plugin settings rows. A setting's label and its enum
// option labels come from the plugin's manifest and are shown as plain text,
// exactly as the host delivered them.

const settingsHeading = 'Settings';
const settingsLoadErrorTitle = "Couldn't load the settings";
const settingsLoadErrorBody = 'Something went wrong reading them.';
const settingsNotAvailableBody = 'They will be available in a later update.';
const settingsRetryLabel = 'Try again';

const settingsLockedNote =
    "Settings can't be changed while this plugin is locked.";
const settingsDamagedNote =
    "Settings can't be changed while this plugin is damaged.";

const settingResetLabel = 'Reset to default';
const settingSaveLabel = 'Save';
const settingCancelLabel = 'Cancel';
const settingSavingLabel = 'Saving';
const settingEmptyValue = 'Empty';
const settingDefaultSuffix = 'default';
const settingTapHint = 'Double tap to change';
const settingOptionsHint = 'Double tap to choose';

String settingResetSpoken(String label) => 'Reset $label to default';

String settingSaveFailedText(String label) =>
    "Couldn't save $label. The previous value is kept.";

String settingResetFailedText(String label) =>
    "Couldn't reset $label. The previous value is kept.";

String settingEditTitle(String label) => label;

String settingValueSpoken(String value, {required bool isDefault}) =>
    isDefault ? '$value, $settingDefaultSuffix' : value;

/// The visible label of the "Include in search" switch on a plugin's screen.
const includeInSearchLabel = 'Include in search';

// The secret rows (API keys). Nothing here ever holds a typed value.

const secretSetLabel = 'Set';
const secretNotSetLabel = 'Not set';
const secretCheckingLabel = 'Checking';
const secretUnavailableLabel = 'Unavailable';
const secretReplaceLabel = 'Replace';
const secretRemoveLabel = 'Remove';
const secretFieldLabel = 'Key';
const secretBlankText = 'Enter a key or tap Cancel';
const secretTooLongText = 'That key is too long. Use at most 1024 characters.';
const secretInvalidText = "That key isn't valid text.";
const secretKeychainText =
    "Couldn't reach this device's keychain. Nothing was changed.";
const secretRemoveBody =
    'Downloads in progress keep using this key until they finish or are '
    'cancelled.';

String secretRowSpoken(String label, String state) => '$label, $state';

String secretSheetHint(bool isSet) => isSet
    ? 'The saved key is never shown. Paste a new one to replace it.'
    : 'Paste the key. It is stored in this device\'s keychain.';

String secretRemoveTitle(String label) => 'Remove $label?';

String secretSaveFailedText(String label) =>
    "Couldn't save $label. Nothing was changed.";

String secretRemoveFailedText(String label) =>
    "Couldn't remove $label. Nothing was changed.";

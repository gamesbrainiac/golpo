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

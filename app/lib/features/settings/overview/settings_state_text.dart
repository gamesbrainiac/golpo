// Every word of the state lines in the overview of Settings that the page of
// the section does not have already (settings-overview design D1 and D2).

/// Appearance: [mode] as its page calls it.
String themeState(String mode) => 'Theme: $mode';

const playbackState = 'Speed, skip buttons, sleep timer';

String notificationsState({required int on, required int of}) =>
    '$on of $of on';
const notificationsBlockedState = 'Off in the system settings';

const stateOn = 'On';
const stateOff = 'Off';

/// Finding your place: what keeps it from working.
const listeningImpossibleState = 'Not possible on this device';
const listeningPermissionState = 'Golpo does not have the permission';
const listeningDownloadState = 'The language data is missing';

const aiNotSetUpState = 'Not set up';
const aiNoneInUseState = 'No source is in use';
const aiRemovalUnfinishedState = 'A removed source is not deleted yet';
String aiSourceState(String source, String model) => '$source, $model';

String unlinkedTextsState(int count) => switch (count) {
  0 => 'None',
  1 => '1 text',
  _ => '$count texts',
};

const downloadsWifiState = 'Over Wi-Fi only';
const downloadsAnyNetworkState = 'Also over mobile data';

const watchedFolderRevokedState = 'Golpo can no longer open it';

String pluginsState(int count) =>
    count == 0 ? 'None installed' : '$count installed';

const backupState = 'Export or import your library';
const searchHistoryState = 'On this device only';
const acquisitionHistoryState = 'What plugins got for you';

String aboutState(String version) => 'Version $version';

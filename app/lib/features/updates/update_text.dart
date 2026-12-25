// The words of the open edition's update controls (add-open-distribution
// task 2.9). Only widgets built behind `updateChecksCompiledIn` use them, so
// a store binary holds none of this text in a reachable place.
import 'package:golpo/features/updates/release_version.dart';

String updateAvailableTitle(ReleaseVersion version) =>
    'Version ${version.name} is available';

const String updateDownloadLabel = 'Download';
const String updateDismissLabel = 'Dismiss';
const String updateDownloadFailed = 'Could not open the download';

String updateDownloadSemantics(ReleaseVersion version) =>
    'Download version ${version.name}';

String updateBannerSemantics(ReleaseVersion version, String summary) =>
    summary.isEmpty
    ? updateAvailableTitle(version)
    : '${updateAvailableTitle(version)}. $summary';

const String updateSwitchTitle = 'Check for updates';
const String updateSwitchSubtitle =
    'Asks GitHub for the newest version at most once a day. '
    'GitHub can see this device’s address. Nothing is downloaded until '
    'you tap Download.';

const String updateCheckNowLabel = 'Check now';
const String updateStatusLabel = 'Updates';
const String updateStatusChecking = 'Checking…';
const String updateStatusOff = 'Update checks are off';
const String updateStatusUpToDate = 'Up to date';
const String updateStatusLatest = 'You have the latest version';
const String updateStatusFailed = 'Could not check right now';

String updateStatusAvailable(ReleaseVersion version) =>
    'Version ${version.name} available';

String updateLastChecked(String? when) =>
    when == null ? 'Not checked yet' : 'Last checked $when';

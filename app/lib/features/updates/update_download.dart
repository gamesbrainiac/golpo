/// The Download action of the open edition's update banner (add-open-
/// distribution design D8, task 2.9): which APK, at which address, and the
/// hand-off to the system browser.
///
/// The app downloads and installs nothing itself. The address is built here
/// from the configured releases repository, the announced version and the
/// device's ABI, never taken from the release answer; [openUpdateDownload]
/// checks it again and refuses anything but HTTPS on [updateDownloadHost]
/// under `/<repo>/releases/download/`.
library;

import 'package:golpo/features/player/text/reader/external_link_sheet.dart'
    show ExternalLinkLauncher;
import 'package:golpo/features/updates/release_version.dart';
import 'package:golpo/features/updates/update_check_policy.dart';

/// The ABI of the APK to download: the first of [supported] (most preferred
/// first) that a release has an APK for, else `universal`.
String chooseUpdateAbi(Iterable<String> supported) {
  for (final abi in supported) {
    if (updateAbis.contains(abi)) return abi;
  }
  return updateUniversalAbi;
}

/// The name of the APK of [version] for [abi] (`golpo-open-1.5.0-arm64-v8a.apk`).
String updateAssetName(ReleaseVersion version, String abi) =>
    'golpo-open-${version.name}-$abi.apk';

/// The download address of [version] for a device supporting [supported]
/// ABIs, in the releases repository [repo] (`owner/name`).
Uri updateDownloadAddress({
  required String repo,
  required ReleaseVersion version,
  required Iterable<String> supported,
}) => Uri.https(
  updateDownloadHost,
  '/$repo/releases/download/${version.tag}/'
  '${updateAssetName(version, chooseUpdateAbi(supported))}',
);

/// Whether [address] may be handed to the browser: HTTPS, no user info, no
/// port, query or fragment, the host [updateDownloadHost] exactly, and a path
/// of the form `/<repo>/releases/download/<tag>/<asset>.apk` of [repo].
bool isAllowedDownloadAddress(Uri address, String repo) {
  if (address.scheme != 'https') return false;
  if (address.host != updateDownloadHost) return false;
  if (address.userInfo.isNotEmpty || address.hasPort) return false;
  if (address.hasQuery || address.hasFragment) return false;
  final parts = address.pathSegments;
  final repoParts = repo.split('/');
  if (parts.length != 6 || repoParts.length != 2) return false;
  if (parts[0] != repoParts[0] || parts[1] != repoParts[1]) return false;
  if (parts[2] != 'releases' || parts[3] != 'download') return false;
  if (ReleaseVersion.tryParseTag(parts[4]) == null) return false;
  return parts[5].startsWith('golpo-open-') && parts[5].endsWith('.apk');
}

/// Opens [address] in the system browser through [launcher] after
/// [isAllowedDownloadAddress]; false (and nothing opened) when it is
/// refused or the browser did not take it. Never throws.
Future<bool> openUpdateDownload(
  Uri address, {
  required String repo,
  required ExternalLinkLauncher launcher,
}) async {
  if (!isAllowedDownloadAddress(address, repo)) return false;
  try {
    return await launcher.open(address);
  } on Object {
    return false;
  }
}

final _markup = RegExp(r'^[\s#>*+\-`_]+');
final _unsafe = RegExp(
  r'[\u0000-\u001F\u007F-\u009F\u202A-\u202E\u2066-\u2069]',
);

/// A short plain-text summary of release [notes]: the first non-empty lines
/// with leading markup marks removed, control and bidirectional-override
/// characters dropped, cut at [updateNotesSummaryMaxChars]. The notes are
/// untrusted: this is text for display, never markup or a link.
String notesSummary(String notes) {
  final lines = <String>[];
  for (final raw in notes.split('\n')) {
    final line = raw.replaceAll(_unsafe, ' ').replaceFirst(_markup, '').trim();
    if (line.isEmpty) continue;
    lines.add(line);
    if (lines.length == updateNotesSummaryMaxLines) break;
  }
  final text = lines.join(' ');
  if (text.length <= updateNotesSummaryMaxChars) return text;
  return '${text.substring(0, updateNotesSummaryMaxChars - 1).trimRight()}…';
}

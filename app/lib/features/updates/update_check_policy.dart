/// Every limit and fixed value of the open edition's update check
/// (add-open-distribution design D8, task 2.8). One table: the checker, the
/// transport and the parser read their numbers here and nowhere else.
library;

import 'package:golpo/flavour/flavour.dart' show golpoFlavourDefine;
import 'package:golpo_plugin_host/golpo_plugin_host.dart' show golpoStoreSafe;

/// Whether this build contains the update check at all: only an open build
/// does. A compile-time constant, false in every store build
/// (`GOLPO_STORE_SAFE=true`, `GOLPO_FLAVOUR=store`), so every branch it
/// guards is dead code there and the tree shaker can drop the checker.
const bool updateChecksCompiledIn =
    !golpoStoreSafe && golpoFlavourDefine != 'store';

/// The one host the check talks to: the GitHub REST API (design D8).
const String releasesApiHost = 'api.github.com';

/// The host of the release page the app links to
/// (`https://github.com/<repo>/releases/tag/<tag>`). Never contacted by the
/// check; the link is built by the app, not taken from the answer.
const String releasesPageHost = 'github.com';

/// The `Accept` header GitHub documents for its REST API.
const String releasesAcceptHeader = 'application/vnd.github+json';

/// The `User-Agent` sent (GitHub refuses requests without one). Generic: no
/// version, device, locale or user detail.
const String releasesUserAgent = 'Golpo';

/// Shortest time between two automatic checks: 24 hours (android spec, "In-app
/// update check"). Counted from the last attempt that sent a request,
/// successful or not.
const Duration updateCheckInterval = Duration(hours: 24);

/// Longest a rate-limit answer (`x-ratelimit-reset`, `retry-after`) may hold
/// manual checks back: one interval, so a hostile or broken header cannot
/// silence the check for longer than the automatic throttle already does.
const Duration updateRateLimitMaxWait = updateCheckInterval;

/// Whole-request deadline (connect, TLS, head and body together): 20 s.
const Duration updateCheckDeadline = Duration(seconds: 20);

/// Largest response body read: 512 KiB. GitHub's latest-release document of
/// this project is a few KiB; a larger answer is refused, not truncated.
const int releaseResponseMaxBytes = 512 * 1024;

/// Longest accepted `tag_name`, in characters. `v9999.99.99-rc.98` is 17.
const int releaseTagMaxChars = 32;

/// Longest accepted release notes (`body`), in characters. GitHub allows
/// 125,000; the generated notes of design D7 are far shorter.
const int releaseNotesMaxChars = 20000;

/// Longest accepted stored `ETag`, in characters (the stored value goes back
/// out as `If-None-Match`).
const int releaseEtagMaxChars = 256;

/// The form of `GOLPO_RELEASES_REPO`: GitHub's owner and repository name
/// rules (owner 1 to 39 letters, digits or hyphens; name 1 to 100 letters,
/// digits, `.`, `_` or `-`). Anything else gives no checker.
final RegExp releasesRepoPattern = RegExp(
  r'^[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})/[A-Za-z0-9._-]{1,100}$',
);

/// Settings keys (the library database's key/value `settings` table, no
/// schema change). Values are text; unreadable values are ignored.
abstract final class UpdateCheckKeys {
  /// Milliseconds since the epoch (UTC) of the last attempt that sent a
  /// request.
  static const lastAttempt = 'updates.last_attempt_ms';

  /// The `ETag` of the last 200 answer; only sent together with [latest].
  static const etag = 'updates.etag';

  /// JSON `{"tag": ..., "notes": ...}` of the last 200 answer's release.
  static const latest = 'updates.latest';

  /// Milliseconds since the epoch before which a manual check is answered
  /// as rate limited without a request.
  static const notBefore = 'updates.not_before_ms';
}

/// Settings keys of the open edition's update controls (task 2.9). Both start
/// with `updates.`, so a library backup leaves them out like the keys above.
abstract final class UpdateControlKeys {
  /// `true` or `false`: the "Check for updates" switch. Unset means on.
  static const enabled = 'updates.enabled';

  /// The tag of the release whose banner the user dismissed.
  static const dismissed = 'updates.dismissed_tag';
}

/// Longest notes summary the banner shows, in characters.
const int updateNotesSummaryMaxChars = 140;

/// Most lines of the release notes the banner summary takes.
const int updateNotesSummaryMaxLines = 2;

/// The only asset host of a download: the releases page host (a download
/// address is `https://github.com/<repo>/releases/download/<tag>/<asset>`).
const String updateDownloadHost = releasesPageHost;

/// The ABIs a release has an APK for besides the universal one.
const List<String> updateAbis = ['arm64-v8a', 'armeabi-v7a', 'x86_64'];

/// The ABI name of the APK that runs everywhere.
const String updateUniversalAbi = 'universal';

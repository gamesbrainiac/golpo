/// What one update check found (add-open-distribution design D8, task 2.8).
///
/// The checker only reports: it never downloads, installs or opens anything.
/// Task 2.9 turns these into the banner, the About row and the messages of
/// the android spec's "In-app update check" scenarios.
library;

import 'package:golpo/features/updates/release_version.dart';

/// The result of `UpdateChecker.check`: one of the classes below.
sealed class UpdateCheckState {
  const UpdateCheckState();
}

/// A newer stable release exists ("Version 1.5.0 is available"). Comes from
/// a 200 answer, a 304 answer or, for a throttled automatic check, the last
/// stored answer.
final class UpdateAvailable extends UpdateCheckState {
  const UpdateAvailable({
    required this.version,
    required this.notes,
    required this.releasePage,
  });

  /// The newer version.
  final ReleaseVersion version;

  /// The release notes as plain text (may be empty). Untrusted: show as
  /// text, never as markup or a link target.
  final String notes;

  /// `https://github.com/<releases repo>/releases/tag/<tag>`, built by the
  /// app from the configured repository and the checked tag (never taken
  /// from the answer).
  final Uri releasePage;
}

/// The latest stable release is not newer than the installed version (or
/// the answer named a pre-release or draft, which is never offered). A
/// manual check says "You have the latest version"; an automatic one shows
/// nothing.
final class UpToDate extends UpdateCheckState {
  const UpToDate();
}

/// The releases repository has no stable release yet (404). Shown like
/// [UpToDate].
final class NoReleaseYet extends UpdateCheckState {
  const NoReleaseYet();
}

/// An automatic check inside the 24-hour throttle with nothing newer known:
/// no request was made and nothing is shown.
final class UpdateCheckNotDue extends UpdateCheckState {
  const UpdateCheckNotDue();
}

/// The device could not reach the service (name lookup, connection or
/// deadline). Quiet: the next automatic check is a day later.
final class UpdateCheckOffline extends UpdateCheckState {
  const UpdateCheckOffline();
}

/// The service limits requests (429, or 403 with GitHub's rate-limit
/// headers). Quiet: the next automatic check is a day later, and a manual
/// check before [retryAt] makes no request.
final class UpdateCheckRateLimited extends UpdateCheckState {
  const UpdateCheckRateLimited({this.retryAt});

  /// When the service said it accepts requests again, when it said so
  /// (at most `updateRateLimitMaxWait` ahead).
  final DateTime? retryAt;
}

/// Why a check could not be done ([UpdateCheckFailed]).
enum UpdateCheckProblem {
  /// The answer was not a release document this app accepts: not JSON, the
  /// wrong shape or types, a field too long, a tag the release tool would
  /// refuse, or too large a body.
  unreadableAnswer,

  /// An HTTP status other than 200, 304, 403/429 rate limit and 404,
  /// including any redirect (none is followed).
  unexpectedStatus,

  /// TLS, protocol or address-safety failure of the connection.
  connectionRefused,

  /// The installed version is not a release version (a development build),
  /// so nothing can be compared.
  installedVersionUnknown,

  /// The settings store could not be read or written; no request is sent
  /// when the throttle cannot be recorded.
  storage,
}

/// The check could not be done ("could not check right now"). Never an
/// offer to update.
final class UpdateCheckFailed extends UpdateCheckState {
  const UpdateCheckFailed(this.problem);

  final UpdateCheckProblem problem;
}

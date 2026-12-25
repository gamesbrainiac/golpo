/// The open edition's update check (add-open-distribution design D8, task
/// 2.8; android spec, "In-app update check").
///
/// One check is at most one `GET /repos/<owner>/<name>/releases/latest` to
/// [releasesApiHost] (that endpoint already leaves out drafts and
/// pre-releases), with the stored `ETag` as `If-None-Match`. What it finds
/// is an [UpdateCheckState]; the checker never downloads, installs or opens
/// anything.
///
/// Throttle: an automatic check ([UpdateChecker.check] without `manual`)
/// sends a request only when the last attempt that sent one is at least
/// [updateCheckInterval] ago, across restarts (the time is stored before the
/// request goes out, so a crash or a failure still counts). A stored time
/// more than one interval in the future (the clock was set back) counts as
/// due. A manual check skips the throttle but not a rate limit the service
/// announced: until then it answers [UpdateCheckRateLimited] without a
/// request. Concurrent calls share one request.
///
/// Every answer is untrusted: anything but a well-formed release document
/// whose tag `tools/release/version.mjs` would accept ends in
/// [UpdateCheckFailed], never in an exception or an offer to update. A
/// release marked draft or pre-release, or with a release-candidate tag, is
/// never offered.
///
/// Stored (settings keys of [UpdateCheckKeys], no schema change): the last
/// attempt time, the `ETag` and release of the last 200 answer (so a 304 or
/// a throttled start can still show an available update), and the
/// rate-limit time.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:golpo/features/updates/release_version.dart';
import 'package:golpo/features/updates/releases_transport.dart';
import 'package:golpo/features/updates/update_check_policy.dart';
import 'package:golpo/features/updates/update_check_state.dart';
import 'package:golpo_core/golpo_core.dart' show SettingsStore;
import 'package:golpo_plugin_host/golpo_plugin_host.dart' show usableValidator;

/// See the library comment.
final class UpdateChecker {
  /// [releasesRepo] is `owner/name` ([releasesRepoPattern]; anything else
  /// throws [ArgumentError]); [installedVersion] the app's version name;
  /// [clock] the time source (UTC is used).
  UpdateChecker({
    required String releasesRepo,
    required this._transport,
    required this._settings,
    required String installedVersion,
    this._clock = DateTime.now,
  }) : _repo = _checkedRepo(releasesRepo),
       _installed = ReleaseVersion.tryParseName(installedVersion);

  final String _repo;
  final ReleasesTransport _transport;
  final SettingsStore _settings;
  final ReleaseVersion? _installed;
  final DateTime Function() _clock;
  Future<UpdateCheckState>? _running;

  static String _checkedRepo(String repo) {
    if (!releasesRepoPattern.hasMatch(repo)) {
      throw ArgumentError.value(repo, 'releasesRepo', 'Not owner/name');
    }
    return repo;
  }

  /// The one URL the checker requests.
  Uri get latestReleaseUrl =>
      Uri.https(releasesApiHost, '/repos/$_repo/releases/latest');

  /// The page of [version] in the releases repository.
  Uri releasePageOf(ReleaseVersion version) =>
      Uri.https(releasesPageHost, '/$_repo/releases/tag/${version.tag}');

  /// Checks for a newer stable release. [manual] is the user's "Check for
  /// updates": it skips the 24-hour throttle. Never throws.
  Future<UpdateCheckState> check({bool manual = false}) =>
      _running ??= _guarded(manual).whenComplete(() => _running = null);

  Future<UpdateCheckState> _guarded(bool manual) async {
    try {
      return await _check(manual);
    } on Object {
      // Defence in depth: every expected failure is mapped below.
      return const UpdateCheckFailed(UpdateCheckProblem.unreadableAnswer);
    }
  }

  Future<UpdateCheckState> _check(bool manual) async {
    final installed = _installed;
    if (installed == null) {
      return const UpdateCheckFailed(
        UpdateCheckProblem.installedVersionUnknown,
      );
    }
    final now = _clock().toUtc();
    final _Stored stored;
    try {
      stored = await _load();
    } on Object {
      return const UpdateCheckFailed(UpdateCheckProblem.storage);
    }
    final notBefore = stored.notBefore;
    final limited = notBefore != null && now.isBefore(notBefore);
    if (manual && limited) return UpdateCheckRateLimited(retryAt: notBefore);
    if (!manual && (limited || !_due(now, stored.lastAttempt))) {
      final cached = stored.release;
      return cached == null
          ? const UpdateCheckNotDue()
          : _compare(cached, installed, quietWhenCurrent: true);
    }
    try {
      await _settings.setInt(
        UpdateCheckKeys.lastAttempt,
        now.millisecondsSinceEpoch,
      );
    } on Object {
      // Without a recorded attempt the throttle cannot hold: send nothing.
      return const UpdateCheckFailed(UpdateCheckProblem.storage);
    }
    final etag = stored.release == null ? null : stored.etag;
    final ReleasesAnswer answer;
    try {
      answer = await _transport.get(requestFor(etag));
    } on ReleasesTransportException catch (e) {
      return switch (e.failure) {
        ReleasesTransportFailure.offline => const UpdateCheckOffline(),
        ReleasesTransportFailure.tooLarge => const UpdateCheckFailed(
          UpdateCheckProblem.unreadableAnswer,
        ),
        ReleasesTransportFailure.refused => const UpdateCheckFailed(
          UpdateCheckProblem.connectionRefused,
        ),
      };
    }
    return _onAnswer(answer, stored, installed, now);
  }

  /// The request of one check, with [etag] as `If-None-Match` when usable.
  ReleasesRequest requestFor(String? etag) {
    final validator = _usableEtag(etag);
    return ReleasesRequest(latestReleaseUrl, {
      'accept': releasesAcceptHeader,
      'user-agent': releasesUserAgent,
      'if-none-match': ?validator,
    });
  }

  Future<UpdateCheckState> _onAnswer(
    ReleasesAnswer answer,
    _Stored stored,
    ReleaseVersion installed,
    DateTime now,
  ) async {
    switch (answer.status) {
      // not-a-limit: HTTP status OK
      case 200:
        final release = parseReleaseDocument(answer.body);
        if (release == null) {
          return const UpdateCheckFailed(UpdateCheckProblem.unreadableAnswer);
        }
        if (release.ignored) {
          await _quietly(() async {
            await _settings.remove(UpdateCheckKeys.latest);
            await _settings.remove(UpdateCheckKeys.etag);
          });
          return const UpToDate();
        }
        await _quietly(() async {
          await _settings.setString(
            UpdateCheckKeys.latest,
            jsonEncode({'tag': release.version.tag, 'notes': release.notes}),
          );
          final etag = _usableEtag(answer.headers['etag']);
          if (etag == null) {
            await _settings.remove(UpdateCheckKeys.etag);
          } else {
            await _settings.setString(UpdateCheckKeys.etag, etag);
          }
          await _settings.remove(UpdateCheckKeys.notBefore);
        });
        return _compare(release, installed, quietWhenCurrent: false);
      // not-a-limit: HTTP status Not Modified
      case 304:
        final cached = stored.release;
        if (cached == null) {
          await _quietly(() => _settings.remove(UpdateCheckKeys.etag));
          return const UpdateCheckFailed(UpdateCheckProblem.unexpectedStatus);
        }
        return _compare(cached, installed, quietWhenCurrent: false);
      // not-a-limit: HTTP status Not Found
      case 404:
        await _quietly(() async {
          await _settings.remove(UpdateCheckKeys.latest);
          await _settings.remove(UpdateCheckKeys.etag);
        });
        return const NoReleaseYet();
      // not-a-limit: HTTP statuses Forbidden and Too Many Requests
      case 403 || 429:
        final headers = answer.headers;
        final limited =
            answer.status == 429 ||
            headers['x-ratelimit-remaining'] == '0' ||
            headers.containsKey('retry-after');
        if (!limited) {
          return const UpdateCheckFailed(UpdateCheckProblem.unexpectedStatus);
        }
        final retryAt = rateLimitRetryAt(headers, now);
        if (retryAt != null) {
          await _quietly(
            () => _settings.setInt(
              UpdateCheckKeys.notBefore,
              retryAt.millisecondsSinceEpoch,
            ),
          );
        }
        return UpdateCheckRateLimited(retryAt: retryAt);
      default:
        return const UpdateCheckFailed(UpdateCheckProblem.unexpectedStatus);
    }
  }

  UpdateCheckState _compare(
    CheckedRelease release,
    ReleaseVersion installed, {
    required bool quietWhenCurrent,
  }) {
    if (release.version.isNewerThan(installed)) {
      return UpdateAvailable(
        version: release.version,
        notes: release.notes,
        releasePage: releasePageOf(release.version),
      );
    }
    return quietWhenCurrent ? const UpdateCheckNotDue() : const UpToDate();
  }

  static bool _due(DateTime now, DateTime? last) {
    if (last == null) return true;
    final since = now.difference(last);
    return since >= updateCheckInterval || since <= -updateCheckInterval;
  }

  Future<_Stored> _load() async {
    final last = await _settings.getInt(UpdateCheckKeys.lastAttempt);
    final notBefore = await _settings.getInt(UpdateCheckKeys.notBefore);
    final latest = await _settings.getString(UpdateCheckKeys.latest);
    final etag = await _settings.getString(UpdateCheckKeys.etag);
    return _Stored(
      lastAttempt: _time(last),
      notBefore: _time(notBefore),
      release: latest == null ? null : _storedRelease(latest),
      etag: _usableEtag(etag),
    );
  }

  /// Writes after an answer: a failed write must not turn a good answer
  /// into an error (the attempt time is already stored).
  static Future<void> _quietly(Future<void> Function() write) async {
    try {
      await write();
    } on Object {
      // Best effort.
    }
  }
}

final class _Stored {
  const _Stored({
    required this.lastAttempt,
    required this.notBefore,
    required this.release,
    required this.etag,
  });

  final DateTime? lastAttempt;
  final DateTime? notBefore;
  final CheckedRelease? release;
  final String? etag;
}

/// A release document that passed every check.
final class CheckedRelease {
  const CheckedRelease(this.version, this.notes, {required this.ignored});

  final ReleaseVersion version;
  final String notes;

  /// Draft, pre-release or a release-candidate tag: never offered.
  final bool ignored;
}

DateTime? _time(int? millis) {
  // not-a-limit: DateTime's own range, in milliseconds
  const range = 8640000000000000;
  if (millis == null || millis < 0 || millis > range) return null;
  return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
}

String? _usableEtag(String? value) {
  final text = usableValidator(value);
  if (text == null || text.length > releaseEtagMaxChars) return null;
  return text;
}

/// [body] as a release document of GitHub's `releases/latest`, or null when
/// it is not one this app accepts: not UTF-8 JSON, not an object, a
/// `tag_name` that is not a string of at most [releaseTagMaxChars] or that
/// the release tool would refuse, `draft` or `prerelease` not a boolean, or
/// a `body` that is neither null nor a string of at most
/// [releaseNotesMaxChars]. Other fields are ignored. Never throws.
CheckedRelease? parseReleaseDocument(Uint8List body) {
  if (body.length > releaseResponseMaxBytes) return null;
  final Object? json;
  try {
    json = jsonDecode(utf8.decode(body));
  } on Object {
    return null;
  }
  if (json is! Map<String, Object?>) return null;
  final tag = json['tag_name'];
  final draft = json['draft'];
  final prerelease = json['prerelease'];
  final notes = json['body'];
  if (tag is! String || tag.length > releaseTagMaxChars) return null;
  if (draft is! bool || prerelease is! bool) return null;
  if (notes != null &&
      (notes is! String || notes.length > releaseNotesMaxChars)) {
    return null;
  }
  final version = ReleaseVersion.tryParseTag(tag);
  if (version == null) return null;
  return CheckedRelease(
    version,
    (notes as String?) ?? '',
    ignored: draft || prerelease || version.isPreRelease,
  );
}

CheckedRelease? _storedRelease(String text) {
  try {
    final json = jsonDecode(text);
    if (json is! Map<String, Object?>) return null;
    final tag = json['tag'];
    final notes = json['notes'];
    if (tag is! String || tag.length > releaseTagMaxChars) return null;
    if (notes is! String || notes.length > releaseNotesMaxChars) return null;
    final version = ReleaseVersion.tryParseTag(tag);
    if (version == null || version.isPreRelease) return null;
    return CheckedRelease(version, notes, ignored: false);
  } on Object {
    return null;
  }
}

/// When a rate-limited answer says requests are accepted again: from
/// `retry-after` (seconds) or else `x-ratelimit-reset` (epoch seconds),
/// clamped to [now] .. [now] + [updateRateLimitMaxWait]; null when neither
/// header is a plain number.
DateTime? rateLimitRetryAt(Map<String, String> headers, DateTime now) {
  final latest = now.add(updateRateLimitMaxWait);
  DateTime clamp(DateTime t) =>
      t.isBefore(now) ? now : (t.isAfter(latest) ? latest : t);
  final digits = RegExp(r'^\d{1,10}$');
  final after = headers['retry-after']?.trim();
  if (after != null && digits.hasMatch(after)) {
    return clamp(now.add(Duration(seconds: int.parse(after))));
  }
  final reset = headers['x-ratelimit-reset']?.trim();
  if (reset != null && digits.hasMatch(reset)) {
    return clamp(
      DateTime.fromMillisecondsSinceEpoch(int.parse(reset) * 1000, isUtc: true),
    );
  }
  return null;
}

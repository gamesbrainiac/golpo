/// Release versions and their order, by the rules of
/// `tools/release/version.mjs` (add-open-distribution design D2).
///
/// A tag is `v<major>.<minor>.<patch>` or `v<major>.<minor>.<patch>-rc.<n>`
/// and nothing else: no spaces, no leading zeros, no other pre-release label,
/// no build metadata; minor and patch 0 to 99; n 1 to 98; the version code
/// `major*1_000_000 + minor*10_000 + patch*100 + rc` (rc 99 for a stable tag)
/// at most 2,100,000,000. Versions are ordered by that code, so a release
/// candidate sorts below its stable release. The table of cases in
/// `tools/release/test/version-cases.json` is checked against both this file
/// and the tool, so the two cannot drift apart silently.
library;

final _tag = RegExp(
  r'^v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-rc\.(0|[1-9]\d*))?$',
);

// not-a-limit: the version-code rule of design D2 (shared with version.mjs)
const _stableRc = 99;
// not-a-limit: Android's version-code ceiling, as in version.mjs
const _maxVersionCode = 2100000000;

/// One release version.
final class ReleaseVersion implements Comparable<ReleaseVersion> {
  const ReleaseVersion._(this.major, this.minor, this.patch, this.rc);

  final int major;
  final int minor;
  final int patch;

  /// The release candidate number, or null for a stable release.
  final int? rc;

  /// Whether this is a release candidate (a GitHub pre-release).
  bool get isPreRelease => rc != null;

  /// The Android version code of design D2.
  int get code =>
      major * 1000000 + minor * 10000 + patch * 100 + (rc ?? _stableRc);

  /// The version name: the tag without its `v` (`1.5.0`, `1.5.0-rc.1`).
  String get name => '$major.$minor.$patch${rc == null ? '' : '-rc.$rc'}';

  /// The tag (`v1.5.0`).
  String get tag => 'v$name';

  /// [text] as a tag (`v1.5.0`), or null when the release tool would refuse
  /// it. Never throws.
  static ReleaseVersion? tryParseTag(String text) {
    final m = _tag.firstMatch(text);
    if (m == null) return null;
    // A major of more than four digits exceeds the code ceiling anyway;
    // checking first keeps int.parse away from huge digit strings.
    if (m.group(1)!.length > 4) return null;
    final major = int.parse(m.group(1)!);
    final minor = _small(m.group(2)!);
    final patch = _small(m.group(3)!);
    final rcText = m.group(4);
    final rc = rcText == null ? null : _small(rcText);
    // not-a-limit: the 0..99 field rule of design D2
    if (minor == null || minor > 99 || patch == null || patch > 99) {
      return null;
    }
    // not-a-limit: the rc 1..98 rule of design D2
    if (rcText != null && (rc == null || rc < 1 || rc > 98)) return null;
    final version = ReleaseVersion._(major, minor, patch, rc);
    if (version.code > _maxVersionCode) return null;
    return version;
  }

  /// [text] as a version name (`1.5.0`, no `v`), or null when the release
  /// tool would refuse it.
  static ReleaseVersion? tryParseName(String text) =>
      text.startsWith('v') ? null : tryParseTag('v$text');

  static int? _small(String digits) =>
      // not-a-limit: three digits are enough to see a field above 99
      digits.length > 3 ? null : int.parse(digits);

  @override
  int compareTo(ReleaseVersion other) => code.compareTo(other.code);

  /// Whether this version is newer than [other].
  bool isNewerThan(ReleaseVersion other) => code > other.code;

  @override
  bool operator ==(Object other) =>
      other is ReleaseVersion && other.code == code;

  @override
  int get hashCode => code.hashCode;

  @override
  String toString() => name;
}

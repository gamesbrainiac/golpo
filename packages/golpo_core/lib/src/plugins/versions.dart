/// Version value types used by plugin manifests.
library;

/// A semantic version (`major.minor.patch[-pre][+build]`), ordered per
/// semver 2.0.0 (build metadata is ignored when comparing).
class SemanticVersion implements Comparable<SemanticVersion> {
  const SemanticVersion(
    this.major,
    this.minor,
    this.patch, {
    this.preRelease = const [],
    this.build = '',
  });

  static final _pattern = RegExp(
    r'^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)'
    r'(?:-((?:0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*)'
    r'(?:\.(?:0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*))*))?'
    r'(?:\+([0-9a-zA-Z-]+(?:\.[0-9a-zA-Z-]+)*))?$',
  );

  final int major;
  final int minor;
  final int patch;

  /// Dot-separated pre-release identifiers, empty for a release.
  final List<String> preRelease;

  /// Build metadata, empty when absent.
  final String build;

  /// Parses [text], or returns null when it is not a semantic version.
  static SemanticVersion? tryParse(String text) {
    final m = _pattern.firstMatch(text);
    if (m == null) return null;
    final major = int.tryParse(m[1]!);
    final minor = int.tryParse(m[2]!);
    final patch = int.tryParse(m[3]!);
    if (major == null || minor == null || patch == null) return null;
    return SemanticVersion(
      major,
      minor,
      patch,
      preRelease: m[4] == null ? const [] : List.unmodifiable(m[4]!.split('.')),
      build: m[5] ?? '',
    );
  }

  @override
  int compareTo(SemanticVersion other) {
    var c = major.compareTo(other.major);
    if (c != 0) return c;
    c = minor.compareTo(other.minor);
    if (c != 0) return c;
    c = patch.compareTo(other.patch);
    if (c != 0) return c;
    if (preRelease.isEmpty && other.preRelease.isEmpty) return 0;
    if (preRelease.isEmpty) return 1;
    if (other.preRelease.isEmpty) return -1;
    final n = preRelease.length < other.preRelease.length
        ? preRelease.length
        : other.preRelease.length;
    for (var i = 0; i < n; i++) {
      final a = preRelease[i];
      final b = other.preRelease[i];
      final ai = int.tryParse(a);
      final bi = int.tryParse(b);
      if (ai != null && bi != null) {
        c = ai.compareTo(bi);
      } else if (ai != null) {
        c = -1;
      } else if (bi != null) {
        c = 1;
      } else {
        c = a.compareTo(b);
      }
      if (c != 0) return c;
    }
    return preRelease.length.compareTo(other.preRelease.length);
  }

  bool operator <(SemanticVersion other) => compareTo(other) < 0;
  bool operator <=(SemanticVersion other) => compareTo(other) <= 0;
  bool operator >(SemanticVersion other) => compareTo(other) > 0;
  bool operator >=(SemanticVersion other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) =>
      other is SemanticVersion &&
      other.major == major &&
      other.minor == minor &&
      other.patch == patch &&
      other.build == build &&
      other.preRelease.join('.') == preRelease.join('.');

  @override
  int get hashCode =>
      Object.hash(major, minor, patch, build, preRelease.join('.'));

  @override
  String toString() =>
      '$major.$minor.$patch'
      '${preRelease.isEmpty ? '' : '-${preRelease.join('.')}'}'
      '${build.isEmpty ? '' : '+$build'}';
}

/// A plugin API version, `major.minor`.
class ApiVersion implements Comparable<ApiVersion> {
  const ApiVersion(this.major, this.minor);

  static final _pattern = RegExp(r'^(0|[1-9]\d*)\.(0|[1-9]\d*)$');

  final int major;
  final int minor;

  /// Parses `major.minor`, or returns null for anything else.
  static ApiVersion? tryParse(String text) {
    final m = _pattern.firstMatch(text);
    if (m == null) return null;
    final major = int.tryParse(m[1]!);
    final minor = int.tryParse(m[2]!);
    if (major == null || minor == null) return null;
    return ApiVersion(major, minor);
  }

  @override
  int compareTo(ApiVersion other) {
    final c = major.compareTo(other.major);
    return c != 0 ? c : minor.compareTo(other.minor);
  }

  bool operator <(ApiVersion other) => compareTo(other) < 0;
  bool operator <=(ApiVersion other) => compareTo(other) <= 0;
  bool operator >(ApiVersion other) => compareTo(other) > 0;
  bool operator >=(ApiVersion other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) =>
      other is ApiVersion && other.major == major && other.minor == minor;

  @override
  int get hashCode => Object.hash(major, minor);

  @override
  String toString() => '$major.$minor';
}

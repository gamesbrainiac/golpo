/// Where an open-edition Android copy was installed from, as far as the
/// platform says (add-open-distribution task 1.8). Pure: no channel, no
/// wording (the words are in `install_source_text.dart`).
library;

/// The cases About tells apart.
enum InstallSourceKind {
  /// The platform did not say: About omits the installer line.
  unknown,

  /// A downloaded file opened with the system package installer.
  direct,

  /// A named store or installer app.
  named,
}

/// The mapped installer of this copy.
final class InstallSource {
  const InstallSource._(this.kind, this.name);

  /// Not revealed.
  static const unknown = InstallSource._(InstallSourceKind.unknown, null);

  /// Installed from a downloaded file.
  static const direct = InstallSource._(InstallSourceKind.direct, null);

  /// Installed by the app called [name] (a known store's name, or the raw
  /// package name of an installer this table does not know).
  const InstallSource.named(String this.name) : kind = InstallSourceKind.named;

  /// Which case.
  final InstallSourceKind kind;

  /// The installer's name for [InstallSourceKind.named]; null otherwise.
  final String? name;

  @override
  bool operator ==(Object other) =>
      other is InstallSource && other.kind == kind && other.name == name;

  @override
  int get hashCode => Object.hash(kind, name);

  @override
  String toString() => 'InstallSource($kind, $name)';
}

/// The system package installers: an APK opened from a download or a file
/// manager ends up installed by one of these.
const Set<String> systemPackageInstallers = {
  'com.android.packageinstaller',
  'com.google.android.packageinstaller',
  'com.samsung.android.packageinstaller',
  'com.miui.packageinstaller',
};

/// Installers whose app name is certain.
const Map<String, String> knownInstallers = {
  'com.android.vending': 'Google Play',
  'com.amazon.venezia': 'Amazon Appstore',
  'com.sec.android.app.samsungapps': 'Galaxy Store',
  'org.fdroid.fdroid': 'F-Droid',
  'com.aurora.store': 'Aurora Store',
  'com.looker.droidify': 'Droid-ify',
  'dev.imranr.obtainium': 'Obtainium',
};

/// Longest package name accepted (Android's own limit is 255).
const int maxInstallerPackageChars = 255;

final RegExp _packageName = RegExp(
  r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$',
);

/// Maps the installer package [name] the platform gave (null when it gave
/// none) to a case. A null, empty or malformed name is [InstallSource.unknown]
/// (a hostile name is never shown); a system installer is
/// [InstallSource.direct]; a known store is named; any other well-formed
/// package is named by its package name. Nothing is guessed.
InstallSource installSourceFromPackage(String? name) {
  if (name == null) return InstallSource.unknown;
  final package = name.trim();
  if (package.isEmpty ||
      package.length > maxInstallerPackageChars ||
      !_packageName.hasMatch(package)) {
    return InstallSource.unknown;
  }
  if (systemPackageInstallers.contains(package)) return InstallSource.direct;
  return InstallSource.named(knownInstallers[package] ?? package);
}

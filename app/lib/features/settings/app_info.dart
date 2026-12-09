import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// The app's version and build number as the platform reports them.
class AppInfo {
  const AppInfo({required this.version, required this.buildNumber});

  /// What is shown when the platform cannot tell the version.
  static const unknown = AppInfo(version: 'Unknown', buildNumber: '');

  final String version;
  final String buildNumber;
}

/// The app's version info. `main` reads it once before the first frame and
/// overrides this provider; the default is [AppInfo.unknown].
final appInfoProvider = Provider<AppInfo>((ref) => AppInfo.unknown);

/// Reads the platform's package info, falling back to [AppInfo.unknown] when
/// the read fails.
Future<AppInfo> loadAppInfo() async {
  try {
    final info = await PackageInfo.fromPlatform();
    return AppInfo(version: info.version, buildNumber: info.buildNumber);
  } on Object {
    return AppInfo.unknown;
  }
}

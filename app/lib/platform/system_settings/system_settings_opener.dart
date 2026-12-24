import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens this app's page in the system settings (where the user can allow
/// notifications). Never opens a web page or any address a notification or
/// a plugin supplied.
abstract interface class SystemSettingsOpener {
  /// Opens the page; false when it could not be opened. Never throws.
  Future<bool> openAppSettings();
}

/// The real opener. Android goes through [openAndroid] (the activity's
/// existing `openSettings` method, which opens the app's details page); iOS
/// opens the fixed `app-settings:` address, which iOS answers with the app's
/// settings page. Other platforms do nothing.
final class PlatformSystemSettingsOpener implements SystemSettingsOpener {
  /// [openAndroid] and [launch] are seams for tests; [platform] defaults to
  /// the running one.
  PlatformSystemSettingsOpener({
    required this.openAndroid,
    Future<bool> Function(Uri address)? launch,
    TargetPlatform? platform,
  }) : _launch = launch ?? launchUrl,
       _platform = platform ?? (kIsWeb ? null : defaultTargetPlatform);

  /// Opens the app's details page on Android.
  final Future<bool> Function() openAndroid;
  final Future<bool> Function(Uri address) _launch;
  final TargetPlatform? _platform;

  /// The fixed iOS address of the app's own settings page.
  static final Uri iosAppSettings = Uri.parse('app-settings:');

  @override
  Future<bool> openAppSettings() async {
    try {
      return switch (_platform) {
        TargetPlatform.android => await openAndroid(),
        TargetPlatform.iOS => await _launch(iosAppSettings),
        _ => false,
      };
    } on Object catch (error) {
      debugPrint('System settings not opened: ${error.runtimeType}');
      return false;
    }
  }
}

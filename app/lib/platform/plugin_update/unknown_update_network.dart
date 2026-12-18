import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// The app's [UpdateNetwork] until a platform connectivity service is
/// chosen (task 6.14 of add-plugin-runtime).
///
/// The app has no connectivity package and no new dependency is allowed, so
/// it cannot tell Wi-Fi from mobile data. Update checks are Wi-Fi only (the
/// plugin-management spec; design D14), so an unknown network is treated as
/// "not on Wi-Fi": no scheduled check ever uses mobile data by mistake. Only
/// a check the user starts by hand ("Check for updates") runs.
final class UnknownUpdateNetwork implements UpdateNetwork {
  const UnknownUpdateNetwork();

  @override
  Future<bool> isOnWifi() async => false;
}

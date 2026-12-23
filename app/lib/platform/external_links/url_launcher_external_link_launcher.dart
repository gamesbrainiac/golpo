import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo/features/player/text/reader/external_link_target.dart';
import 'package:url_launcher/url_launcher.dart';

// Opens a confirmed address of a book in the system browser (add-companion-
// texts, owner decision of 2026-12-22: the `url_launcher` package, app only,
// behind the reader's [ExternalLinkLauncher]). The confirmation sheet has
// already classified the address; this checks it again, so nothing but a
// plain http or https address with a host and no user info is ever launched.

/// Launches [address] in [mode]; the package in production, a fake in tests.
typedef LaunchAddress = Future<bool> Function(Uri address, LaunchMode mode);

Future<bool> _systemLaunch(Uri address, LaunchMode mode) =>
    launchUrl(address, mode: mode);

/// Opens addresses in the system browser (never an in-app web view).
final class UrlLauncherExternalLinkLauncher implements ExternalLinkLauncher {
  const UrlLauncherExternalLinkLauncher() : _launch = _systemLaunch;

  /// Launches through [launch] instead of the package (tests).
  const UrlLauncherExternalLinkLauncher.withLaunch(this._launch);

  final LaunchAddress _launch;

  /// True when [address] may be launched: http or https, a host, and no user
  /// info (`user:pass@host`). Anything else launches nothing.
  static bool isLaunchable(Uri address) {
    final scheme = address.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return false;
    if (address.host.isEmpty) return false;
    if (address.userInfo.isNotEmpty) return false;
    // Only exactly what the sheet showed: the address must be its own
    // resolved form (ASCII host), so nothing else reaches the browser.
    final resolved = resolveExternalLink(address.toString());
    return resolved != null && resolved.launchUri.toString() == '$address';
  }

  /// Returns true when the system browser took the address. Never throws:
  /// a refused address, a platform error or a missing browser is false.
  @override
  Future<bool> open(Uri address) async {
    if (!isLaunchable(address)) return false;
    try {
      return await _launch(address, LaunchMode.externalApplication);
    } on Object {
      return false;
    }
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo/platform/external_links/url_launcher_external_link_launcher.dart';

/// The launcher the reader opens confirmed links with: the system browser.
/// Tests override it (see `quietExternalLinkLauncherOverride`).
final externalLinkLauncherProvider = Provider<ExternalLinkLauncher>(
  (ref) => const UrlLauncherExternalLinkLauncher(),
);

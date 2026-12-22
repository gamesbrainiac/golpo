import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo/platform/external_links/external_link_providers.dart';

/// The default of every app-level widget test: a launcher that opens nothing,
/// so no test reaches the `url_launcher` platform channel.
Override quietExternalLinkLauncherOverride() => externalLinkLauncherProvider
    .overrideWithValue(const UnwiredExternalLinkLauncher());

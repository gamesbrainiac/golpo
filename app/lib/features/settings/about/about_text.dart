import 'package:golpo/flavour/flavour.dart';

/// The words About uses for the build flavour ("Store edition" and
/// "Open edition").
String editionName(Flavour flavour) => switch (flavour) {
  Flavour.store => 'Store edition',
  Flavour.open => 'Open edition',
};

/// The one-line description both editions show: any plugin can be installed
/// from a link. It names no other edition and no distribution channel.
const String pluginInstallLine = 'Plugins can be installed from links.';

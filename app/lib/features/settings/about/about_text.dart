import 'package:golpo/flavour/flavour.dart';

/// The words About uses for the build flavour ("Store edition" and
/// "Open edition"). Kept apart from the widget so a store build's widget
/// code never names the open channel's line.
String editionName(Flavour flavour) => switch (flavour) {
  Flavour.store => 'Store edition',
  Flavour.open => 'Open edition',
};

/// The one-line description of what the open edition adds. Only the open
/// flavour's About builds it.
const String openEditionLine = 'Plugins can be installed from links.';

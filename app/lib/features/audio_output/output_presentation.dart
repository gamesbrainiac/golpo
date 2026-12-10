import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// How an output route looks and is read (spec "Output route display": an
// icon for the kind, the device name in the accessible label, never text
// alone). The picker (group 7) reuses these.

/// The icon for [route]: its kind's, or "volume off" when no output exists.
IconData outputIcon(OutputRoute route) =>
    route.available ? outputKindIcon(route.kind) : Icons.volume_off;

/// The icon for an output [kind].
IconData outputKindIcon(OutputKind kind) => switch (kind) {
  OutputKind.phoneSpeaker => Icons.smartphone,
  OutputKind.wiredHeadphones => Icons.headphones,
  OutputKind.bluetooth => Icons.bluetooth_audio,
  OutputKind.car => Icons.directions_car,
  OutputKind.airPlay => Icons.airplay,
  OutputKind.cast => Icons.cast,
  OutputKind.unknown => Icons.speaker,
};

/// The short name of an output [kind], also the text under the icon.
String outputKindName(OutputKind kind) => switch (kind) {
  OutputKind.phoneSpeaker => 'Phone',
  OutputKind.wiredHeadphones => 'Headphones',
  OutputKind.bluetooth => 'Bluetooth',
  OutputKind.car => 'Car',
  OutputKind.airPlay => 'AirPlay',
  OutputKind.cast => 'Cast',
  OutputKind.unknown => 'Speaker',
};

/// The text under the icon of [route].
String outputText(OutputRoute route) =>
    route.available ? outputKindName(route.kind) : 'No output';

/// What a screen reader says for [route]: "Output: Buds, Bluetooth" with a
/// device name, "Output: Bluetooth" without, "Output: none available" when
/// there is no output. A name equal to the kind's name is not repeated.
String outputLabel(OutputRoute route) {
  if (!route.available) return 'Output: none available';
  final kind = outputKindName(route.kind);
  final name = route.name?.trim();
  if (name == null || name.isEmpty || name == kind) return 'Output: $kind';
  return 'Output: $name, $kind';
}

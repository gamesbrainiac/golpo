import 'package:golpo/platform/audio/system_volume_port.dart';

/// A [SystemVolumePort] holding a number.
final class FakeSystemVolumePort implements SystemVolumePort {
  /// The volume now; null makes the port unavailable.
  double? volume = 0.4;

  /// The values passed to [setVolume], in order.
  final List<double> sets = [];

  @override
  Future<double?> current() async => volume;

  @override
  Future<void> setVolume(double value) async {
    sets.add(value);
    volume = value;
  }
}

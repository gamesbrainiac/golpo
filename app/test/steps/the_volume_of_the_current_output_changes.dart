import 'package:flutter_test/flutter_test.dart';

import '../support/player_harness.dart';

/// Usage: the volume of the current output changes
Future<void> theVolumeOfTheCurrentOutputChanges(WidgetTester tester) async {
  final volume = testPlayer.volume;
  expect(volume.sets, isNotEmpty);
  expect(volume.volume, isNot(testPlayer.volumeBefore));
  expect(volume.volume, greaterThan(testPlayer.volumeBefore!));
}

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';

import '../support/player_harness.dart';

/// Usage: the user moves the volume control
Future<void> theUserMovesTheVolumeControl(WidgetTester tester) async {
  testPlayer.volumeBefore = testPlayer.volume.volume;
  await tester.drag(find.byKey(playOnVolumeKey), const Offset(120, 0));
  await tester.pumpAndSettle();
}

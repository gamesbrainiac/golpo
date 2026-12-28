@Tags(['audio-output'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/play_on_harness.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';

/// Volume boost is a local-only effect (task 7.12): on a Cast speaker it is
/// left off, the setting stays on and the picker says so.
void main() {
  Future<void> openPickerOnKitchen(WidgetTester tester) async {
    testPlayer.cast.addDevice(kitchen);
    await openPlayOnPicker(tester);
    await tester.tap(rowNamed('Kitchen'));
    await settlePlayer(tester);
    await tester.pumpAndSettle();
    expectRow('Kitchen', OutputKind.cast, current: true);
  }

  testWidgets('boost on: the picker notes it on Cast and not on the phone', (
    tester,
  ) async {
    await ensureBookLoaded(tester);
    await appEngine(tester).setVolumeBoost(on: true);
    await tester.pumpAndSettle();
    await openPickerOnKitchen(tester);
    expect(find.byKey(playOnBoostNoteKey), findsOneWidget);
    expect(find.text('Boost unavailable on this output'), findsOneWidget);
    expect(appEngine(tester).volumeBoost, isTrue);
    expect(testPlayer.speaker.volume, lessThanOrEqualTo(1));
    await tester.tap(rowNamed('This phone'));
    // Closing a stream subscription completes in the real zone.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pumpAndSettle();
    expectRow('This phone', OutputKind.phoneSpeaker, current: true);
    expect(find.byKey(playOnBoostNoteKey), findsNothing);
  });

  testWidgets('boost off: no note on Cast', (tester) async {
    await ensureBookLoaded(tester);
    await openPickerOnKitchen(tester);
    expect(find.byKey(playOnBoostNoteKey), findsNothing);
  });
}

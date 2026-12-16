import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/output_presentation.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo_core/golpo_core.dart';

/// Usage: the output control shows the phone icon and not the word {'Phone'} alone
Future<void> theOutputControlShowsThePhoneIconAndNotTheWordAlone(
  WidgetTester tester,
  String word,
) async {
  final control = find.byKey(playerOutputKey);
  expect(
    find.descendant(
      of: control,
      matching: find.byIcon(outputKindIcon(OutputKind.phoneSpeaker)),
    ),
    findsOneWidget,
  );
  expect(find.descendant(of: control, matching: find.text(word)), findsOne);
}

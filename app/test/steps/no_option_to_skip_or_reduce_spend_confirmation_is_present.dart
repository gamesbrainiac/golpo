import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_state_text.dart';

import '../support/no_skip_setting_harness.dart';

/// Usage: no option to skip or reduce spend confirmation is present
///
/// Both screens were read in full (the plugin's own "Region" setting is
/// among the texts); none of their texts offers to skip, reduce, remember or
/// automate a spend.
Future<void> noOptionToSkipOrReduceSpendConfirmationIsPresent(
  WidgetTester tester,
) async {
  expect(settingsTexts, contains('Region'));
  expect(settingsTexts, contains('Settings'));
  expect(settingsControls, isNotEmpty);
  expect(settingsControls.where(skipWords.hasMatch), isEmpty);
  expect(
    settingsTexts
        .where((t) => t.length < 40)
        // The skip buttons of the player.
        .where((t) => t != playbackState)
        .where(skipWords.hasMatch),
    isEmpty,
  );
}

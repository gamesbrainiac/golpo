// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_text_tab_is_following_in_landscape.dart';
import './../../../steps/the_audio_advances.dart';
import './../../../steps/autoscroll_behaves_as_in_portrait.dart';

void main() {
  group('''Auto-scroll while following''', () {
    testWidgets('''Landscape''', (tester) async {
      await theTextTabIsFollowingInLandscape(tester);
      await theAudioAdvances(tester);
      await autoscrollBehavesAsInPortrait(tester);
    }, tags: ['wip']);
  });
}

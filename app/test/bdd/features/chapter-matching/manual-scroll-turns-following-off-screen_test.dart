// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_reader_is_following.dart';
import './../../../steps/the_user_drags_the_text.dart';
import './../../../steps/autoscroll_stops_the_marker_keeps_tracking_the_estimate_and_the_indicator_is_shown_as_off.dart';
import './../../../steps/following_is_off.dart';
import './../../../steps/the_user_taps.dart';
import './../../../steps/the_reader_scrolls_to_the_estimated_paragraph_and_autoscroll_resumes.dart';

void main() {
  group('''Manual scroll turns following off''', () {
    testWidgets('''User scrolls''', (tester) async {
      await theReaderIsFollowing(tester);
      await theUserDragsTheText(tester);
      await autoscrollStopsTheMarkerKeepsTrackingTheEstimateAndTheIndicatorIsShownAsOff(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Resume''', (tester) async {
      await followingIsOff(tester);
      await theUserTaps(tester, 'Estimated position');
      await theReaderScrollsToTheEstimatedParagraphAndAutoscrollResumes(tester);
    }, tags: ['wip']);
  });
}

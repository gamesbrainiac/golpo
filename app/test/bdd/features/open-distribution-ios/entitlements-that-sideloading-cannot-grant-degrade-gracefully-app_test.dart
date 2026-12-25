// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['open-distribution-ios', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_app_detects_that_a_capability_is_not_granted.dart';
import './../../../steps/it_disables_the_feature_explains_why_in_plain_language_and_does_not_crash.dart';

void main() {
  group(
    '''Entitlements that sideloading cannot grant degrade gracefully''',
    () {
      testWidgets('''Unavailable capability at run time''', (tester) async {
        await theAppDetectsThatACapabilityIsNotGranted(tester);
        await itDisablesTheFeatureExplainsWhyInPlainLanguageAndDoesNotCrash(
          tester,
        );
      }, tags: ['wip']);
    },
  );
}

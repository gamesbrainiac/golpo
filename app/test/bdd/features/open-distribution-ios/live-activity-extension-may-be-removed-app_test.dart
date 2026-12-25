// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['open-distribution-ios', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_app_runs_without_the_extension.dart';
import './../../../steps/downloads_start_and_finish_normally_and_no_error_appears.dart';

void main() {
  group('''Live Activity extension may be removed''', () {
    testWidgets('''Extension removed''', (tester) async {
      await theAppRunsWithoutTheExtension(tester);
      await downloadsStartAndFinishNormallyAndNoErrorAppears(tester);
    }, tags: ['wip']);
  });
}

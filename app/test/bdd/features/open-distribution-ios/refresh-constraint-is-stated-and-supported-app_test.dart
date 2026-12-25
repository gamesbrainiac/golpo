// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['open-distribution-ios', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_opens_about_in_the_open_ios_app.dart';
import './../../../steps/it_shows_a_short_note_that_altstore_must_refresh_the_app_regularly.dart';

void main() {
  group('''Refresh constraint is stated and supported''', () {
    testWidgets('''About shows the note''', (tester) async {
      await theUserOpensAboutInTheOpenIosApp(tester);
      await itShowsAShortNoteThatAltstoreMustRefreshTheAppRegularly(tester);
    }, tags: ['wip']);
  });
}

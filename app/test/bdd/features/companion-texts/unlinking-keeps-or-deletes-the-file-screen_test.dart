// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['companion-texts', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_player_shows_the_text_tab_of.dart';
import './../../../steps/the_link_of_is_removed.dart';
import './../../../steps/the_player_shows_the_cover_view.dart';
import './../../../steps/the_text_switch_is_hidden.dart';

void main() {
  group('''Unlinking keeps or deletes the file screen''', () {
    testWidgets('''Unlink while the Text tab is open''', (tester) async {
      await thePlayerShowsTheTextTabOf(tester, 'Dracula');
      await theLinkOfIsRemoved(tester, 'Dracula');
      await thePlayerShowsTheCoverView(tester);
      await theTextSwitchIsHidden(tester);
    }, tags: ['wip']);
  });
}

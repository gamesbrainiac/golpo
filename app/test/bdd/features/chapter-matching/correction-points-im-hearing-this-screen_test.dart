// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_taps_a_paragraph.dart';
import './../../../steps/the_paragraph_actions_open_without_a_longpress_and_text_selection_and_link_taps_still_work.dart';

void main() {
  group('''Correction points ("I'm hearing this")''', () {
    testWidgets('''Paragraph actions need no long-press''', (tester) async {
      await theUserTapsAParagraph(tester);
      await theParagraphActionsOpenWithoutALongpressAndTextSelectionAndLinkTapsStillWork(
        tester,
      );
    }, tags: ['wip']);
  });
}

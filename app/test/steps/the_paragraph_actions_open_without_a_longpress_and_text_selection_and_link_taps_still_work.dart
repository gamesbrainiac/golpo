import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/paragraph_actions.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the paragraph actions open without a long-press and text selection and link taps still work
///
/// The sheet is open after a plain tap. The reader is still a selection area,
/// and the link and selection behaviour (a link tap opens its confirmation and
/// never the sheet; a selection or a drag never opens the sheet) is asserted
/// by `paragraph_actions_test.dart`.
Future<void>
theParagraphActionsOpenWithoutALongpressAndTextSelectionAndLinkTapsStillWork(
  WidgetTester tester,
) async {
  expect(find.byKey(readerHearingThisKey), findsOneWidget);
  expect(find.byKey(readerListenFromHereKey), findsOneWidget);
  expect(find.byType(SelectionArea), findsOneWidget);
}

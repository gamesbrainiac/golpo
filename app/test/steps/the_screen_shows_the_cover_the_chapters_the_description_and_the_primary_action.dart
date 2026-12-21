import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';

import '../support/book_detail_harness.dart';

/// Usage: the screen shows the cover, {'Dracula'}, {'Bram Stoker'}, {'Alex Clarke'}, {'12 h'}, the chapters, the description and the primary action {'Use 1 credit'}
Future<void> theScreenShowsTheCoverTheChaptersTheDescriptionAndThePrimaryAction(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
  String param4,
  String param5,
) async {
  expect(find.byKey(pluginBookCoverKey), findsOneWidget);
  expect(find.text(param1), findsWidgets);
  expect(find.text(param2), findsWidgets);
  expect(find.text('Narrated by $param3'), findsOneWidget);
  expect(find.text(param4), findsOneWidget);
  expect(find.text('Chapters (24)'), findsOneWidget);
  expect(find.text(scenarioDescription), findsOneWidget);
  expect(find.text(param5), findsOneWidget);
}

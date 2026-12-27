import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_report_section.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the screen says {'GitHub could not be opened'} and shows {'https://github.com/gamesbrainiac/golpo/issues/new'} as text that can be copied
Future<void> theScreenSaysAndShowsAsTextThatCanBeCopied(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(find.text(param1).hitTestable(), findsOneWidget);
  final page = find.byKey(detailReportPageKey);
  expect(page.hitTestable(), findsOneWidget);
  expect(tester.widget<SelectableText>(page).data, param2);
}

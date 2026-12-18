import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';

/// Usage: it announces the title {'Dracula'}, the plugin name {'Mock Store'} and the cost {'1 credit'}
///
/// The sheet's one summary node reads all three, and the sheet said the same
/// words when it opened.
Future<void> itAnnouncesTheTitleThePluginNameAndTheCost(
  WidgetTester tester,
  String title,
  String pluginName,
  String cost,
) async {
  final label = tester.getSemantics(find.byKey(spendSummaryKey)).label;
  expect(label, contains(title));
  expect(label, contains(pluginName));
  expect(label, contains(cost));
  final said = tester.takeAnnouncements().map((a) => a.message).join(' ');
  expect(said, contains(title));
  expect(said, contains(pluginName));
  expect(said, contains(cost));
}

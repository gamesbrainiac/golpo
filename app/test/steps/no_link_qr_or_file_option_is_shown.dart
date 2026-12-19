import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/add_plugin_screen.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';

/// Usage: no link, QR or file option is shown
Future<void> noLinkQrOrFileOptionIsShown(WidgetTester tester) async {
  expect(find.byKey(addPluginLinkAreaKey), findsNothing);
  expect(find.byKey(installUrlFieldKey), findsNothing);
  expect(find.byKey(installUrlButtonKey), findsNothing);
  expect(find.byKey(installQrButtonKey), findsNothing);
  expect(find.byKey(installFileButtonKey), findsNothing);
}

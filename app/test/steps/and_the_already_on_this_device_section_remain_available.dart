import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/link/link_text_row.dart';
import 'package:golpo/features/companion_text/link/link_text_screen.dart';

/// Usage: {'Choose a file'} and the Already on this device section remain available
Future<void> andTheAlreadyOnThisDeviceSectionRemainAvailable(
  WidgetTester tester,
  String action,
) async {
  expect(find.text(action), findsOneWidget);
  expect(find.byKey(linkTextChooseFileKey).hitTestable(), findsOneWidget);
  expect(find.text('Already on this device'), findsOneWidget);
  expect(find.byKey(linkTextDeviceKey('f1')).hitTestable(), findsOneWidget);
}

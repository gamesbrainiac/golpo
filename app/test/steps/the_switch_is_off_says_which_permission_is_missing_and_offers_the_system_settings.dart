import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_section.dart';
import 'package:golpo/features/settings/listening_text.dart';

import '../support/listening_harness.dart';

/// Usage: the switch is off, says which permission is missing and offers the system settings
Future<void>
theSwitchIsOffSaysWhichPermissionIsMissingAndOffersTheSystemSettings(
  WidgetTester tester,
) async {
  expect(listeningSwitchIsOn(tester), isFalse);
  expect(listeningStatusText(tester), listeningPermissionRefused);
  expect(listeningStatusText(tester), contains('Speech recognition'));
  expect(listeningSettingsOpened, 0);
  await tester.tap(find.byKey(listeningOpenSettingsKey));
  await tester.pumpAndSettle();
  expect(listeningSettingsOpened, 1);
}

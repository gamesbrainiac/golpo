// The switch of the remove question for the details a plugin added (task 3.4
// of complete-book-details, design D9): its wording and default, the removal
// that stays done when the details cannot be removed, and goldens in light,
// dark and large text. Regenerate the goldens from the `app/` directory with:
//   fvm flutter test --update-goldens test/features/plugins/remove_details_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/detail/plugin_remove_dialog.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../../support/device_fixtures.dart';
import '../../support/library_harness.dart';
import '../../support/plugin_details_removal_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/shell_harness.dart';

Future<void> _openQuestion(
  WidgetTester tester, {
  bool dark = false,
  double textScale = 1,
}) async {
  if (textScale != 1) useDevice(tester, phone, textScale: textScale);
  final s = pluginScenario;
  s.plugin('Mock Store');
  s.host.removeResult = Removed(
    'mock-store',
    RemoveReport(signOut: RemoteSignOut.notNeeded, steps: const []),
  );
  await setDeviceBrightness(tester, dark ? 'dark' : 'light');
  await pumpGolpoApp(
    tester,
    location: detailLocationOf('Mock Store'),
    overrides: s.overrides(),
  );
  await tester.dragUntilVisible(
    find.byKey(detailRemoveKey),
    find.byKey(detailListKey),
    const Offset(0, -200),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(detailRemoveKey));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a plugin that added nothing has no switch', (tester) async {
    await _openQuestion(tester);
    expect(find.byKey(removeDialogKey), findsOneWidget);
    expect(find.byKey(removeDetailsSwitchKey), findsNothing);
  });

  testWidgets('the label counts one book in the singular', (tester) async {
    await seedPluginDetails(1);
    await _openQuestion(tester);
    expect(
      find.text('Also remove the details it added to 1 book'),
      findsOneWidget,
    );
  });

  testWidgets('the line under the switch says what will happen', (
    tester,
  ) async {
    await seedPluginDetails(2);
    await _openQuestion(tester);
    expect(find.text(removeDetailsStaySentence), findsOneWidget);
    expect(find.text(removeDetailsGoSentence), findsNothing);
    await tester.tap(find.byKey(removeDetailsSwitchKey));
    await tester.pumpAndSettle();
    expect(find.text(removeDetailsStaySentence), findsNothing);
    expect(find.text(removeDetailsGoSentence), findsOneWidget);
  });

  testWidgets('cancelling removes neither the plugin nor the details', (
    tester,
  ) async {
    await seedPluginDetails(2);
    await _openQuestion(tester);
    await tester.tap(find.byKey(removeDetailsSwitchKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(removeCancelKey));
    await tester.pumpAndSettle();
    expect(pluginScenario.host.removeResult, isNotNull);
    await expectPluginDetailsKept();
  });

  testWidgets('when the details cannot be removed the plugin is still '
      'removed and the user is told', (tester) async {
    await seedPluginDetails(2);
    await testLibrary.db.customStatement(
      'CREATE TRIGGER keep BEFORE DELETE ON book_details '
      "BEGIN SELECT RAISE(ABORT, 'no'); END",
    );
    await _openQuestion(tester);
    await tester.tap(find.byKey(removeDetailsSwitchKey));
    await tester.pumpAndSettle();
    await tester.pump(removeConfirmArmDelay + const Duration(seconds: 1));
    await tester.tap(find.byKey(removeConfirmKey));
    await tester.pumpAndSettle();
    expect(find.textContaining('Removed Mock Store'), findsOneWidget);
    expect(find.textContaining(removeDetailsFailedSentence), findsOneWidget);
    await expectPluginDetailsKept();
  });

  for (final (name, dark, scale) in [
    ('light', false, 1.0),
    ('dark', true, 1.0),
    ('large_text', false, 2.0),
  ]) {
    testWidgets(
      'golden: the question with the switch, $name',
      tags: ['golden'],
      (tester) async {
        await seedPluginDetails(40);
        await _openQuestion(tester, dark: dark, textScale: scale);
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byKey(removeDialogKey),
          matchesGoldenFile('goldens/remove_details_$name.png'),
        );
        // Whatever the text size, the switch can be scrolled to and used.
        await tester.ensureVisible(find.byKey(removeDetailsSwitchKey));
        await tester.tap(find.byKey(removeDetailsSwitchKey));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}

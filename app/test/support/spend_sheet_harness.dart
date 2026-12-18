// Shared by the "Confirmation sheet is accessible" widget steps: the real
// spend confirmation sheet, opened by a button over a fake offer. No host.
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_controller.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

const _openKey = ValueKey('spend-sheet-open');

/// What the running "Confirmation sheet is accessible" scenario was given.
final class SpendSheetScenario {
  SpendSheetScenario({
    required this.title,
    required this.pluginName,
    required this.credits,
  });

  final String title;
  final String pluginName;
  final int credits;

  /// The words the sheet reads for its summary, once it is open.
  String? summary;
}

SpendSheetScenario? spendSheetScenario;

/// Pumps a screen with a button that asks the confirmation sheet about the
/// offer; the sheet is not open yet.
Future<void> pumpSpendSheetHost(
  WidgetTester tester, {
  required String title,
  required String pluginName,
  required int credits,
}) async {
  final scenario = spendSheetScenario = SpendSheetScenario(
    title: title,
    pluginName: pluginName,
    credits: credits,
  );
  final controller = SpendConfirmationController(
    SpendConfirmationIssuer(now: () => DateTime.utc(2026, 12, 10, 12)),
  );
  final offer = SpendOffer.fromDetails(
    'mock.store',
    PluginBookDetails(
      item: PluginBookItem(
        id: 'B001',
        title: scenario.title,
        authors: const ['Bram Stoker'],
        availability: CreditAvailability(scenario.credits),
      ),
      acquireMethods: const [AcquireMethod.credit],
    ),
  )!;
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: GolpoTheme.dark(),
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              key: _openKey,
              onPressed: () => controller.confirm(
                context,
                offer: offer,
                pluginName: scenario.pluginName,
                trustLabel: 'Unverified',
                creditBalance: 3,
              ),
              child: const Text('Get'),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Opens the sheet and waits until its confirm button is armed.
Future<void> openSpendSheet(WidgetTester tester) async {
  await tester.tap(find.byKey(_openKey));
  await tester.pumpAndSettle();
  expect(find.byKey(spendSheetKey), findsOneWidget);
  await tester.pump(spendConfirmArmDelay);
  await tester.pumpAndSettle();
}

// The AI summaries page with something typed that is not saved, and the
// question about it (settings-overview design D7).
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/unsaved_input.dart';
import 'package:material_ui/material_ui.dart';

import 'ai_server_harness.dart';
import 'settings_overview_harness.dart';
import 'settings_section.dart';
import 'shell_harness.dart';

const typedAddress = 'https://attic.example/v1';
const typedToken = 'sk-typed-and-not-saved-4713';

final unsavedQuestion = find.widgetWithText(Dialog, unsavedInputTitle);

/// Opens the page over the overview and types [address] and [token]. [saved]:
/// the source at [homeAddress] is set up.
Future<void> openTypedAiPage(
  WidgetTester tester, {
  bool saved = false,
  String? address,
  String? token,
}) async {
  leaveForDownloads = _tapDownloads;
  await openFullOverview(tester, aiAddress: saved ? homeAddress : null);
  await openSettingsSection(tester, SettingsSection.aiSummaries);
  await typeAi(tester, address: address, token: token);
}

Future<void> typeAi(
  WidgetTester tester, {
  String? address,
  String? token,
}) async {
  if (address != null) {
    await tester.enterText(find.byKey(aiServerAddressKey), address);
  }
  if (token != null) {
    await tester.enterText(find.byKey(aiServerTokenKey), token);
  }
  await tester.pumpAndSettle();
}

/// The fields of the open page hold just this.
void expectTyped(WidgetTester tester, {String address = '', String? token}) {
  String text(Key key) =>
      tester.widget<TextField>(find.byKey(key)).controller!.text;
  expect(text(aiServerAddressKey), address);
  if (find.byKey(aiServerTokenKey).evaluate().isNotEmpty || token != null) {
    expect(text(aiServerTokenKey), token ?? '');
  }
}

/// The question is open; answers it.
Future<void> answerUnsaved(WidgetTester tester, {required bool leave}) async {
  expect(unsavedQuestion, findsOneWidget);
  await tester.tap(
    find.byKey(leave ? unsavedInputLeaveKey : unsavedInputKeepKey),
  );
  await tester.pumpAndSettle();
  expect(unsavedQuestion, findsNothing);
}

/// Android's Back.
Future<void> goBackInSystem(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

/// How the scenario leaves for the Downloads tab.
Future<void> Function(WidgetTester tester) leaveForDownloads = _tapDownloads;

Future<void> _tapDownloads(WidgetTester tester) async {
  await tester.tap(navDestination('Downloads'));
  await tester.pumpAndSettle();
}

/// As a tap on a notification does.
Future<void> goToDownloads(WidgetTester tester) =>
    goTo(tester, AppRoutes.downloads);

Future<void> goTo(WidgetTester tester, String location) async {
  GoRouter.of(tester.element(find.byType(Scaffold).first)).go(location);
  await tester.pumpAndSettle();
}

/// Every text drawn in [within].
List<String> wordsIn(WidgetTester tester, Finder within) => [
  for (final text in tester.widgetList<RichText>(
    find.descendant(of: within, matching: find.byType(RichText)),
  ))
    text.text.toPlainText(),
];

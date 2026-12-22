import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';

import '../features/book_detail/library_book_harness.dart';
import '../support/companion_card_harness.dart';
import '../support/replace_unlink_harness.dart';

/// Usage: the user chose a new text to link over it and the replace confirmation is shown
///
/// Opens the book's screen with the real replace flow and the real
/// confirmation, taps Change and lets the fake picker answer.
Future<void> theUserChoseANewTextToLinkOverItAndTheReplaceConfirmationIsShown(
  WidgetTester tester,
) async {
  final scenario = cardScenario;
  scenario.picker.next = const PickedTextFile(
    name: 'Dracula (revised).epub',
    sizeBytes: 2000000,
    path: '/cache/Dracula.epub',
  );
  final state = scenario.port.currentState;
  final port = ReplaceCardPort(scenario.flow, state)
    ..current = textLink(scenario.bookTitle);
  await openLibraryBook(
    tester,
    scenario.book!,
    overrides: [companionTextCardPortProvider.overrideWithValue(port)],
  );
  port.confirmations = ProviderScope.containerOf(
    tester.element(find.byKey(companionCardKey)),
  ).read(companionTextConfirmationsProvider);
  await tester.ensureVisible(find.byKey(companionChangeKey));
  await tester.pump();
  await tester.tap(find.byKey(companionChangeKey));
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(find.byKey(companionReplaceDialogKey), findsOneWidget);
}

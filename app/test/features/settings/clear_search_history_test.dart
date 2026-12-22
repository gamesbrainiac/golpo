import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/search_history_section.dart';
import 'package:golpo/features/settings/search_history_text.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/search_history_harness.dart';
import '../../support/shell_harness.dart';

/// Opens Settings, taps "Clear search history" and returns once the dialog
/// is showing.
Future<void> _openDialog(WidgetTester tester) async {
  await pumpGolpoApp(tester, location: AppRoutes.settings);
  // The list builds its sections lazily and this one is below the fold.
  await tester.scrollUntilVisible(
    find.byKey(searchHistoryClearKey),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(find.byKey(searchHistoryClearKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(searchHistoryClearKey));
  await tester.pumpAndSettle();
  expect(find.text(searchHistoryConfirmTitle), findsOneWidget);
}

/// Lets the store's real (asynchronous) work finish, then redraws.
Future<void> _finishStoreWork(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await tester.pump();
}

Future<List<String>> _stored(WidgetTester tester) async =>
    (await tester.runAsync(() async => (await searchHistoryStore()).list())) ??
    const <String>[];

void main() {
  testWidgets('confirming clears the history and says so', (tester) async {
    await tester.runAsync(() => seedSearchHistory(['dracula', 'emma']));
    await _openDialog(tester);
    await tester.tap(find.widgetWithText(TextButton, searchHistoryConfirm));
    await tester.pumpAndSettle();
    await _finishStoreWork(tester);

    expect(find.text(searchHistoryConfirmTitle), findsNothing);
    expect(find.text(searchHistoryCleared), findsOneWidget);
    expect(await _stored(tester), isEmpty);
  });

  testWidgets('cancel keeps the history', (tester) async {
    await tester.runAsync(() => seedSearchHistory(['dracula', 'emma']));
    await _openDialog(tester);
    await tester.tap(find.widgetWithText(TextButton, searchHistoryCancel));
    await tester.pumpAndSettle();

    expect(find.text(searchHistoryConfirmTitle), findsNothing);
    expect(find.text(searchHistoryCleared), findsNothing);
    expect(await _stored(tester), ['emma', 'dracula']);
  });

  testWidgets('dismissing the dialog outside it keeps the history', (
    tester,
  ) async {
    await tester.runAsync(() => seedSearchHistory(['dracula', 'emma']));
    await _openDialog(tester);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();

    expect(find.text(searchHistoryConfirmTitle), findsNothing);
    expect(find.text(searchHistoryCleared), findsNothing);
    expect(await _stored(tester), ['emma', 'dracula']);
  });

  testWidgets('confirming with an empty history is safe', (tester) async {
    await _openDialog(tester);
    await tester.tap(find.widgetWithText(TextButton, searchHistoryConfirm));
    await tester.pumpAndSettle();
    await _finishStoreWork(tester);

    expect(tester.takeException(), isNull);
    expect(find.text(searchHistoryCleared), findsOneWidget);
    expect(await _stored(tester), isEmpty);
  });

  testWidgets('the button and dialog actions are labelled and 44 pt or more', (
    tester,
  ) async {
    await pumpGolpoApp(tester, location: AppRoutes.settings);
    // The list builds its sections lazily and this one is below the fold.
    await tester.scrollUntilVisible(
      find.byKey(searchHistoryClearKey),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.bySemanticsLabel(searchHistoryClearAction), findsOneWidget);
    final button = tester.getSize(find.byKey(searchHistoryClearKey));
    expect(button.height, greaterThanOrEqualTo(44));
    expect(button.width, greaterThanOrEqualTo(44));

    await _openDialog(tester);
    for (final label in [searchHistoryCancel, searchHistoryConfirm]) {
      final action = tester.getSize(find.widgetWithText(TextButton, label));
      expect(action.height, greaterThanOrEqualTo(44), reason: label);
      expect(action.width, greaterThanOrEqualTo(44), reason: label);
    }
  });
}

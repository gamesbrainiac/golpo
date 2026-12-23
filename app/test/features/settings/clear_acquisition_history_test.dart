// Settings > Acquisition history > "Clear acquisition history" (add-search-
// and-downloads, task 2.17; owner decision 2026-12-23: clear removes only
// resolved records, unresolved ones stay with a note because they prevent a
// second spend and list paid downloads in progress).
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show Scrollable, Semantics;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_acquisition_history.dart'
    show acquisitionRecordKey;
import 'package:golpo/features/settings/acquisition_clear_text.dart';
import 'package:golpo/features/settings/acquisition_history_screen.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart' show TextButton;

import '../../support/acquisition_clear_harness.dart';
import '../../support/search_a11y_harness.dart' show useNarrowPhone;
import '../../support/search_harness.dart';
import '../../support/shell_harness.dart';

/// One record of [outcome] for [pluginName]; returns its id.
Future<String> _add(
  String pluginName,
  String title,
  AcquisitionOutcome outcome,
) => addAcquisitionRecord(
  pluginName: pluginName,
  title: title,
  outcome: outcome,
);

/// Opens the history with the store behind both the list and the clear.
Future<void> _open(WidgetTester tester) => pumpGolpoApp(
  tester,
  location: acquisitionHistoryLocation,
  overrides: acquisitionHistoryOverrides(),
);

Finder get _clear => find.byKey(acquisitionClearKey);

Future<void> _tapClear(WidgetTester tester) async {
  await tester.tap(_clear);
  await tester.pumpAndSettle();
}

/// Lets the store's asynchronous work land, then redraws.
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => addSearchPlugin('Mock Store'));

  testWidgets('an empty history shows no clear action', (tester) async {
    await _open(tester);
    expect(_clear, findsNothing);
    expect(find.byKey(acquisitionHistoryEmptyKey), findsOneWidget);
  });

  testWidgets('a history of unfinished records only: the action is disabled '
      'and does nothing', (tester) async {
    await tester.runAsync(
      () => _add('Mock Store', 'Emma', AcquisitionOutcome.pending),
    );
    await _open(tester);
    expect(find.bySemanticsLabel(acquisitionClearAction), findsOneWidget);

    await _tapClear(tester);
    expect(find.text(acquisitionClearConfirmTitle), findsNothing);
    expect(
      find.text(
        '1 purchase that has not finished stays here until it '
        'does.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('confirming clears every resolved record, a removed plugin '
      'included, and keeps the unfinished ones with a note', (tester) async {
    final dracula = await tester.runAsync(
      () => _add('Mock Store', 'Dracula', AcquisitionOutcome.completed),
    );
    final emma = await tester.runAsync(
      () => _add('Mock Store', 'Emma', AcquisitionOutcome.pending),
    );
    final persuasion = await tester.runAsync(
      () => _add('Old Reader', 'Persuasion', AcquisitionOutcome.completed),
    );
    final ulysses = await tester.runAsync(
      () => _add('Old Reader', 'Ulysses', AcquisitionOutcome.unknown),
    );
    final carmilla = await tester.runAsync(
      () => _add('Old Reader', 'Carmilla', AcquisitionOutcome.failed),
    );
    await _open(tester);
    expect(find.text('Old Reader (removed)'), findsOneWidget);

    await _tapClear(tester);
    expect(find.text(acquisitionClearConfirmTitle), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, acquisitionClearConfirm));
    await _settle(tester);

    expect(find.text(acquisitionClearConfirmTitle), findsNothing);
    expect(find.byKey(acquisitionRecordKey(dracula!)), findsNothing);
    expect(find.byKey(acquisitionRecordKey(persuasion!)), findsNothing);
    expect(find.byKey(acquisitionRecordKey(carmilla!)), findsNothing);
    expect(find.byKey(acquisitionRecordKey(emma!)), findsOneWidget);
    expect(find.byKey(acquisitionRecordKey(ulysses!)), findsOneWidget);
    // The groups of the kept records remain; the store agrees.
    expect(find.text('Mock Store'), findsOneWidget);
    expect(find.text('Old Reader (removed)'), findsOneWidget);
    expect(
      (await tester.runAsync(() => acquisitionClearStore.list()))!
          .map((a) => a.title)
          .toSet(),
      {'Emma', 'Ulysses'},
    );
    expect(
      find.text('2 purchases that have not finished stay here until they do.'),
      findsOneWidget,
    );
    expect(
      find.text(acquisitionClearedKeptText(2)),
      findsOneWidget,
      reason: 'announced once, with the count kept',
    );
  });

  testWidgets('cancel keeps everything; Cancel is focused first', (
    tester,
  ) async {
    final dracula = await tester.runAsync(
      () => _add('Mock Store', 'Dracula', AcquisitionOutcome.completed),
    );
    await _open(tester);
    await _tapClear(tester);
    // Enter on the focused action confirms; Cancel focused means it cancels.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.text(acquisitionClearConfirmTitle), findsNothing);
    expect(find.byKey(acquisitionRecordKey(dracula!)), findsOneWidget);
    expect(find.text(acquisitionClearedText), findsNothing);
    expect(
      (await tester.runAsync(() => acquisitionClearStore.list()))!,
      hasLength(1),
    );
  });

  testWidgets('clearing everything shows the empty state and the message', (
    tester,
  ) async {
    await tester.runAsync(
      () => _add('Mock Store', 'Dracula', AcquisitionOutcome.completed),
    );
    await _open(tester);
    await _tapClear(tester);
    await tester.tap(find.widgetWithText(TextButton, acquisitionClearConfirm));
    await _settle(tester);

    expect(find.byKey(acquisitionHistoryEmptyKey), findsOneWidget);
    expect(_clear, findsNothing);
    expect(find.text(acquisitionClearedText), findsOneWidget);
    expect(
      (await tester.runAsync(() => acquisitionClearStore.list()))!,
      isEmpty,
    );
  });

  testWidgets('the cleared history stays cleared after a restart', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await _add('Mock Store', 'Dracula', AcquisitionOutcome.completed);
      await _add('Mock Store', 'Emma', AcquisitionOutcome.pending);
    });
    await _open(tester);
    await _tapClear(tester);
    await tester.tap(find.widgetWithText(TextButton, acquisitionClearConfirm));
    await _settle(tester);

    // A restart: a new app over the same store.
    await _open(tester);
    await tester.pumpAndSettle();
    expect(find.textContaining('Dracula'), findsNothing);
    expect(find.textContaining('Emma'), findsOneWidget);
  });

  testWidgets('the announcement is one live region with one message', (
    tester,
  ) async {
    await tester.runAsync(
      () => _add('Mock Store', 'Dracula', AcquisitionOutcome.completed),
    );
    await _open(tester);
    await _tapClear(tester);
    await tester.tap(find.widgetWithText(TextButton, acquisitionClearConfirm));
    await _settle(tester);

    expect(find.text(acquisitionClearedText), findsOneWidget);
    final live = find.ancestor(
      of: find.byKey(acquisitionClearMessageKey),
      matching: find.byType(Semantics),
    );
    expect(tester.widget<Semantics>(live.first).properties.liveRegion, isTrue);
  });

  testWidgets('the action and dialog buttons are labelled and 44 pt or more', (
    tester,
  ) async {
    await tester.runAsync(
      () => _add('Mock Store', 'Dracula', AcquisitionOutcome.completed),
    );
    await _open(tester);
    expect(find.bySemanticsLabel(acquisitionClearAction), findsOneWidget);
    final size = tester.getSize(_clear);
    expect(size.height, greaterThanOrEqualTo(44));
    expect(size.width, greaterThanOrEqualTo(44));

    await _tapClear(tester);
    for (final label in [acquisitionClearCancel, acquisitionClearConfirm]) {
      final action = tester.getSize(find.widgetWithText(TextButton, label));
      expect(action.height, greaterThanOrEqualTo(44), reason: label);
      expect(action.width, greaterThanOrEqualTo(44), reason: label);
    }
    expect(
      find.text(acquisitionClearConfirmBody),
      findsOneWidget,
      reason: 'the one sentence the owner asked for',
    );
  });

  testWidgets('the screen reads at 200% text on a 320 pt phone', (
    tester,
  ) async {
    useNarrowPhone(tester);
    await tester.runAsync(
      () => _add('Mock Store', 'Dracula', AcquisitionOutcome.completed),
    );
    await tester.runAsync(
      () => _add('Mock Store', 'Emma', AcquisitionOutcome.pending),
    );
    await _open(tester);
    await tester.scrollUntilVisible(
      _clear,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
    expect(_clear, findsOneWidget);
  });
}

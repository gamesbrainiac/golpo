import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/backup/backup_section.dart';

import '../support/backup_harness.dart';

/// Usage: the user chooses merge or replace and replace requires confirmation
///
/// Starts an import: the dialog offers both choices; choosing replace asks
/// again, and nothing is restored until that second confirmation.
Future<void> theUserChoosesMergeOrReplaceAndReplaceRequiresConfirmation(
  WidgetTester tester,
) async {
  final s = backupScenario;
  await revealInSettings(tester, find.byKey(backupImportKey));
  await tester.tap(find.byKey(backupImportKey));
  await tester.pumpAndSettle();
  expect(find.byKey(backupMergeKey), findsOneWidget);
  expect(find.byKey(backupReplaceKey), findsOneWidget);

  await tester.tap(find.byKey(backupReplaceKey));
  await tester.pumpAndSettle();
  expect(find.byKey(backupReplaceConfirmKey), findsOneWidget);
  expect(s.gateway.imports, isEmpty);

  await tester.tap(find.byKey(backupReplaceConfirmKey));
  await tester.pumpAndSettle();
  expect(s.gateway.imports, hasLength(1));
}

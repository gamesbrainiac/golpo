@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/backup/backup_gateway.dart';
import 'package:golpo/features/settings/backup/backup_section.dart';
import 'package:golpo/features/settings/backup/backup_text.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/platform/share/share_service.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/backup_harness.dart';
import '../../../support/settings_section.dart';
import '../../../support/shell_harness.dart';

late FakeShareService share;
late FakeBackupGateway gateway;
late FakeBackupFilePicker picker;

Future<void> _open(WidgetTester tester) async {
  share = FakeShareService();
  gateway = FakeBackupGateway();
  picker = FakeBackupFilePicker('/cache/picked.zip');
  await pumpGolpoApp(
    tester,
    location: AppRoutes.settings,
    overrides: backupOverrides(share: share, gateway: gateway, picker: picker),
  );
  await openSettingsSection(tester, SettingsSection.backup);
}

/// Scrolls to [key] on the Backup page.
Future<void> _reveal(WidgetTester tester, Key key) async {
  if (find.byKey(key).evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      find.byKey(key),
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
}

Future<void> _tap(WidgetTester tester, Key key) async {
  await _reveal(tester, key);
  // Near the top, so what the tap shows below it is built too.
  await Scrollable.ensureVisible(
    tester.element(find.byKey(key)),
    alignment: 0.2,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('export builds the backup and offers it to the share sheet', (
    tester,
  ) async {
    await _open(tester);
    await _tap(tester, backupExportKey);

    expect(gateway.exports, 1);
    expect(share.shared, hasLength(1));
    expect(share.shared.single.$1, '/cache/golpo-share/backup.zip');
    expect(share.shared.single.$2, 'application/zip');
    expect(find.text(backupShared), findsOneWidget);
  });

  testWidgets('a dismissed share sheet is said plainly', (tester) async {
    await _open(tester);
    share.outcome = ShareOutcome.dismissed;
    await _tap(tester, backupExportKey);
    expect(find.text(backupShareDismissed), findsOneWidget);
  });

  testWidgets('an export without room shows the error and shares nothing', (
    tester,
  ) async {
    await _open(tester);
    gateway.exportResult = const BackupInsufficientStorage(requiredBytes: 9);
    await _tap(tester, backupExportKey);
    expect(find.text(backupNoSpace), findsOneWidget);
    expect(share.shared, isEmpty);
  });

  testWidgets('a failed export shows the error', (tester) async {
    await _open(tester);
    gateway.exportResult = const BackupFailed(
      BackupFailureKind.writeFailed,
      'disk',
    );
    await _tap(tester, backupExportKey);
    expect(find.text(backupExportFailed), findsOneWidget);
  });

  testWidgets('a second tap while exporting starts no second export', (
    tester,
  ) async {
    await _open(tester);
    final gate = Completer<void>();
    gateway.gate = gate.future;
    await _reveal(tester, backupExportKey);
    // Near the top: the bottom bar must not cover the row (a row above is new).
    await Scrollable.ensureVisible(
      tester.element(find.byKey(backupExportKey)),
      alignment: 0.2,
    );
    await tester.pump();
    await tester.tap(find.byKey(backupExportKey));
    await tester.pump();
    await tester.tap(find.byKey(backupExportKey), warnIfMissed: false);
    await tester.tap(find.byKey(backupImportKey), warnIfMissed: false);
    await tester.pump();
    expect(find.text(backupExportingText), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(gateway.exports, 1);
    expect(picker.picks, 0);
  });

  testWidgets('import into a library with items asks merge or replace', (
    tester,
  ) async {
    await _open(tester);
    await _tap(tester, backupImportKey);

    expect(find.text(backupChooseTitle), findsOneWidget);
    expect(find.byKey(backupMergeKey), findsOneWidget);
    expect(find.byKey(backupReplaceKey), findsOneWidget);
    // Cancel is the default (focused) choice.
    final cancel = tester.widget<TextButton>(find.byKey(backupCancelKey));
    expect(cancel.autofocus, isTrue);

    await _tap(tester, backupMergeKey);
    expect(gateway.imports, [BackupImportMode.merge]);
    expect(find.textContaining('Backup restored: 3 books'), findsOneWidget);
    expect(find.textContaining('2 books have missing audio'), findsOneWidget);
    expect(picker.released, 1);
  });

  testWidgets('replace needs a second confirmation and Cancel keeps all', (
    tester,
  ) async {
    await _open(tester);
    await _tap(tester, backupImportKey);
    await _tap(tester, backupReplaceKey);

    expect(find.text(backupReplaceTitle), findsOneWidget);
    expect(find.text(backupReplaceWarning(2)), findsOneWidget);
    expect(gateway.imports, isEmpty);
    await _tap(tester, backupCancelKey);
    expect(gateway.imports, isEmpty);
    expect(picker.released, 1);
  });

  testWidgets('confirming replace restores in replace mode', (tester) async {
    await _open(tester);
    await _tap(tester, backupImportKey);
    await _tap(tester, backupReplaceKey);
    await _tap(tester, backupReplaceConfirmKey);
    expect(gateway.imports, [BackupImportMode.replace]);
  });

  testWidgets('an empty library needs no merge or replace choice', (
    tester,
  ) async {
    await _open(tester);
    gateway.items = 0;
    await _tap(tester, backupImportKey);
    expect(find.byKey(backupReplaceKey), findsNothing);
    await _tap(tester, backupRestoreKey);
    expect(gateway.imports, [BackupImportMode.merge]);
  });

  testWidgets('cancelling the picker or the dialog changes nothing', (
    tester,
  ) async {
    await _open(tester);
    picker.path = null;
    await _tap(tester, backupImportKey);
    expect(gateway.imports, isEmpty);

    picker.path = '/cache/picked.zip';
    await _tap(tester, backupImportKey);
    await _tap(tester, backupCancelKey);
    expect(gateway.imports, isEmpty);
    expect(picker.released, 1);
  });

  testWidgets('a file that is not a backup is refused with the reason', (
    tester,
  ) async {
    await _open(tester);
    gateway.preview = const BackupPreviewRefused(backupNotGolpoMessage);
    await _tap(tester, backupImportKey);
    expect(find.text(backupNotGolpoMessage), findsOneWidget);
    expect(find.byKey(backupMergeKey), findsNothing);
    expect(picker.released, 1);
  });

  testWidgets('the summary names skipped sections and notes', (tester) async {
    await _open(tester);
    gateway.importResult = importedResult(
      BackupImportMode.merge,
      already: 2,
      skipped: const [BackupSkippedSection('future', 'newer version')],
      notices: const [
        BackupImportNotice(BackupImportNoticeKind.sectionNote, 'One row left'),
      ],
    );
    await _tap(tester, backupImportKey);
    await _tap(tester, backupMergeKey);
    expect(find.textContaining('2 books were already'), findsOneWidget);
    expect(find.textContaining('Skipped "future"'), findsOneWidget);
    expect(find.text('One row left'), findsOneWidget);
  });

  testWidgets('both controls are 44 pt targets with labels', (tester) async {
    final semantics = tester.ensureSemantics();
    await _open(tester);
    for (final key in [backupExportKey, backupImportKey]) {
      await _reveal(tester, key);
      await tester.ensureVisible(find.byKey(key));
      final size = tester.getSize(find.byKey(key));
      expect(size.height, greaterThanOrEqualTo(44));
      expect(size.width, greaterThanOrEqualTo(44));
    }
    expect(find.bySemanticsLabel(backupExportLabel), findsOneWidget);
    expect(find.bySemanticsLabel(backupImportLabel), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the section and dialogs fit at 200% text and 320 pt width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    share = FakeShareService();
    gateway = FakeBackupGateway();
    picker = FakeBackupFilePicker('/cache/picked.zip');
    await tester.pumpWidget(
      ProviderScope(
        overrides: backupOverrides(
          share: share,
          gateway: gateway,
          picker: picker,
        ),
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(child: BackupSettingsSection()),
          ),
        ),
      ),
    );
    await _tap(tester, backupImportKey);
    expect(tester.takeException(), isNull);
    await _tap(tester, backupReplaceKey);
    expect(tester.takeException(), isNull);
    for (final key in [backupCancelKey, backupReplaceConfirmKey]) {
      expect(tester.getSize(find.byKey(key)).height, greaterThanOrEqualTo(44));
    }
  });
}

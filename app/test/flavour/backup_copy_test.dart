// The Backup section says the two editions keep separate data (add-open-
// distribution task 1.15; build-flavours spec "Data is not shared between
// flavours": the app says so where backup and restore are explained).
//
// Both flavours go through the section's injectable `flavour`, as the About
// section's tests do, so one test process covers both.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/backup/backup_section.dart';
import 'package:golpo/features/settings/backup/backup_text.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart' show golpoStoreSafe;
import 'package:material_ui/material_ui.dart';

import '../support/backup_harness.dart';

Future<void> _pump(
  WidgetTester tester,
  Flavour flavour, {
  required Size size,
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: backupOverrides(
        share: FakeShareService(),
        gateway: FakeBackupGateway(),
        picker: FakeBackupFilePicker(null),
      ),
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              child: BackupSettingsSection(flavour: flavour),
            ),
          ),
        ),
      ),
    ),
  );
}

const bool _storeBuild = golpoStoreSafe || golpoFlavourDefine == 'store';

void main() {
  const expected = {
    Flavour.store:
        'To move your library to another installation of Golpo, export a '
        'backup here and import it there.',
    Flavour.open:
        "The open edition keeps its own library, apart from the store edition's; "
        'to move from one to the other, export a backup in one and import it in '
        'the other.',
  };

  for (final flavour in Flavour.values) {
    // A store build (store defines) answers the neutral text whatever the
    // flavour, so the open sentence is only testable in a non-store build.
    final skipOpen = flavour == Flavour.open && _storeBuild;
    group('${flavour.name} flavour', skip: skipOpen, () {
      testWidgets('shows the sentence and reads it in order', (tester) async {
        final semantics = tester.ensureSemantics();
        await _pump(tester, flavour, size: const Size(360, 640));

        expect(find.text(expected[flavour]!), findsOneWidget);
        expect(backupSeparateDataText(flavour), expected[flavour]);
        expect(find.bySemanticsLabel(expected[flavour]!), findsOneWidget);
        // After the explanation and before the two actions.
        double top(Finder f) => tester.getTopLeft(f).dy;
        expect(
          top(find.text(backupExplanation)),
          lessThan(top(find.byKey(backupSeparateDataKey))),
        );
        expect(
          top(find.byKey(backupSeparateDataKey)),
          lessThan(top(find.byKey(backupExportKey))),
        );
        semantics.dispose();
      });

      testWidgets('wraps at 200% text on a narrow phone', (tester) async {
        await _pump(tester, flavour, size: const Size(320, 568), textScale: 2);
        expect(tester.takeException(), isNull);
        final box = tester.getRect(find.byKey(backupSeparateDataKey));
        expect(box.right, lessThanOrEqualTo(320));
        expect(box.height, greaterThan(60), reason: 'it wraps onto lines');
      });

      testWidgets('wraps at 200% text on a landscape tablet', (tester) async {
        await _pump(tester, flavour, size: const Size(1180, 820), textScale: 2);
        expect(tester.takeException(), isNull);
        expect(
          tester.getRect(find.byKey(backupSeparateDataKey)).right,
          lessThanOrEqualTo(1180),
        );
      });
    });
  }

  test('the store text names no edition and no channel', () {
    final text = backupSeparateDataText(Flavour.store).toLowerCase();
    for (final word in [
      'open',
      'edition',
      'store',
      'github',
      'altstore',
      'release',
      'http',
      'apk',
    ]) {
      expect(text, isNot(contains(word)), reason: word);
    }
  });

  test('the open text names no distribution channel', () {
    if (_storeBuild) return;
    final text = backupSeparateDataText(Flavour.open).toLowerCase();
    for (final word in ['github', 'altstore', 'release', 'http', 'apk']) {
      expect(text, isNot(contains(word)));
    }
  });
}

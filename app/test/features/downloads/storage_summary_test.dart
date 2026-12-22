// The Downloads footer (task 3.22 of add-search-and-downloads): the storage
// sentence, its figures after a delete, unknown free space, the link to the
// library storage view (44 pt, labelled), 200% text on a 320 pt phone, and a
// golden pair in the dark and the light theme.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/download_control.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_row.dart';
import 'package:golpo/features/downloads/downloads_storage_footer.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo/features/library/library_storage_screen.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/downloads_harness.dart';
import '../../theme/font_loader.dart';

const _themes = [('dark', true), ('light', false)];

void main() {
  setUpAll(loadGolpoFonts);

  Future<void> open(WidgetTester tester, {bool dark = false}) async {
    tester.platformDispatcher.platformBrightnessTestValue = dark
        ? Brightness.dark
        : Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await openDownloadsTab(tester);
    await tester.pumpAndSettle();
  }

  Finder sentence(String text) => find.text(text);

  group('the footer', () {
    testWidgets('reads the figures as one sentence', (tester) async {
      final s = downloadsScenario;
      s.controller.set([
        s.item(
          'Partial',
          state: DownloadEntryState.paused,
          bytesDone: 500000000,
          totalMb: 1000,
        ),
      ]);
      s.controller.downloadedBytes = 4000000000;
      s.controller.freeBytes = 12000000000;
      await open(tester);
      expect(
        sentence('500 MB in progress, 4 GB downloaded, 12 GB free'),
        findsOneWidget,
      );
    });

    testWidgets('says free space is unknown, never 0 B', (tester) async {
      final s = downloadsScenario;
      s.controller.freeBytes = null;
      await open(tester);
      expect(
        sentence('0 B in progress, 0 B downloaded, free space unknown'),
        findsOneWidget,
      );
      expect(find.textContaining('0 B free'), findsNothing);
    });

    testWidgets('the production controller is zero and unknown', (
      tester,
    ) async {
      expect(
        await const UnwiredDownloadsController().storage.first,
        same(DownloadStorageSummary.unknown),
      );
      expect(
        DownloadsText.storageSummary(DownloadStorageSummary.unknown),
        '0 B in progress, 0 B downloaded, free space unknown',
      );
    });

    testWidgets('shows the figures after a partial entry is cancelled', (
      tester,
    ) async {
      final s = downloadsScenario;
      s.controller.set([
        s.item(
          'Partial',
          state: DownloadEntryState.paused,
          bytesDone: 500000000,
          totalMb: 1000,
        ),
        s.item(
          'Other partial',
          state: DownloadEntryState.queued,
          bytesDone: 200000000,
          totalMb: 1000,
        ),
      ]);
      await open(tester);
      expect(
        sentence('700 MB in progress, 0 B downloaded, 12 GB free'),
        findsOneWidget,
      );
      final partial = s.controller.current.first;
      await tester.tap(find.byKey(downloadControlKey(partial.id, 'cancel')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(DownloadsText.cancelDownload));
      await tester.pumpAndSettle();
      expect(
        sentence('200 MB in progress, 0 B downloaded, 12 GB free'),
        findsOneWidget,
      );
    });

    testWidgets('its link opens the library storage view', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(downloadsManageLinkKey));
      await tester.pumpAndSettle();
      expect(find.byKey(libraryStorageScreenKey), findsOneWidget);
      expect(downloadsScenario.manageStorageOpened, 1);
    });

    testWidgets('its link is a labelled 44 pt target', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      final size = tester.getSize(find.byKey(downloadsManageLinkKey));
      expect(size.width, greaterThanOrEqualTo(downloadTarget));
      expect(size.height, greaterThanOrEqualTo(downloadTarget));
      expect(
        find.bySemanticsLabel(DownloadsText.manageDownloadedBooks),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('200% text on a 320 pt phone', () {
    for (final (theme, dark) in _themes) {
      testWidgets('the footer does not clip, $theme', (tester) async {
        useDevice(tester, phone, textScale: 2, size: const Size(320, 640));
        final handle = tester.ensureSemantics();
        try {
          tester.platformDispatcher.platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final s = downloadsScenario;
          s.controller.set([
            s.item(
              'Frankenstein; or, The Modern Prometheus',
              state: DownloadEntryState.paused,
              percent: 40,
            ),
          ]);
          s.controller.downloadedBytes = 4000000000;
          s.controller.freeBytes = 12000000000;
          await openDownloadsTab(tester);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await expectLater(
            find.byType(MaterialApp).first,
            matchesGoldenFile('goldens/storage_footer_$theme.png'),
          );
        } finally {
          handle.dispose();
        }
      }, tags: ['golden']);
    }
  });
}

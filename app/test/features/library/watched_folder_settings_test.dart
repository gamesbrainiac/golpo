import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo/features/library/import/watched_folder_hook.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/watched_folder_section.dart';
import 'package:golpo/features/settings/watched_folder_text.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/import_harness.dart';
import '../../support/library_harness.dart';
import '../../support/linked_relocate_harness.dart';
import '../../support/settings_section.dart';
import '../../support/shell_harness.dart';

const _tree =
    'content://com.android.externalstorage.documents/tree/primary%3AAudiobooks';

final class _RecordingImporter implements LibraryImporter {
  final List<LinkedSource> linked = [];

  @override
  Future<ImportSummary> importLinked(
    List<LinkedSource> sources, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  }) async {
    linked.addAll(sources);
    return ImportSummary();
  }

  @override
  Future<void> cleanUpStaleImports() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Taps a row of the Watched folder page, up from the bottom bar first.
Future<void> _tapInSettings(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.2);
  await tester.pumpAndSettle();
  await tester.tap(finder);
}

void main() {
  late FakeLifecycleSource lifecycle;
  late _RecordingImporter importer;

  setUp(() {
    lifecycle = FakeLifecycleSource();
    importer = _RecordingImporter();
  });

  Future<void> pumpSettings(
    WidgetTester tester, {
    WatchedFolderPlatform platform = WatchedFolderPlatform.android,
    double textScale = 1,
  }) async {
    if (textScale != 1) {
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
    }
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpGolpoApp(
      tester,
      location: AppRoutes.settings,
      overrides: [
        watchedFolderPlatformProvider.overrideWithValue(platform),
        watchedFolderLimitsProvider.overrideWithValue(
          const WatchedFolderLimits(stabilityWindow: Duration.zero),
        ),
        ...linkedRelocateOverrides(),
        lifecycle.asOverride,
        libraryImporterProvider.overrideWith((ref) async => importer),
        staleImportCleanupProvider.overrideWith((ref) async {}),
      ],
    );
    if (platform == WatchedFolderPlatform.android) {
      await openSettingsSection(tester, SettingsSection.watchedFolder);
    }
  }

  Future<void> storeChoice(WidgetTester tester) async {
    await tester.runAsync<void>(
      () =>
          DriftSettingsStore(testLibrary.db)
              .setString(watchedFolderTreeSettingKey, _tree),
    );
  }

  Future<String?> storedChoice(WidgetTester tester) async =>
      tester.runAsync<String?>(
        () =>
            DriftSettingsStore(testLibrary.db)
                .getString(watchedFolderTreeSettingKey),
      );

  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(GolpoApp)));

  Future<FolderWatcher> watcher(WidgetTester tester) async => (await tester
      .runAsync(() => container(tester).read(folderWatcherProvider.future)))!;

  testWidgets('none chosen: says so and offers to choose', (tester) async {
    await pumpSettings(tester);

    expect(find.text(watchedFolderHeading), findsOneWidget);
    expect(find.text(watchedFolderNoneChosen), findsOneWidget);
    expect(find.byKey(watchedFolderChooseKey), findsOneWidget);
    expect(find.byKey(watchedFolderRemoveKey), findsNothing);
    expect((await watcher(tester)).status, WatchedFolderStatus.noFolder);
  });

  testWidgets('the section is not shown on other platforms', (tester) async {
    await pumpSettings(tester, platform: WatchedFolderPlatform.ios);

    expect(settingsRow(SettingsSection.about), findsOneWidget);
    expect(settingsRow(SettingsSection.watchedFolder), findsNothing);
    expect(find.text(watchedFolderHeading), findsNothing);
  });

  testWidgets('choose: keeps the folder, shows its name and starts watching', (
    tester,
  ) async {
    testDocuments
      ..addTree(_tree)
      ..seedGrant(_tree)
      ..addDocument(
        '$_tree/story',
        displayName: 'story.mp3',
        sizeBytes: 42,
        lastModifiedMs: 7,
        parentTree: _tree,
      );
    await pumpSettings(tester);
    linkedPicker.nextTree = _tree;

    await _tapInSettings(tester, find.byKey(watchedFolderChooseKey));
    await tester.pumpAndSettle();

    expect(find.text('Audiobooks'), findsOneWidget);
    expect(find.byKey(watchedFolderChangeKey), findsOneWidget);
    expect(find.byKey(watchedFolderRemoveKey), findsOneWidget);
    expect(await storedChoice(tester), _tree);
    final w = await watcher(tester);
    await tester.runAsync(() async {
      await w.whenIdle();
      await w.scanNow(); // the file was seen once; now it is stable
      await w.whenIdle();
    });
    expect(w.status, WatchedFolderStatus.watching);
    expect(importer.linked.map((s) => s.displayName), ['story.mp3']);
    expect(importer.linked.single.copyOnce, isTrue);
  });

  testWidgets('cancelling the picker changes nothing', (tester) async {
    await pumpSettings(tester);

    await _tapInSettings(tester, find.byKey(watchedFolderChooseKey));
    await tester.pumpAndSettle();

    expect(find.text(watchedFolderNoneChosen), findsOneWidget);
    expect(await storedChoice(tester), isNull);
  });

  testWidgets('a kept choice is shown again after a restart', (tester) async {
    testDocuments
      ..addTree(_tree)
      ..seedGrant(_tree);
    await storeChoice(tester);
    await pumpSettings(tester);

    expect(find.text('Audiobooks'), findsOneWidget);
    expect(find.byKey(watchedFolderRevokedKey), findsNothing);
    expect((await watcher(tester)).status, WatchedFolderStatus.watching);
  });

  testWidgets('revoked access: says so, offers to choose again, recovers', (
    tester,
  ) async {
    testDocuments
      ..addTree(_tree)
      ..seedGrant(_tree)
      ..revoke(_tree);
    await storeChoice(tester);
    await pumpSettings(tester);
    await tester.pumpAndSettle();

    expect(find.byKey(watchedFolderRevokedKey), findsOneWidget);
    expect(find.text(watchedFolderRevoked), findsOneWidget);
    expect(find.text(watchedFolderChooseAgain), findsOneWidget);
    expect((await watcher(tester)).status, WatchedFolderStatus.unavailable);

    // Access returns while the app is away: it is tried again on return.
    lifecycle.go(AppLifecycleState.paused);
    testDocuments.seedGrant(_tree);
    lifecycle.go(AppLifecycleState.resumed);
    final w = await watcher(tester);
    await tester.runAsync(w.whenIdle);
    await tester.pumpAndSettle();

    expect(find.byKey(watchedFolderRevokedKey), findsNothing);
  });

  testWidgets('choosing again after revoked access starts watching', (
    tester,
  ) async {
    const other =
        'content://com.android.externalstorage.documents/tree/primary%3ANew';
    testDocuments
      ..addTree(_tree)
      ..seedGrant(_tree)
      ..revoke(_tree)
      ..addTree(other)
      ..seedGrant(other);
    await storeChoice(tester);
    await pumpSettings(tester);
    linkedPicker.nextTree = other;

    await _tapInSettings(tester, find.text(watchedFolderChooseAgain));
    await tester.pumpAndSettle();

    expect(find.text('New'), findsOneWidget);
    expect(find.byKey(watchedFolderRevokedKey), findsNothing);
    expect(await storedChoice(tester), other);
    expect((await watcher(tester)).status, WatchedFolderStatus.watching);
  });

  testWidgets('remove: forgets the folder and releases its grant', (
    tester,
  ) async {
    testDocuments
      ..addTree(_tree)
      ..seedGrant(_tree);
    await storeChoice(tester);
    await pumpSettings(tester);

    await _tapInSettings(tester, find.byKey(watchedFolderRemoveKey));
    await tester.pumpAndSettle();

    expect(find.text(watchedFolderNoneChosen), findsOneWidget);
    expect(await storedChoice(tester), isNull);
    final grants = await testDocuments.persistedGrants();
    expect(grants.map((g) => g.uri), isNot(contains(_tree)));
    expect((await watcher(tester)).status, WatchedFolderStatus.noFolder);
  });

  testWidgets('remove keeps a grant that a linked book still needs', (
    tester,
  ) async {
    testDocuments
      ..addTree(_tree)
      ..seedGrant(_tree);
    await tester.runAsync(
      () => testLibrary.repository.createBook(
        NewBook(
          title: 'Linked',
          files: [
            NewBookFile(
              relativePath: 'a.mp3',
              link: LinkedLocation(
                documentUri: '$_tree/a',
                grantUri: _tree,
                displayName: 'a.mp3',
                modifiedAt: DateTime.utc(2026),
              ),
            ),
          ],
        ),
      ),
    );
    await storeChoice(tester);
    await pumpSettings(tester);

    await _tapInSettings(tester, find.byKey(watchedFolderRemoveKey));
    await tester.pumpAndSettle();

    final grants = await testDocuments.persistedGrants();
    expect(grants.map((g) => g.uri), contains(_tree));
  });

  testWidgets('labels are spoken and targets are at least 44 pt at 200% text', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    testDocuments
      ..addTree(_tree)
      ..seedGrant(_tree)
      ..revoke(_tree);
    await storeChoice(tester);
    await pumpSettings(tester, textScale: 2);
    await tester.pumpAndSettle();

    expect(
      find.bySemanticsLabel(
        'Watched folder: Audiobooks. $watchedFolderRevoked',
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(watchedFolderChooseAgain), findsOneWidget);
    expect(find.bySemanticsLabel(watchedFolderRemove), findsOneWidget);
    for (final key in [watchedFolderChooseKey, watchedFolderRemoveKey]) {
      await tester.ensureVisible(find.byKey(key));
      expect(tester.getSize(find.byKey(key)).height, greaterThanOrEqualTo(44));
    }
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });
}

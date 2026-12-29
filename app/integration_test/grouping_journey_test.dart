// Device journey: grouping in the library (add-library task 3.25;
// features/library-organization/group-by-dragging.feature).
//
// A listener holds a book, moves it onto another and lets go: a folder of the
// two is there. Undo takes it back. They group the two again, drop a third
// book on the folder, move a fourth to a new folder by "Move to", "New
// folder", and start the app again: everything is where they left it.
//
// Real on the device: the whole app in real time on the real display (the
// time a finger holds before a tile lifts is the system's), the library
// repository and a library database FILE, which is closed and opened again.
//
// Not real: the finger (the test makes its touches inside the app), the books
// (rows without audio files) and the player's sound.
//
// Each step prints one line, "JOURNEY <step>: <what was seen>".
//
// On the host it runs through `app/test/e2e/grouping_journey_test.dart`.
@Timeout(Duration(seconds: 120))
library;

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/organize/organize_text.dart';
import 'package:golpo/features/library/organize/shelf_drag.dart';
import 'package:golpo/features/settings/app_info.dart' show appInfoProvider;
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/features/settings/theme_mode_store.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_db_io.dart';

import '../test/support/drag_harness.dart';
import '../test/support/external_link_launcher_override.dart';
import '../test/support/fake_connectivity_source.dart';
import '../test/support/library_harness.dart';
import '../test/support/shell_harness.dart';
import 'e2e/environment.dart';
import 'support/plugin_world.dart' show until;

void _saw(String what) => debugPrint('JOURNEY $what');

void main() {
  testWidgets('group by dragging, undo, a new folder, restart', (tester) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final root = Directory.systemTemp.createTempSync('golpo-grouping-');
    addTearDown(() => root.deleteSync(recursive: true));
    late LibraryDatabase db;
    late LibraryRepository repo;

    Future<void> open() async {
      await tester.runAsync(() async {
        final registry = ProviderContainer();
        final features = registry.read(libraryFeatureRegistryProvider);
        registry.dispose();
        db = openLibraryDatabase(
          '${root.path}/${AppStorageRoot.databaseFileName}',
          features: features,
          executor: NativeDatabase.new,
        );
        await db.customSelect('SELECT 1').get();
      });
      repo = DriftLibraryRepository(db);
    }

    Future<void> show() async {
      final store = themeStore();
      final initialMode = await loadThemeMode(store);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            themeModeStoreProvider.overrideWithValue(store),
            initialThemeModeProvider.overrideWithValue(initialMode),
            appInfoProvider.overrideWithValue(testAppInfo),
            quietConnectivityOverride(),
            quietExternalLinkLauncherOverride(),
            ...libraryOverrides(
              database: libraryDatabaseProvider.overrideWith((ref) async => db),
              storagePath: root.path,
            ),
          ],
          child: const GolpoApp(),
        ),
      );
    }

    /// The titles on the level [parentId], a folder with what is in it.
    Future<String> shelf([String? parentId]) async => [
      for (final item in await repo.listChildren(parentId))
        item is LibraryFolder
            ? '${item.title}(${await shelf(item.id)})'
            : item.title,
    ].join(', ');

    Future<void> shelfIs(String expected) =>
        until(tester, 'the shelf is $expected', () async {
          return await shelf() == expected;
        }, limit: const Duration(seconds: 15));

    Future<void> appears(Finder finder, String what) => until(
      tester,
      what,
      () => finder.hitTestable().evaluate().isNotEmpty,
      limit: const Duration(seconds: 15),
    );

    await open();
    for (final title in ['Anna', 'Dune', 'Emma', 'Walden']) {
      await repo.createBook(NewBook(title: title));
    }
    await show();
    await appears(tileFinder('Emma'), 'the books are on the shelf');

    // ---- hold, move onto another book, read what will happen, let go
    await liftTile(tester, 'Dune');
    await moveFinger(tester, middleOf(tester, 'Anna'));
    expect(find.byKey(shelfGroupHintKey), findsOneWidget);
    expect(find.text(groupHintText), findsOneWidget);
    await picture('over-a-book');
    await letGo(tester);
    await shelfIs('New folder(Anna, Dune), Emma, Walden');
    await appears(find.text(undoText), 'the message with Undo');
    await picture('grouped');
    _saw('grouped: ${await shelf()}');

    // ---- take it back
    await tester.tap(find.text(undoText));
    await shelfIs('Anna, Dune, Emma, Walden');
    _saw('undone: ${await shelf()}');

    // ---- group again and add a third book to the folder
    await appears(tileFinder('Dune'), 'the books are back on the shelf');
    await tester.pumpAndSettle();
    await dragOntoMiddle(tester, 'Dune', 'Anna');
    await appears(tileFinder('New folder'), 'the new folder on the shelf');
    await dragOntoMiddle(tester, 'Emma', 'New folder');
    await shelfIs('New folder(Anna, Dune, Emma), Walden');
    _saw('added: ${await shelf()}');

    // ---- without dragging: Move to, New folder
    await openMoveSheet(tester, 'Walden');
    await picture('move-to');
    await nameNewFolder(tester, 'Holiday');
    await shelfIs('New folder(Anna, Dune, Emma), Holiday(Walden)');
    _saw('new folder: ${await shelf()}');

    // ---- a new start of the app over the same file
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
    await open();
    await show();
    await appears(tileFinder('Holiday'), 'the folders after the restart');
    await shelfIs('New folder(Anna, Dune, Emma), Holiday(Walden)');
    _saw('restarted: ${await shelf()}');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  });
}

// What the journeys about linked files on iOS share ("ios-link",
// "ios-linked-playback"): the app over one storage folder, and the system's
// document picker with the person's choice made.
//
// No test can tap that picker: it belongs to another process. The journeys
// enter directly below it, at the debug-only calls of `DocumentPicker.swift`;
// from there on everything is the app's own.
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/library/delete_book.dart'
    show libraryFileSystemProvider;
import 'package:golpo/features/library/import/file_picker_gateway.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/settings/app_info.dart' show appInfoProvider;
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/features/settings/theme_mode_store.dart';
import 'package:golpo/platform/documents/ios_document_picker.dart';
import 'package:golpo/platform/documents/method_channel_document_access.dart';
import 'package:golpo/platform/incoming_files/fake_incoming_files.dart';
import 'package:golpo/platform/incoming_files/incoming_files_provider.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:material_ui/material_ui.dart'
    show ScaffoldMessenger, ScaffoldMessengerState;

import '../../test/support/external_link_launcher_override.dart';
import '../../test/support/fake_connectivity_source.dart';
import '../../test/support/import_harness.dart';
import '../../test/support/library_harness.dart';
import '../../test/support/shell_harness.dart';
import 'plugin_world.dart' show until;

/// The picker with the user's choice made: [chosen] is what they tapped.
final class ChosenPicker implements IosDocumentPicker {
  static const _channel = MethodChannel(documentPickerChannelName);

  late String chosen;

  Future<IosPickedDocument> _link({required bool folder}) async {
    final answer = await _channel.invokeListMethod<Object?>('linkForTest', {
      'path': chosen,
      'folder': folder,
    });
    return pickedDocumentOf(answer!.single! as Map);
  }

  @override
  Future<List<IosPickedDocument>?> pickFiles({
    void Function()? onPicked,
  }) async {
    onPicked?.call();
    return [await _link(folder: false)];
  }

  @override
  Future<IosPickedDocument?> pickFolder({void Function()? onPicked}) async {
    onPicked?.call();
    return _link(folder: true);
  }
}

/// How many files and player lists hold access to a linked file now.
Future<int> heldAccess() async =>
    (await const MethodChannel(documentPickerChannelName)
        .invokeMethod<int>('heldForTest'))!;

/// The app over the storage folder [storage]: [open] starts it, [close] ends
/// it, and the next [open] finds what the last one left, as after a restart.
final class IosLinkWorld {
  IosLinkWorld(this.tester, this.storage);

  final WidgetTester tester;
  final Directory storage;

  final ChosenPicker picker = ChosenPicker();

  /// The app's own: the real channel.
  final MethodChannelDocumentAccess access = MethodChannelDocumentAccess();

  late LibraryDatabase db;

  Future<T> real<T>(Future<T> Function() body) async =>
      (await tester.runAsync(body)) as T;

  /// [replacing] takes the place of the test overrides of the same providers.
  Future<void> open({List<Override> replacing = const []}) async {
    db = await real(() async {
      final registry = ProviderContainer();
      final features = registry.read(libraryFeatureRegistryProvider);
      registry.dispose();
      final db = openLibraryDatabase(
        '${storage.path}/${AppStorageRoot.databaseFileName}',
        features: features,
        executor: NativeDatabase.new,
      );
      await db.customSelect('SELECT 1').get();
      return db;
    });
    final store = themeStore();
    final mode = await loadThemeMode(store);
    final own = [
      ...replacing,
      libraryFileSystemProvider.overrideWithValue(const IoImportFileSystem()),
    ];
    final replaced = {for (final o in own) o.origin};
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          themeModeStoreProvider.overrideWithValue(store),
          initialThemeModeProvider.overrideWithValue(mode),
          appInfoProvider.overrideWithValue(testAppInfo),
          quietConnectivityOverride(),
          quietExternalLinkLauncherOverride(),
          ...libraryOverrides(
            database: libraryDatabaseProvider.overrideWith((ref) async => db),
            storagePath: storage.path,
          ).where((o) => !replaced.contains(o.origin)),
          ...own,
          incomingFilesProvider.overrideWithValue(FakeIncomingFiles()),
          // `documentAccessProvider` is the app's own: the real channel.
          filePickerGatewayProvider.overrideWithValue(
            PluginFilePickerGateway(
              platform: PickerPlatform.ios,
              documentAccess: access,
              iosPicker: picker,
            ),
          ),
        ],
        child: const GolpoApp(),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await real(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await real(db.close);
  }

  /// "Add books", then [choice] ("Files" or "Folder"), then [path].
  Future<void> add(Key choice, String path) async {
    picker.chosen = path;
    await runImport(tester, () async {
      await tester.tap(find.byKey(importAddButtonKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(choice));
      await tester.pump(const Duration(milliseconds: 100));
    });
    await until(
      tester,
      'the summary "1 book imported"',
      () => find.text('1 book imported').evaluate().isNotEmpty,
    );
    expect(find.text('1 book imported'), findsWidgets);
    clearMessages();
    await tester.pumpAndSettle();
  }

  /// A message would lie over the next sheet for eight seconds.
  void clearMessages() => tester
      .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
      .clearSnackBars();

  Future<List<BookDetails>> books() => real(() async {
    final repository = DriftLibraryRepository(db);
    return [
      for (final item in await repository.listChildren(null))
        (await repository.getBook(item.id))!,
    ];
  });
}

// Integration journey of linking files on iOS (add-library task 2.30, design
// L11): audio is added to the library where it is, and not copied.
//
// Journey "ios-link" of `make e2e-ios` (docs/device-tests.md), on a simulator:
//
//   make e2e-ios ONLY=ios-link
//
// WHERE IT ENTERS. No test can tap the system's document picker: it belongs to
// another process. So the journey enters directly BELOW it: the debug-only
// call `linkForTest` of `DocumentPicker.swift` takes a path as if the user had
// chosen that file, and from there on everything is the app's own: the Swift
// code that keeps a security-scoped bookmark, the channel, the grant check,
// the import (tags, chapters, hash through the file's descriptor), the
// database and the screens. The option is switched off in the app until
// LIB-231; the journey gives the app the linking gateway itself.
//
//   1. "Add books", "Files": one m4b is linked,
//   2. "Add books", "Folder": a folder of two mp3 files becomes one book,
//   3. no copy: not one audio file in Golpo's storage, and no second file with
//      the same content anywhere in the app's own folders,
//   4. restart: the access is still there and the file can be read,
//   5. the file is renamed and moved: the bookmark follows it,
//   6. the file is deleted: the book says "File missing".
//
// The log has a line starting with `LINK` for each step, with what was counted.
// `copied: no` is the line to look for.
//
// The host runs the same steps against a stand-in for the Swift side:
// test/platform/ios_link_journey_test.dart.
//
// What only an iPhone proves: the picker itself, files outside the app's own
// folder (another app's, iCloud Drive, a USB drive), and access after a
// restart of the phone.
@Tags(['library-import'])
@Timeout(Duration(seconds: 90))
library;

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show debugPrint, listEquals;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/library/delete_book.dart'
    show libraryFileSystemProvider;
import 'package:golpo/features/library/import/file_picker_gateway.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo/features/library/library_availability_providers.dart';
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

import '../test/support/external_link_launcher_override.dart';
import '../test/support/fake_connectivity_source.dart';
import '../test/support/import_harness.dart';
import '../test/support/library_harness.dart';
import '../test/support/shell_harness.dart';

/// The picker with the user's choice made: [chosen] is what they tapped.
final class _ChosenPicker implements IosDocumentPicker {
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

const _audio = {'.mp3', '.m4a', '.m4b', '.aac', '.flac', '.opus', '.wav'};

/// The audio files below [folder], wherever they lie.
List<File> _audioIn(Directory folder) => [
  if (folder.existsSync())
    for (final f in folder.listSync(recursive: true, followLinks: false))
      if (f is File &&
          _audio.any(f.path.toLowerCase().endsWith) &&
          // The journey's own copy of the repository's test files.
          !f.path.contains('/Documents/e2e/'))
        f,
];

String _nameOf(String path) => path.split('/').last;

void main() {
  testWidgets('files and folders are linked on iOS, not copied', (
    tester,
  ) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final work = Directory.systemTemp.createTempSync('golpo-link-');
    addTearDown(() => work.deleteSync(recursive: true));
    // Everything the app can write to; on the host the test's own folder.
    final everywhere = Platform.isIOS ? Directory.systemTemp.parent : work;
    final storage = Directory('${work.path}/Storage')..createSync();
    final files = Directory('${work.path}/Files')..createSync();
    final book = File(fixturePath('chapters.m4b'))
        .copySync('${files.path}/Hobbit.m4b');
    final album = Directory('${files.path}/Album')..createSync();
    File(fixturePath('tagged.mp3')).copySync('${album.path}/01.mp3');
    File(fixturePath('cover-small.mp3')).copySync('${album.path}/02.mp3');
    final bytes = book.readAsBytesSync();

    Future<T> real<T>(Future<T> Function() body) async =>
        (await tester.runAsync(body)) as T;

    final picker = _ChosenPicker();
    final access = MethodChannelDocumentAccess();
    late LibraryDatabase db;

    Future<void> open() async {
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
            ).where((o) => o.origin != libraryFileSystemProvider),
            libraryFileSystemProvider.overrideWithValue(
              const IoImportFileSystem(),
            ),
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
        await real(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> close() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      await real(db.close);
    }

    Future<void> add(Key choice, String path) async {
      picker.chosen = path;
      await runImport(tester, () async {
        await tester.tap(find.byKey(importAddButtonKey));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(choice));
        await tester.pump(const Duration(milliseconds: 100));
      });
      expect(find.text('1 book imported'), findsWidgets);
      // It would lie over the "Files or Folder" sheet for eight seconds.
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
          .clearSnackBars();
      await tester.pumpAndSettle();
    }

    Future<List<BookDetails>> books() => real(() async {
      final repository = DriftLibraryRepository(db);
      return [
        for (final item in await repository.listChildren(null))
          (await repository.getBook(item.id))!,
      ];
    });

    Future<String> read(String uri) => real(() async {
      final document = await access.open(uri);
      try {
        final reader = const FdLinkedDocumentReader().chunks(uri, document);
        final head = Uint8List(12);
        await reader.readInto(head, head.length);
        await reader.close();
        return String.fromCharCodes(head, 4, 8);
      } finally {
        await access.close(document.handle);
      }
    });

    // ---- 1. and 2. a file, then a folder
    await open();
    await add(importChooseFilesKey, book.path);
    final linked = (await books()).single;
    final link = linked.files.single.link;
    expect(linked.book.title, 'The Hobbit', reason: 'the tags were read');
    expect(link?.documentUri, startsWith('bookmark:'));
    debugPrint('LINK file: "${linked.book.title}" is linked');

    await add(importChooseFolderKey, album.path);
    final folderBook = (await books()).firstWhere(
      (b) => b.book.id != linked.book.id,
    );
    expect(folderBook.files.map((f) => f.link?.displayName), [
      '01.mp3',
      '02.mp3',
    ]);
    expect({for (final f in folderBook.files) f.link?.grantUri}, hasLength(1));
    debugPrint('LINK folder: 2 files are linked under 1 bookmark');

    // ---- 3. nothing was copied
    final stored = _audioIn(storage);
    final same = [
      for (final f in _audioIn(everywhere))
        if (f.lengthSync() == bytes.length &&
            listEquals(f.readAsBytesSync(), bytes))
          f.path,
    ];
    final copied = stored.isNotEmpty || same.length != 1;
    debugPrint(
      'LINK copied: ${copied ? 'YES' : 'no'} (audio files in Golpo\'s '
      'storage: ${stored.length}; files with this content in all of the '
      'app\'s folders: ${same.length}, which must be the original alone)',
    );
    expect(stored, isEmpty);
    expect(same.map(_nameOf), ['Hobbit.m4b']);

    // ---- 4. restart
    await close();
    await open();
    final uri = link!.documentUri;
    final held = {for (final g in await real(access.persistedGrants)) g.uri};
    expect(held, {uri, folderBook.files.first.link!.grantUri});
    expect(await read(uri), 'ftyp');
    debugPrint('LINK restart: access is still there, the file can be read');

    // ---- 5. renamed and moved
    final elsewhere = Directory('${files.path}/Elsewhere')..createSync();
    final moved = book.renameSync('${elsewhere.path}/Hobbit (1937).m4b');
    final stat = (await real(() => access.stat([uri]))).single;
    expect(stat.displayName, 'Hobbit (1937).m4b');
    expect(await read(uri), 'ftyp');
    debugPrint('LINK moved: found again as "${stat.displayName}"');

    // ---- 6. deleted
    moved.deleteSync();
    final container = appContainer(tester);
    final status = await real(() async {
      final availability = await container.read(
        libraryAvailabilityProvider.future,
      );
      return (await availability.checkBook(linked.book.id))!.status;
    });
    expect(status, AvailabilityStatus.missing);
    await tester.pumpAndSettle();
    expect(find.textContaining('File missing'), findsWidgets);
    debugPrint('LINK deleted: the book says "File missing"');
    await close();
  });
}

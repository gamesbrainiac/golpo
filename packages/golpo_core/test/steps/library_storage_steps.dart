/// Real steps for the storage scenarios (LIB-315): books with stored sizes in
/// a library database, an in-memory covers directory, and a guard that counts
/// any HTTP client the storage queries would create.
library;

import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/import_test_file_systems.dart';
import 'registry.dart';

const _mb = 1024 * 1024;
const _gb = 1024 * _mb;
const _key = 'libraryStorage';
const _networkGuardKey = 'libraryStorage.networkGuard';

/// Set by `the device is offline` so other capabilities' steps can read it.
const deviceOfflineKey = 'device.offline';

/// Counts HTTP clients created while the storage queries run.
final class _CountingHttpOverrides extends HttpOverrides {
  int clients = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    clients++;
    throw const SocketException('The device is offline.');
  }
}

class _StorageScenario {
  _StorageScenario() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    usage = LibraryStorageUsage(
      database: db,
      fileSystem: MemoryImportFileSystem(),
      resolver: const StorageResolver(FixedStorageRoot('/data')),
    );
  }

  late final LibraryDatabase db;
  late final DriftLibraryRepository repo;
  late final LibraryStorageUsage usage;
  final overrides = _CountingHttpOverrides();
  final Map<String, BookStorage> shown = {};
  StorageSummary? summary;
  List<BookStorage> copiedList = const [];
  List<BookStorage> linkedList = const [];

  Future<void> addBook(String title, int bytes, {bool linked = false}) async {
    await repo.createBook(
      NewBook(
        title: title,
        files: [
          NewBookFile(
            relativePath: '$title.mp3',
            sizeBytes: bytes,
            link: linked
                ? LinkedLocation(
                    documentUri: 'content://doc/$title',
                    grantUri: 'content://doc/$title',
                    displayName: '$title.mp3',
                    modifiedAt: DateTime.utc(2026),
                  )
                : null,
          ),
        ],
      ),
    );
  }

  Future<void> openStorageDetails() async {
    await HttpOverrides.runWithHttpOverrides(() async {
      summary = await usage.summary();
      copiedList = await usage.listBooks();
      linkedList = await usage.listBooks(linked: true);
    }, overrides);
    for (final b in [...copiedList, ...linkedList]) {
      shown[b.title] = b;
    }
  }
}

_StorageScenario _of(ScenarioContext ctx) =>
    (ctx.state[_key] ??= _StorageScenario()) as _StorageScenario;

/// Registers the LIB-315 storage steps.
void registerLibraryStorageSteps(StepRegistry registry) {
  registry
    ..define('the device is offline', (ctx, args) {
      // The guard is installed around every storage query of the scenario.
      ctx.state[_networkGuardKey] = true;
      ctx.state[deviceOfflineKey] = true;
      _of(ctx);
    })
    ..define(
      'the library holds the book {string} whose files take {int} bytes',
      (ctx, args) async {
        await _of(ctx).addBook(args[0]! as String, args[1]! as int);
      },
    )
    ..define('the user opens the details of {string}', (ctx, args) async {
      final s = _of(ctx);
      final title = args[0]! as String;
      final id = (await s.repo.listChildren(null))
          .firstWhere((i) => i.title == title)
          .id;
      final book = await s.usage.bookUsage(id);
      expect(book, isNotNull);
      s.shown[title] = book!;
    })
    ..define('the size of {string} is shown as {string}', (ctx, args) {
      final book = _of(ctx).shown[args[0]! as String];
      expect(book, isNotNull);
      expect(formatBookSize(book!.shownBytes), args[1]);
    })
    ..define(
      'the library holds the book {string} taking {int} MB and the book {string} taking {int} GB',
      (ctx, args) async {
        final s = _of(ctx);
        await s.addBook(args[0]! as String, (args[1]! as int) * _mb);
        await s.addBook(args[2]! as String, (args[3]! as int) * _gb);
      },
    )
    ..define('the user opens the library storage details', (ctx, args) async {
      await _of(ctx).openStorageDetails();
    })
    ..define('the total usage is shown as {string}', (ctx, args) {
      expect(formatBookSize(_of(ctx).summary!.golpoBytes), args[0]);
    })
    ..define('the books are listed by size as {string}, {string}', (ctx, args) {
      expect(
        [for (final b in _of(ctx).copiedList) b.title],
        [args[0], args[1]],
      );
    })
    ..define(
      'the library holds the copied book {string} of {int} bytes and the linked book {string} of {int} bytes',
      (ctx, args) async {
        final s = _of(ctx);
        await s.addBook(args[0]! as String, args[1]! as int);
        await s.addBook(args[2]! as String, args[3]! as int, linked: true);
      },
    )
    ..define('{string} is listed as stored in your files', (ctx, args) {
      final s = _of(ctx);
      expect([for (final b in s.linkedList) b.title], contains(args[0]));
      expect([for (final b in s.copiedList) b.title], isNot(contains(args[0])));
    })
    ..define('the space Golpo uses is shown as {string}', (ctx, args) {
      expect(formatBookSize(_of(ctx).summary!.golpoBytes), args[0]);
    });
}

const _ownGuardKey = 'libraryStorage.ownNetworkGuard';

/// Runs [body] under a counting guard of its own (the backup scenarios,
/// LIB-112), so "no network request is made" checks what it did.
Future<T> runUnderNetworkGuard<T>(
  ScenarioContext ctx,
  Future<T> Function() body,
) {
  final guard =
      (ctx.state[_ownGuardKey] ??= _CountingHttpOverrides())
          as _CountingHttpOverrides;
  return HttpOverrides.runWithHttpOverrides(body, guard);
}

/// "no network request is made": real for scenarios that ran their work
/// under a counting guard (see `the device is offline` and
/// [runUnderNetworkGuard]); a scenario without a guard fails.
void checkNoNetworkRequest(ScenarioContext ctx, String text) {
  final own = ctx.state[_ownGuardKey];
  if (own is _CountingHttpOverrides) {
    expect(own.clients, 0);
    return;
  }
  if (ctx.state[_networkGuardKey] != true) throw UnimplementedError(text);
  expect(_of(ctx).overrides.clients, 0);
}

/// Real steps for the nested folder, move and reorder scenarios (LIB-304).
///
/// "The current level" is the library root. Manual order is the stored
/// `sortOrder` (sort modes are a later task), so "the sort is set to manual"
/// needs no state.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'library_repository_world.dart';
import 'registry.dart';

Future<LibraryItem> _rootItem(LibraryWorld w, String title) async =>
    (await w.repo.listChildren(null)).firstWhere((i) => i.title == title);

Future<List<String>> _titles(LibraryWorld w, String? parentId) async => [
  for (final i in await w.repo.listChildren(parentId)) i.title,
];

LibraryException _error(LibraryWorld w) {
  final error = w.memo['error'];
  expect(error, isA<LibraryException>());
  return error! as LibraryException;
}

/// Registers the LIB-304 steps.
void registerLibraryFolderSteps(StepRegistry registry) {
  registry
    ..define('the user creates a folder named {string}', (ctx, args) async {
      await LibraryWorld.of(ctx).repo.createFolder(title: args[0]! as String);
    })
    ..define('an empty folder {string} appears in the current level', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      try {
        final folder = await _rootItem(w, args[0]! as String);
        expect(folder, isA<LibraryFolder>());
        expect(await w.repo.listChildren(folder.id), isEmpty);
      } finally {
        await w.dispose();
      }
    })
    ..define('the current level has a folder named {string}', (
      ctx,
      args,
    ) async {
      await LibraryWorld.of(ctx).repo.createFolder(title: args[0]! as String);
    })
    ..define('the user names a folder {string} in the current level', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      try {
        await w.repo.createFolder(title: args[0]! as String);
      } on LibraryException catch (e) {
        w.memo['error'] = e;
      }
    })
    ..define('the name is rejected with a request for a different one', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      try {
        expect(_error(w).kind, LibraryErrorKind.nameConflict);
        expect(_error(w).message, isNotEmpty);
        expect(await _titles(w, null), ['Sci-fi']);
      } finally {
        await w.dispose();
      }
    })
    ..define('the current level has the book {string} and a folder {string}', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      await w.repo.createBook(NewBook(title: args[0]! as String));
      await w.repo.createFolder(title: args[1]! as String);
    })
    ..define('the user moves the book {string} into the folder {string}', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      final book = await _rootItem(w, args[0]! as String);
      final folder = await _rootItem(w, args[1]! as String);
      await w.repo.move(book.id, newParentId: folder.id);
    })
    ..define('the current level no longer lists the book {string}', (
      ctx,
      args,
    ) async {
      expect(
        await _titles(LibraryWorld.of(ctx), null),
        isNot(contains(args[0])),
      );
    })
    ..define('the folder {string} contains the book {string}', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      try {
        final folder = await _rootItem(w, args[0]! as String);
        expect(await _titles(w, folder.id), contains(args[1]));
      } finally {
        await w.dispose();
      }
    })
    ..define('the folder {string} contains a folder {string}', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      final outer = await w.repo.createFolder(title: args[0]! as String);
      final inner = await w.repo.createFolder(
        title: args[1]! as String,
        parentId: outer.id,
      );
      w.memo['outer'] = outer.id;
      w.memo['inner'] = inner.id;
    })
    ..define('the user moves the folder {string} into the folder {string}', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      try {
        await w.repo.move(
          w.memo['outer']! as String,
          newParentId: w.memo['inner']! as String,
        );
      } on LibraryException catch (e) {
        w.memo['error'] = e;
      }
    })
    ..define('the move is refused with a message', (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      try {
        expect(_error(w).kind, LibraryErrorKind.cycle);
        expect(_error(w).message, isNotEmpty);
        final outer = await w.repo.getItem(w.memo['outer']! as String);
        expect(outer!.parentId, isNull);
      } finally {
        await w.dispose();
      }
    })
    ..define('the sort is set to manual', (ctx, args) {
      // Manual order is the stored order; nothing to set up.
    })
    ..define(
      'the current level lists the books {string} and {string} in that order',
      (ctx, args) async {
        final w = LibraryWorld.of(ctx);
        await w.repo.createBook(NewBook(title: args[0]! as String));
        await w.repo.createBook(NewBook(title: args[1]! as String));
      },
    )
    ..define('the user drags the book {string} above the book {string}', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      final dragged = await _rootItem(w, args[0]! as String);
      final target = await _rootItem(w, args[1]! as String);
      final ids = [
        for (final i in await w.repo.listChildren(null))
          if (i.id != dragged.id) i.id,
      ];
      ids.insert(ids.indexOf(target.id), dragged.id);
      await w.repo.reorder(null, ids);
    })
    ..define('the order is {string} then {string}', (ctx, args) async {
      expect(await _titles(LibraryWorld.of(ctx), null), [args[0], args[1]]);
    })
    ..define('the order is the same after the library is reopened', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      try {
        final before = await _titles(w, null);
        await w.relaunch();
        expect(await _titles(w, null), before);
      } finally {
        await w.dispose();
      }
    })
    ..define('grouping {string} with {string} fails half way', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      w.memo['before'] = await w.outline();
      await w.relaunchCrashingAfter('target-reordered');
      final dragged = await _rootItem(w, args[0]! as String);
      final target = await _rootItem(w, args[1]! as String);
      await expectLater(
        w.repo.moveIntoNewFolder(
          [target.id, dragged.id],
          title: 'New folder',
          at: target.id,
        ),
        throwsStateError,
      );
    })
    ..define('the library is exactly as it was before the grouping', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      expect(await w.outline(), w.memo['before']);
    })
    ..define(
      '{string} and {string} are grouped and taking it back fails half way',
      (ctx, args) async {
        final w = LibraryWorld.of(ctx);
        final dragged = await _rootItem(w, args[0]! as String);
        final target = await _rootItem(w, args[1]! as String);
        await w.relaunch();
        final made = await w.repo.moveIntoNewFolder(
          [target.id, dragged.id],
          title: 'New folder',
          at: target.id,
        );
        w.memo['grouped'] = await w.outline();
        await w.relaunchCrashingAfter('folder-removed');
        await expectLater(w.repo.undoMove(made.undo), throwsStateError);
      },
    )
    ..define('the library is exactly as it was after the grouping', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      try {
        expect(await w.outline(), w.memo['grouped']);
        expect(w.memo['grouped'], isNot(w.memo['before']));
      } finally {
        await w.dispose();
      }
    });
}

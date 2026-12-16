/// Real steps for the rename and cover scenarios (LIB-311), on the delete
/// world (a library database and an in-memory file system).
library;

import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;
import 'package:golpo_core/golpo_core.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

import '../support/delete_test_world.dart';
import 'library_delete_steps.dart' show libraryScenarioOf;
import 'registry.dart';

/// Keeps the bytes written to each file (the memory file system keeps only
/// lengths), by the path the file ends up at.
final class _CapturingFileSystem implements ImportFileSystem {
  _CapturingFileSystem(this.inner);

  final ImportFileSystem inner;
  final Map<String, BytesBuilder> _open = {};
  final Map<String, Uint8List> stored = {};

  @override
  Future<ChunkWriter> createWrite(String path) async {
    final writer = await inner.createWrite(path);
    final builder = _open[path] = BytesBuilder();
    return _Capture(writer, builder);
  }

  @override
  Future<void> rename(String from, String to) async {
    await inner.rename(from, to);
    final builder = _open.remove(from);
    if (builder != null) stored[to] = builder.takeBytes();
  }

  @override
  Future<void> delete(String path) async {
    stored.remove(path);
    await inner.delete(path);
  }

  @override
  Future<ImportEntryInfo?> stat(String path) => inner.stat(path);

  @override
  Future<ChunkReader> openRead(String path) => inner.openRead(path);

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) =>
      inner.createDirectory(path, recursive: recursive);

  @override
  Future<List<String>> list(String path) => inner.list(path);

  @override
  Future<String> resolveLinks(String path) => inner.resolveLinks(path);
}

final class _Capture implements ChunkWriter {
  _Capture(this._inner, this._bytes);

  final ChunkWriter _inner;
  final BytesBuilder _bytes;

  @override
  Future<void> write(Uint8List buffer, int length) {
    _bytes.add(Uint8List.sublistView(buffer, 0, length));
    return _inner.write(buffer, length);
  }

  @override
  Future<void> flush() => _inner.flush();

  @override
  Future<void> close() => _inner.close();
}

class _EditScenario {
  _EditScenario(this.world) : fs = _CapturingFileSystem(world.fs) {
    editor = BookEditor(
      repository: world.repo,
      resolver: const StorageResolver(FixedStorageRoot(deleteTestRoot)),
      fileSystem: fs,
    );
  }

  static Future<_EditScenario> of(ScenarioContext ctx) async {
    final existing = ctx.state['editScenario'];
    if (existing != null) return existing as _EditScenario;
    final base = await libraryScenarioOf(ctx);
    final made = _EditScenario(base.world);
    made.books = base.books;
    ctx.state['editScenario'] = made;
    return made;
  }

  final DeleteWorld world;
  final _CapturingFileSystem fs;
  late final BookEditor editor;
  late Map<String, LibraryBook> books;

  Future<LibraryBook> reload(String title) async {
    final fresh = await world.repo.getItem(books[title]!.id);
    return books[title] = fresh! as LibraryBook;
  }

  Future<void> edit(String title, BookEdit edit) async {
    final result = await editor.edit(books[title]!.id, edit);
    expect(result, isA<BookEdited>(), reason: '$result');
    await reload(title);
  }
}

Uint8List _png(int width, int height) {
  final image = img.Image(width: width, height: height)
    ..clear(img.ColorRgb8(200, 30, 30));
  return img.encodePng(image);
}

/// Registers the LIB-311 domain steps.
void registerLibraryEditSteps(StepRegistry registry) {
  registry
    ..define('the user changes the title of {string} to {string}', (
      ctx,
      args,
    ) async {
      final s = await _EditScenario.of(ctx);
      final old = args[0]! as String;
      final book = s.books[old]!;
      await s.edit(old, BookEdit(title: args[1]! as String));
      s.books[args[1]! as String] = s.books.remove(old)!;
      expect(s.books[args[1]! as String]!.id, book.id);
    })
    ..define('the library lists the book {string}', (ctx, args) async {
      final s = await _EditScenario.of(ctx);
      final titles = [
        for (final i in await s.world.repo.listChildren(null))
          if (i is LibraryBook) i.title,
      ];
      expect(titles, contains(args[0]));
    })
    ..define('searching {string} lists the book {string}', (ctx, args) async {
      // Search itself is LIB-309; this checks what it reads: the normalised
      // title column the edit must keep in step with the title.
      final s = await _EditScenario.of(ctx);
      final rows = await s.world.db
          .customSelect(
            "SELECT title FROM items WHERE kind = 'book' "
            'AND title_normalized LIKE ?',
            variables: [
              Variable.withString('%${normalizeTitle(args[0]! as String)}%'),
            ],
          )
          .get();
      expect([for (final r in rows) r.read<String>('title')], [args[1]]);
    })
    ..define('the audio file of the book is untouched', (ctx, args) async {
      final s = await _EditScenario.of(ctx);
      for (final book in s.books.values) {
        expect(
          s.world.mem.lengthOf('$deleteTestRoot/Books/${book.id}/part1.mp3'),
          3,
        );
      }
      expect(s.world.fs.deleted.where((p) => p.contains('/Books/')), isEmpty);
    })
    ..define(
      'the user picks an image of {int} by {int} pixels as the cover of {string}',
      (ctx, args) async {
        final s = await _EditScenario.of(ctx);
        final png = _png(args[0]! as int, args[1]! as int);
        await s.edit(args[2]! as String, BookEdit(cover: CoverChange.set(png)));
      },
    )
    ..define('the book {string} uses that image as its cover', (
      ctx,
      args,
    ) async {
      final s = await _EditScenario.of(ctx);
      final book = await s.reload(args[0]! as String);
      expect(BookEditor.isCustomCover(book.coverPath), isTrue);
      final bytes = s.fs.stored['$deleteTestRoot/${book.coverPath}']!;
      final pixel = img.decodeJpg(bytes)!.getPixel(5, 5);
      expect(pixel.r, closeTo(200, 12));
      expect(pixel.g, closeTo(30, 12));
    })
    ..define('the stored cover is scaled down to a bounded size', (
      ctx,
      args,
    ) async {
      final s = await _EditScenario.of(ctx);
      final book = s.books.values.single;
      final decoded = img.decodeJpg(
        s.fs.stored['$deleteTestRoot/${book.coverPath}']!,
      )!;
      expect(decoded.width, lessThanOrEqualTo(CoverLimits.maxEdge));
      expect(decoded.height, lessThanOrEqualTo(CoverLimits.maxEdge));
      expect(decoded.width, CoverLimits.maxEdge);
    })
    ..define(
      'the library holds the book {string} with a custom cover and an embedded cover',
      (ctx, args) async {
        final base = await libraryScenarioOf(ctx);
        final book = await base.world.addBook(args[0]! as String);
        base.books[book.title] = book;
        // The import stored the embedded cover as `Covers/<id>.jpg`.
        await base.world.db.customStatement(
          'UPDATE items SET cover_path = ? WHERE id = ?',
          ['Covers/${book.id}.jpg', book.id],
        );
        final s = await _EditScenario.of(ctx);
        await s.reload(book.title);
        await s.edit(
          book.title,
          BookEdit(cover: CoverChange.set(_png(300, 200))),
        );
        final custom = s.books[book.title]!.coverPath;
        expect(BookEditor.isCustomCover(custom), isTrue);
        expect(s.world.fileExists(custom!), isTrue);
      },
    )
    ..define('the user removes the custom cover of {string}', (
      ctx,
      args,
    ) async {
      final s = await _EditScenario.of(ctx);
      await s.edit(
        args[0]! as String,
        const BookEdit(cover: CoverChange.remove()),
      );
    })
    ..define('the book {string} shows its embedded cover', (ctx, args) async {
      final s = await _EditScenario.of(ctx);
      final book = await s.reload(args[0]! as String);
      expect(book.coverPath, 'Covers/${book.id}.jpg');
      expect(s.world.fileExists(book.coverPath!), isTrue);
      expect(
        s.world.mem
            .filesUnder('$deleteTestRoot/Covers')
            .where((p) => p.contains('.custom-')),
        isEmpty,
      );
    });
}

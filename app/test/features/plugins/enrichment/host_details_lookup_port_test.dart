// The host-backed details lookup port (task 8.11 of add-plugin-runtime): the
// REAL port over a real `PluginHost` with the bundled Open Library plugin,
// answered by the plugin's recorded fixtures through the hermetic HTTPS
// harness; only the network is faked. The candidate sheet is the real one,
// and the book editor is the real one over the world's library database.
import 'dart:async';
import 'dart:io' show HttpOverrides;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/edit/book_editor_provider.dart';
import 'package:golpo/features/plugins/enrichment/candidate_sheet.dart';
import 'package:golpo/features/plugins/enrichment/details_lookup_port.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart' show BookLookup;
import 'package:golpo_plugin_host/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/candidate_harness.dart';

// Recorded answers (the fixtures README).
const _draculaTitle = 'Dracula';
const _draculaAuthor = 'Bram Stoker';
const _weakTitle = 'Synthetic Weak Match';
const _weakAuthor = 'Unknown Writer';
const _offlineTitle = 'Synthetic Uncached Offline';
const _offlineAuthor = 'Test Author';

/// The weak match's only candidate (below the automatic threshold).
const _weakCandidateKey = '$openLibraryId/OL99990005W';

/// Runs real I/O (sockets, files, isolates) while the test clock waits.
Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 400 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    // Advance the test clock too: the host's queue uses timers started here.
    await tester.pump(const Duration(milliseconds: 25));
  }
  expect(done(), isTrue, reason: 'timed out waiting');
}

/// The real port, its calls made in the real-async zone: `testWidgets` keeps
/// timers and sockets started in its own zone from ever firing unless the
/// test pumps, so the host's real work runs outside it.
final class _RealZonePort implements DetailsLookupPort {
  _RealZonePort(this._zone, this._port);

  final Zone _zone;
  final HostDetailsLookupPort _port;

  Future<T> _real<T>(Future<T> Function() call) {
    final done = Completer<T>();
    _zone.run(() => call().then(done.complete, onError: done.completeError));
    return done.future;
  }

  @override
  Stream<String> get lookupsFinished => _port.lookupsFinished;

  @override
  Future<DetailsActions> actionsFor(String bookId) =>
      _real(() => _port.actionsFor(bookId));

  @override
  Future<List<DetailCandidate>> kept(String bookId) =>
      _real(() => _port.kept(bookId));

  @override
  Future<LookupResult> lookUp(String bookId) =>
      _real(() => _port.lookUp(bookId));

  @override
  Future<List<DetailSourcePlugin>> sources() => _real(_port.sources);

  @override
  Future<BookLookup> findMissing(String bookId, {required Set<String> only}) =>
      _real(() => _port.findMissing(bookId, only: only));

  @override
  Future<bool> applyDetails(String bookId, DetailCandidate c) =>
      _real(() => _port.applyDetails(bookId, c));

  @override
  Future<Uint8List?> downloadCover(String bookId, DetailCandidate c) =>
      _real(() => _port.downloadCover(bookId, c));

  @override
  Future<void> markApplied(String bookId, DetailCandidate c) =>
      _real(() => _port.markApplied(bookId, c));
}

final class _Rig {
  _Rig(this.world, this.zone);

  final OpenLibraryWorld world;
  final Zone zone;
  late final HostDetailsLookupPort port = HostDetailsLookupPort(world.host);
  late final DetailsLookupPort sheetPort = _RealZonePort(zone, port);

  Future<LibraryBook> importBook(
    WidgetTester tester,
    String title,
    String author,
  ) async => (await tester.runAsync(
    () => world.importAndEnrich(title, author: author),
  ))!;

  /// A book no lookup has seen (nothing kept for it).
  Future<LibraryBook> addBook(
    WidgetTester tester,
    String title,
    String author,
  ) async => (await tester.runAsync(
    () => world.library.createBook(NewBook(title: title, author: author)),
  ))!;

  Future<LibraryBook> book(WidgetTester tester, String id) async =>
      (await tester.runAsync(() => world.book(id)))!;

  Future<void> openSheet(
    WidgetTester tester, {
    required String bookId,
    required CandidateSheetMode mode,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          detailsLookupPortProvider.overrideWithValue(sheetPort),
          bookEditorProvider.overrideWith(
            (ref) => BookEditor(
              repository: world.library,
              resolver: StorageResolver(world.storageRoot!),
              fileSystem: const IoImportFileSystem(),
            ),
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    showCandidateSheet(context, bookId: bookId, mode: mode),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
}

Future<_Rig> _start(WidgetTester tester) async {
  final world = (await tester.runAsync(
    () => OpenLibraryWorld.start(coverImage: testCoverBytes),
  ))!;
  addTearDown(() => tester.runAsync(world.close));
  final zone = (await tester.runAsync(() async => Zone.current))!;
  return _Rig(world, zone);
}

void main() {
  // The test binding answers every HttpClient with a 400; the hermetic HTTPS
  // harness is a real loopback server, so the real client must be used.
  setUpAll(() => HttpOverrides.global = null);

  testWidgets('Review details loads the candidates the lookup kept', (
    tester,
  ) async {
    final rig = await _start(tester);
    final book = await rig.importBook(tester, _weakTitle, _weakAuthor);
    final requests = rig.world.apiRequests.length;

    await rig.openSheet(
      tester,
      bookId: book.id,
      mode: CandidateSheetMode.review,
    );
    await _until(
      tester,
      () => find.byKey(candidateKey(_weakCandidateKey)).evaluate().isNotEmpty,
    );

    expect(find.text('A Different Tale Entirely'), findsOneWidget);
    expect(find.text('Someone Else'), findsOneWidget);
    // Kept answers: no new request, and the book is unchanged.
    expect(rig.world.apiRequests, hasLength(requests));
    final unchanged = await rig.book(tester, book.id);
    expect(unchanged.title, _weakTitle);
    expect(unchanged.author, _weakAuthor);
    expect(
      (await tester.runAsync(() => rig.port.actionsFor(book.id)))!.review,
      isTrue,
    );
  });

  testWidgets('Find details online performs a fresh lookup', (tester) async {
    final rig = await _start(tester);
    final book = await rig.addBook(tester, _weakTitle, _weakAuthor);
    expect(
      await tester.runAsync(() => rig.port.kept(book.id)),
      isEmpty,
      reason: 'nothing was kept before the lookup',
    );
    final requests = rig.world.apiRequests.length;

    await rig.openSheet(tester, bookId: book.id, mode: CandidateSheetMode.find);
    await _until(
      tester,
      () => find.byKey(candidateKey(_weakCandidateKey)).evaluate().isNotEmpty,
    );

    expect(rig.world.apiRequests.length, greaterThan(requests));
  });

  testWidgets('choosing a candidate applies it as a user edit that later '
      'enrichment never overwrites', (tester) async {
    final rig = await _start(tester);
    final book = await rig.addBook(tester, _draculaTitle, _draculaAuthor);

    await rig.openSheet(tester, bookId: book.id, mode: CandidateSheetMode.find);
    await _until(
      tester,
      () => find.byKey(candidateListKey).evaluate().isNotEmpty,
    );
    // Pick a candidate that is not the book's own title, with a cover.
    final applied = (await tester.runAsync(() => rig.port.lookUp(book.id)))!;
    final found = (applied as LookupFound).candidates;
    final chosen = found.firstWhere(
      (c) => c.hasCover && c.title != _draculaTitle,
    );

    await tester.ensureVisible(find.byKey(candidateKey(chosen.key)));
    await tester.tap(find.byKey(candidateKey(chosen.key)));
    await _until(
      tester,
      () => find.byKey(candidateSheetKey).evaluate().isEmpty,
    );

    final edited = await rig.book(tester, book.id);
    expect(edited.title, chosen.title);
    expect(edited.author, chosen.authorLine);
    expect(BookEditor.isCustomCover(edited.coverPath), isTrue);
    // The cover came through the host's fetcher: the only requests are to
    // the plugin's own hosts, and the cover host was asked.
    expect(rig.world.https.requests.map((r) => r.host).toSet(), {
      'openlibrary.org',
      'covers.openlibrary.org',
    });

    // Enrichment that runs later fills only what the user left alone.
    await tester.runAsync(
      () => rig.world.library.fillMissingDetails(
        book.id,
        author: 'Someone Else Entirely',
        coverPath: 'Covers/other.jpg',
      ),
    );
    final after = await rig.book(tester, book.id);
    expect(after.title, chosen.title);
    expect(after.author, chosen.authorLine);
    expect(after.coverPath, edited.coverPath);
  });

  testWidgets('offline, Find details online says so plainly', (tester) async {
    final rig = await _start(tester);
    final book = await rig.importBook(tester, _offlineTitle, _offlineAuthor);

    await rig.openSheet(tester, bookId: book.id, mode: CandidateSheetMode.find);
    await _until(
      tester,
      () => find.text(lookupFailedText).evaluate().isNotEmpty,
    );

    expect(find.byKey(candidateRetryKey), findsOneWidget);
    expect(find.byKey(candidateListKey), findsNothing);
  });
}

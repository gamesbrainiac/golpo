import 'dart:async';
import 'dart:io' show ZLibEncoder;
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/edit/book_editor_provider.dart';
import 'package:golpo/features/library/widgets/library_sort_button.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/features/plugins/enrichment/details_lookup_port.dart';
import 'package:golpo/features/plugins/enrichment/details_search_sheet.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show BookLookup, BookLookupOutcome;
import 'package:material_ui/material_ui.dart' show Key;

import 'delete_checks.dart';
import 'library_harness.dart';
import 'shell_harness.dart';
import 'test_file_system.dart';

/// The "downloaded" cover of every fake candidate: an 8x8 PNG that really
/// decodes under `flutter test` (a hand-written byte string did not, which
/// left a broken-image placeholder in the golden).
final Uint8List testCoverBytes = _solidPng(8, 8, 0x2F, 0x6F, 0x9F);

Uint8List _solidPng(int width, int height, int r, int g, int b) {
  final raw = BytesBuilder();
  for (var y = 0; y < height; y++) {
    raw.addByte(0); // filter: none
    for (var x = 0; x < width; x++) {
      raw.add([r, g, b]);
    }
  }
  final out = BytesBuilder()
    ..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  void chunk(String type, List<int> data) {
    final body = [...type.codeUnits, ...data];
    out
      ..add((ByteData(4)..setUint32(0, data.length)).buffer.asUint8List())
      ..add(body)
      ..add((ByteData(4)..setUint32(0, _crc32(body))).buffer.asUint8List());
  }

  chunk(
    'IHDR',
    (ByteData(13)
          ..setUint32(0, width)
          ..setUint32(4, height)
          ..setUint8(8, 8) // bit depth
          ..setUint8(9, 2)) // colour type: RGB
        .buffer
        .asUint8List(),
  );
  chunk('IDAT', ZLibEncoder().convert(raw.toBytes()));
  chunk('IEND', const []);
  return out.toBytes();
}

int _crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}

/// A [DetailsLookupPort] with scripted answers.
final class FakeDetailsLookup implements DetailsLookupPort {
  /// Whether an enabled plugin declares `metadata`.
  bool metadataEnabled = true;

  /// The kept candidates by book id, best first.
  final Map<String, List<DetailCandidate>> keptBy = {};

  /// What a fresh lookup answers.
  LookupResult lookUpResult = const LookupFailed();

  /// Books a cover was requested for (through the fetcher, never directly).
  final List<String> coverRequests = [];

  /// Books marked applied.
  final List<String> applied = [];

  /// Announces a finished background lookup.
  final finished = StreamController<String>.broadcast(sync: true);

  @override
  Stream<String> get lookupsFinished => finished.stream;

  Future<void> close() => finished.close();

  @override
  Future<DetailsActions> actionsFor(String bookId) async => DetailsActions(
    review: metadataEnabled && (keptBy[bookId] ?? const []).isNotEmpty,
    find: metadataEnabled,
  );

  @override
  Future<List<DetailCandidate>> kept(String bookId) async =>
      keptBy[bookId] ?? const [];

  @override
  Future<LookupResult> lookUp(String bookId) async => lookUpResult;

  /// The plugins a search for missing details may ask.
  List<DetailSourcePlugin> sourcePlugins = [
    (id: 'open-library', name: 'Open Library'),
  ];

  /// How the lookup of a book ends, by id; one that is not here is filled. A
  /// list with several answers gives them one after the other.
  final Map<String, List<BookLookup>> missingBy = {};

  /// Holds back the answer of [findMissing] while set.
  Completer<void>? gate;

  /// Every call of [findMissing]: the book and the plugins it may ask.
  final List<(String, Set<String>)> searched = [];

  /// Candidates whose other details were added.
  final List<String> detailed = [];

  /// Whether adding those details works.
  bool detailsWork = true;

  @override
  Future<List<DetailSourcePlugin>> sources() async => sourcePlugins;

  @override
  Future<BookLookup> findMissing(
    String bookId, {
    required Set<String> only,
  }) async {
    searched.add((bookId, only));
    await gate?.future;
    final answers = missingBy[bookId];
    if (answers == null) return const BookLookup(BookLookupOutcome.filled);
    return answers.length == 1 ? answers.single : answers.removeAt(0);
  }

  @override
  Future<bool> applyDetails(String bookId, DetailCandidate candidate) async {
    if (detailsWork) detailed.add(candidate.key);
    return detailsWork;
  }

  @override
  Future<Uint8List?> downloadCover(
    String bookId,
    DetailCandidate candidate,
  ) async {
    coverRequests.add(candidate.key);
    return candidate.hasCover ? testCoverBytes : null;
  }

  @override
  Future<void> markApplied(String bookId, DetailCandidate candidate) async {
    applied.add(candidate.key);
    keptBy.remove(bookId);
  }
}

FakeDetailsLookup? _lookup;

/// The scenario's fake host.
FakeDetailsLookup get fakeDetails {
  if (_lookup == null) {
    _lookup = FakeDetailsLookup();
    addTearDown(() async {
      await _lookup?.close();
      _lookup = null;
    });
  }
  return _lookup!;
}

/// The three candidates "Open Library" kept for a book, best first.
List<DetailCandidate> threeKeptCandidates(String pluginName) => [
  DetailCandidate(
    pluginId: 'open-library',
    pluginName: pluginName,
    candidateId: 'OL1',
    title: 'Dracula',
    authors: const ['Bram Stoker'],
    year: 1897,
    hasCover: true,
  ),
  DetailCandidate(
    pluginId: 'open-library',
    pluginName: pluginName,
    candidateId: 'OL2',
    title: "Dracula's Guest",
    authors: const ['Bram Stoker'],
    year: 1914,
  ),
  DetailCandidate(
    pluginId: 'open-library',
    pluginName: pluginName,
    candidateId: 'OL3',
    title: 'Dracula: A Mystery Story',
    authors: const ['Bram Stoker', 'Nina Auerbach'],
  ),
];

/// The overrides of a scenario with the fake host and a cover encoder that
/// keeps the bytes (the real one decodes on an isolate).
List<Override> candidateOverrides() => [
  detailsLookupPortProvider.overrideWithValue(fakeDetails),
  coverEncoderProvider.overrideWithValue(
    (bytes) async => CoverImage(bytes: bytes, mimeType: 'image/jpeg'),
  ),
];

/// Pumps the app with the fake host unless a step did already.
Future<void> ensureCandidateApp(WidgetTester tester) async {
  if (!golpoAppPumped) {
    // A cover the editor moves into place becomes readable by the rows.
    final prefix = '$testStorageRoot/';
    testFileSystem.onRename = (from, to) {
      final bytes = testFileSystem.data[to];
      if (bytes != null && to.startsWith(prefix)) {
        testLibrary.coverFiles[to.substring(prefix.length)] = bytes;
      }
    };
    addTearDown(() => testFileSystem.onRename = null);
    await pumpGolpoApp(tester, overrides: candidateOverrides());
  }
}

/// Opens the actions menu of the book titled [title].
Future<void> openBookActions(WidgetTester tester, String title) async {
  await ensureCandidateApp(tester);
  await tester.tap(find.byTooltip('Actions for $title'));
  await tester.pumpAndSettle();
}

/// Opens [entry] ([rowReviewKey] or [rowFindKey]) of the book [title].
Future<void> openCandidateSheet(
  WidgetTester tester,
  String title,
  Key entry,
) async {
  await openBookActions(tester, title);
  await tester.tap(find.byKey(entry));
  await tester.pumpAndSettle();
}

/// Seeds the library with the book [title] and [pluginName]'s three kept
/// candidates for it.
Future<void> seedKeptCandidates(String title, String pluginName) async {
  final book = await testLibrary.addBook(title);
  seedBookFiles(book);
  fakeDetails.keptBy[book.id] = threeKeptCandidates(pluginName);
}

/// Lets a search for missing details run to its end or its next wait.
Future<void> pumpDetailsSearch(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// Opens "Find missing details" for the whole library.
Future<void> openLibrarySearch(WidgetTester tester) async {
  await ensureCandidateApp(tester);
  await tester.tap(find.byKey(librarySortButtonKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(libraryFindDetailsEntryKey));
  await tester.pumpAndSettle();
}

/// Starts it and lets it run.
Future<void> searchWholeLibrary(WidgetTester tester) async {
  await openLibrarySearch(tester);
  await tester.tap(find.byKey(detailsSearchStartKey));
  await pumpDetailsSearch(tester);
}

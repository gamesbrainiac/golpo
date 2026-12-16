import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/edit/book_editor_provider.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/features/plugins/enrichment/details_lookup_port.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart' show Key;

import 'delete_checks.dart';
import 'library_harness.dart';
import 'shell_harness.dart';
import 'test_file_system.dart';

/// A 1x1 PNG: the "downloaded" cover of every fake candidate.
final Uint8List testCoverBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/'
  'q842iQAAAABJRU5ErkJggg==',
);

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
    addTearDown(() => _lookup = null);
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

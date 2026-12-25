/// A seeded, deterministic library of thousands of books written through the
/// real repository into a real database (add-library 1.14, design 7).
///
/// The same seed always gives the same titles, authors, folders, files and
/// progress, so a measured number can be compared from run to run.
library;

import 'dart:math';

import 'package:drift/drift.dart';
import 'package:golpo_core/golpo_core.dart';

/// What [seedLargeLibrary] created.
final class SeededLibrary {
  const SeededLibrary({
    required this.bookCount,
    required this.folderIds,
    required this.busiestFolderId,
    required this.rootBookCount,
    required this.finishedCount,
    required this.withProgressCount,
  });

  /// Number of books (not folders).
  final int bookCount;

  /// Ids of every folder, at depths 1 to 4.
  final List<String> folderIds;

  /// The folder holding the most books.
  final String busiestFolderId;

  /// Books directly at the root.
  final int rootBookCount;

  /// Books marked finished.
  final int finishedCount;

  /// Books with a saved position that are not finished.
  final int withProgressCount;
}

const _adjectives = [
  'Silent',
  'Golden',
  'Lost',
  'Hidden',
  'Last',
  'Wandering',
  'Crimson',
  'Forgotten',
  'Distant',
  'Quiet',
  'Broken',
  'Eternal',
  'Secret',
  'Winter',
  'Burning',
  'Hollow',
  'Gentle',
  'Restless',
  'Ancient',
  'Bright',
];
const _nouns = [
  'River',
  'Garden',
  'Kingdom',
  'Letter',
  'Harbour',
  'Mountain',
  'Voyage',
  'Orchard',
  'Mirror',
  'Bridge',
  'Lantern',
  'Chronicle',
  'Island',
  'Storm',
  'Library',
  'Journey',
  'Empire',
  'Whisper',
  'Station',
  'Promise',
];
const _accented = [
  'Café Noir',
  'Zoë and the Sea',
  'Über den Wolken',
  'Les Misérables',
  'El niño perdido',
  'Smörgåsbord Stories',
  'Crème Brûlée Mysteries',
  'Ångström Nights',
];
const _nonLatin = [
  'পথের পাঁচালী', 'আরণ্যক', 'গোরা', 'দেবদাস', 'শেষের কবিতা', //
  'Война и мир', 'Преступление и наказание', 'Мастер и Маргарита',
  '吾輩は猫である', '羅生門', '雪国', 'كليلة ودمنة', 'ألف ليلة وليلة',
  'महाभारत', 'गोदान', 'Ιλιάδα', 'Οδύσσεια',
];
const _firstNames = [
  'Anna',
  'Boris',
  'Chen',
  'Dara',
  'Elif',
  'Farid',
  'Greta',
  'Hiro',
  'Ines',
  'Jonas',
  'Kavya',
  'Liam',
  'Mina',
  'Nasir',
  'Olga',
  'Pavel',
  'Quinn',
  'Rina',
  'Sven',
  'Tariq',
];
const _lastNames = [
  'Abbott',
  'Bose',
  'Castillo',
  'Dubois',
  'Eriksen',
  'Fontaine',
  'Gupta',
  'Haddad',
  'Ivanov',
  'Jensen',
  'Khan',
  'Lindqvist',
  'Moreau',
  'Nakamura',
  'Okafor',
  'Petrov',
  'Quispe',
  'Rahman',
  'Sato',
  'Tagore',
];

/// Writes [books] books into [db] through the real repository, in one
/// transaction (as an import of a whole collection would batch), with a
/// deterministic spread chosen by [seed].
Future<SeededLibrary> seedLargeLibrary(
  LibraryDatabase db, {
  int books = 5000,
  int seed = 114,
}) async {
  final rng = Random(seed);
  var counter = 0;
  var clock = DateTime.utc(2025, 1, 1);
  final repo = DriftLibraryRepository(
    db,
    idGenerator: () => 'id-${(++counter).toString().padLeft(7, '0')}',
    clock: () => clock = clock.add(const Duration(minutes: 7)),
  );
  String pick(List<String> from) => from[rng.nextInt(from.length)];

  // About 200 authors, so author sort and search by author have real ties.
  final authors = [
    for (var i = 0; i < 200; i++)
      '${pick(_firstNames)} ${pick(_lastNames)}${i < 20 ? '' : ' ${i % 7}'}',
  ];

  String title() {
    final r = rng.nextInt(100);
    if (r < 8) return pick(_nonLatin);
    if (r < 14) return pick(_accented);
    if (r < 17) {
      // Long titles, a few over the length a row can show.
      final words = [
        for (var i = 0; i < 25 + rng.nextInt(30); i++)
          i.isEven ? pick(_adjectives) : pick(_nouns),
      ];
      return words.join(' ');
    }
    return 'The ${pick(_adjectives)} ${pick(_nouns)}'
        '${rng.nextBool() ? ' of ${pick(_nouns)}' : ''}'
        '${rng.nextInt(4) == 0 ? ', Part ${1 + rng.nextInt(9)}' : ''}';
  }

  final folderIds = <String>[];
  late SeededLibrary result;
  await db.transaction(() async {
    // Folders at depths 1 to 4: 30 authors, series below, some deeper.
    final byDepth = <int, List<String>>{1: [], 2: [], 3: [], 4: []};
    for (var i = 0; i < 30; i++) {
      final f = await repo.createFolder(
        title: '${pick(_lastNames)} collection $i',
      );
      byDepth[1]!.add(f.id);
    }
    for (var depth = 2; depth <= 4; depth++) {
      final count = switch (depth) {
        2 => 60,
        3 => 30,
        _ => 12,
      };
      for (var i = 0; i < count; i++) {
        final parents = byDepth[depth - 1]!;
        final f = await repo.createFolder(
          title: 'Series ${pick(_nouns)} $depth.$i',
          parentId: parents[rng.nextInt(parents.length)],
        );
        byDepth[depth]!.add(f.id);
      }
    }
    folderIds.addAll([for (final l in byDepth.values) ...l]);

    final perFolder = <String?, int>{};
    var finished = 0;
    var withProgress = 0;
    for (var i = 0; i < books; i++) {
      // A quarter at the root, the rest spread unevenly over the folders
      // (squaring the draw makes the early folders larger).
      final String? parent;
      if (rng.nextInt(4) == 0) {
        parent = null;
      } else {
        final skew = rng.nextDouble() * rng.nextDouble();
        parent = folderIds[(skew * folderIds.length).floor()];
      }
      final fileCount = rng.nextInt(10) < 6 ? 1 : 2 + rng.nextInt(11);
      final chapterCount = rng.nextInt(5) == 0 ? 1 + rng.nextInt(20) : 0;
      final book = await repo.createBook(
        NewBook(
          title: title(),
          parentId: parent,
          author: rng.nextInt(10) == 0 ? null : authors[rng.nextInt(200)],
          files: [
            for (var f = 0; f < fileCount; f++)
              NewBookFile(
                relativePath: 'b$i/part${f.toString().padLeft(2, '0')}.mp3',
                durationMs: 600000 + rng.nextInt(3000000),
                sizeBytes: 5000000 + rng.nextInt(40000000),
              ),
          ],
          chapters: [
            for (var c = 0; c < chapterCount; c++)
              NewBookChapter(
                title: 'Chapter ${c + 1}',
                startMs: c * 60000,
                endMs: (c + 1) * 60000,
              ),
          ],
        ),
      );
      perFolder[parent] = (perFolder[parent] ?? 0) + 1;
      final p = rng.nextInt(100);
      if (p < 12 || (p >= 12 && p < 35)) {
        final isFinished = p < 12;
        if (isFinished) {
          finished++;
        } else {
          withProgress++;
        }
        await db
            .into(db.progress)
            .insert(
              ProgressCompanion.insert(
                bookId: book.id,
                positionMs: Value(60000 + rng.nextInt(3000000)),
                finished: Value(isFinished),
                lastPlayedAt: Value(
                  DateTime.utc(
                    2026,
                    1,
                    1,
                  ).add(Duration(minutes: rng.nextInt(400000))),
                ),
              ),
            );
      }
    }
    final folderCounts = [
      for (final e in perFolder.entries)
        if (e.key != null) e,
    ]..sort((a, b) => b.value.compareTo(a.value));
    result = SeededLibrary(
      bookCount: books,
      folderIds: folderIds,
      busiestFolderId: folderCounts.first.key!,
      rootBookCount: perFolder[null] ?? 0,
      finishedCount: finished,
      withProgressCount: withProgress,
    );
  });
  return result;
}

/// TEST ONLY: summaries ahead of time over a [SummaryRig], on a device whose
/// charger, network and user are what the test says.
library;

import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

import 'summary_rig.dart';

final class AheadRig {
  AheadRig(this.rig);

  final SummaryRig rig;
  final clock = FakeClock();
  bool mayWork = true;
  bool isUserWaiting = false;

  /// How often it was asked whether the work is allowed.
  int checks = 0;

  /// How often the books were read.
  int looks = 0;
  Object? libraryError;

  /// Called whenever the books were read.
  void Function()? onBooks;
  final List<String> made = [];

  /// Takes the text of the book away while it is summarised.
  void Function()? textGone;

  late final ahead = SummariesAhead(
    service: () async => rig.service,
    heardText: (_) => rig.heard(),
    books: () async {
      looks++;
      if (libraryError case final error?) throw error;
      final books = await startedBooks(rig.world.db);
      onBooks?.call();
      return books;
    },
    mayWork: () async {
      checks++;
      return mayWork;
    },
    isUserWaiting: () => isUserWaiting,
    clock: clock,
    watchText: (_, _, gone) {
      textGone = gone;
      return () => textGone = null;
    },
    onMade: made.add,
  );

  /// The user listens up to [chapters] chapters of the book.
  Future<void> listen(double chapters, {bool finished = false}) async {
    rig.playChapters(chapters);
    final db = rig.world.db;
    await db
        .into(db.progress)
        .insertOnConflictUpdate(
          ProgressCompanion.insert(
            bookId: rig.bookId,
            positionMs: Value(rig.playedMs),
            finished: Value(finished),
            lastPlayedAt: Value(clock.now()),
          ),
        );
  }

  /// The text chapters that have a summary, in order.
  Future<List<int>> get stored async =>
      [for (final s in await rig.store.all(rig.bookId)) ?s.subject.textChapter]
        ..sort();
}

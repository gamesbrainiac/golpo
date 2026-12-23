// Helpers for the paragraph action tests and their BDD steps (add-companion-
// texts task 3.22): the real stores over an in-memory database under a widget
// test. The database lives in the real zone and is read while both clocks
// move, because its streams run on timers that only a pump fires.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import 'follow_harness.dart';

/// A library with the book linked to a text (what the stores need).
Future<LibraryDatabase> linkedLibrary(
  WidgetTester tester, {
  bool wholeBook = false,
}) async {
  // The database lives in the real zone: its queries finish in real time.
  final db = (await tester.runAsync(() async {
    final db = LibraryDatabase(NativeDatabase.memory());
    await _seedLinked(db, wholeBook);
    return db;
  }))!;
  // Not closed: closing waits for the queries its watchers have in flight,
  // which only a pump can finish, and the in-memory database is dropped with
  // the test.
  return db;
}

Future<void> _seedLinked(LibraryDatabase db, bool wholeBook) async {
  await db
      .into(db.items)
      .insert(
        ItemsCompanion.insert(
          id: 'book-1',
          kind: ItemKind.book,
          title: 'The Book',
          addedAt: DateTime.utc(2026, 1, 1),
        ),
      );
  await db
      .into(db.companionTexts)
      .insert(
        CompanionTextsCompanion.insert(
          id: 'text-1',
          bookId: const Value('book-1'),
          format: 'epub',
          title: 'T',
          sourceKind: 'device',
          size: 1,
          sha256: 'x',
          convertedVersion: 1,
          importedAt: DateTime.utc(2026, 1, 1),
          wholeBookEstimate: Value(wholeBook),
        ),
      );
}

/// Unmounts the reader at the end of the test so the database streams are
/// cancelled and their timers fired before the test is checked.
void unmountAtEnd(WidgetTester tester) => addTearDown(() async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 100));
});

/// Lets the real database answer, then the frames that follow.
Future<void> settleWithDb(WidgetTester tester, FollowRig f) async {
  await f.settle(tester);
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await f.settle(tester);
}

/// Awaits a database read while the fake clock and the real one both move:
/// the database's streams run on timers that only a pump fires.
Future<T> driven<T>(WidgetTester tester, Future<T> Function() read) async {
  T? value;
  var done = false;
  unawaited(
    read().then((v) {
      value = v;
      done = true;
    }),
  );
  for (var i = 0; i < 100 && !done; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
  }
  expect(done, isTrue, reason: 'the database read finished');
  return value as T;
}

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_note_dialog.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';

import 'player_ui_harness.dart';

Bookmark? _toTap;

/// What a bookmark scenario noted: the bookmark its next step taps. Reset
/// when the test ends.
Bookmark? get bookmarkToTap => _toTap;
set bookmarkToTap(Bookmark? value) {
  if (_toTap == null) addTearDown(() => _toTap = null);
  _toTap = value;
}

Bookmark? _deleted;

/// The bookmark a scenario deleted, as it was: the step that checks the undo
/// compares with it. Reset when the test ends.
Bookmark? get deletedBookmark => _deleted;
set deletedBookmark(Bookmark? value) {
  if (_deleted == null) addTearDown(() => _deleted = null);
  _deleted = value;
}

/// The bookmark service of the running app.
Future<BookmarkService> bookmarkService(WidgetTester tester) async =>
    appContainer(tester).read(bookmarkServiceProvider.future);

/// The id of the book in the player.
String loadedBookId(WidgetTester tester) =>
    appContainer(tester).read(playbackStateProvider).requireValue.bookId!;

/// Loads the scenario's book and removes the bookmarks it already has: the
/// automatic one that starting playback made (PLY-503) must not count in a
/// scenario about what the list shows.
Future<BookmarkService> loadBookWithoutBookmarks(WidgetTester tester) async {
  await ensureBookLoaded(tester);
  final service = await bookmarkService(tester);
  final id = loadedBookId(tester);
  for (final b in await service.list(id)) {
    await service.delete(b.id);
  }
  return service;
}

/// Adds a bookmark of the book in the player; [auto] makes it automatic.
Future<Bookmark> addBookmark(
  WidgetTester tester,
  BookmarkService service,
  Duration at, {
  String? note,
  bool auto = false,
}) async {
  final id = loadedBookId(tester);
  final added = auto
      ? await service.addAutomatic(id, at.inMilliseconds)
      : await service.add(id, at.inMilliseconds, note: note);
  return added.bookmark;
}

/// Opens the bookmark sheet from the player's Bookmarks control.
Future<void> openBookmarkSheet(WidgetTester tester) async {
  await ensurePlayerOpen(tester);
  await tester.ensureVisible(find.byKey(playerBookmarksKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(playerBookmarksKey));
  await tester.pumpAndSettle();
  expect(find.text('Bookmarks'), findsWidgets);
}

/// Taps the row of [bookmark] in the open sheet and lets the jump finish.
Future<void> tapBookmarkRow(WidgetTester tester, Bookmark bookmark) async {
  await tester.tap(find.byKey(bookmarkRowKey(bookmark.id)));
  await settlePlayer(tester);
  await tester.pumpAndSettle();
}

/// The bookmarks of the book in the player, by position.
Future<List<Bookmark>> storedBookmarks(WidgetTester tester) async {
  final service = await bookmarkService(tester);
  final id = loadedBookId(tester);
  return service.list(id);
}

/// Edits the note of [bookmark] through the open sheet: taps its edit action,
/// types [note] and saves.
Future<void> editNoteInSheet(
  WidgetTester tester,
  Bookmark bookmark,
  String note,
) async {
  await tester.tap(find.byKey(bookmarkEditKey(bookmark.id)));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(bookmarkNoteFieldKey), note);
  await tester.tap(find.byKey(bookmarkNoteSaveKey));
  await tester.pumpAndSettle();
}

/// Taps the delete action of [bookmark] in the open sheet.
Future<void> deleteInSheet(WidgetTester tester, Bookmark bookmark) async {
  await tester.tap(find.byKey(bookmarkDeleteKey(bookmark.id)));
  await tester.pumpAndSettle();
}

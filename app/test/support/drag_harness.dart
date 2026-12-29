import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/organize/move_sheet.dart';
import 'package:golpo/features/library/organize/new_folder_dialog.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/compact_book_row.dart';
import 'package:golpo/features/library/widgets/compact_folder_row.dart';
import 'package:golpo/features/library/widgets/folder_row.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';

import 'library_harness.dart';

/// The tile of the book or folder called [title].
Finder tileFinder(String title) => find.byWidgetPredicate(
  (w) =>
      (w is BookRow && w.title == title) ||
      (w is FolderRow && w.title == title) ||
      (w is CompactBookRow && w.title == title) ||
      (w is CompactFolderRow && w.title == title),
);

/// Adds the comma-separated [names] in this order, not started; a name that
/// ends in a slash is a folder.
Future<void> seedLevel(String names, {String? parentId}) async {
  for (final name in names.split(', ')) {
    if (name.endsWith('/')) {
      final title = name.substring(0, name.length - 1);
      final known = testLibrary.folders[title];
      await testLibrary.addFolder(title, parentId: parentId);
      // The first folder of a name is the one the steps mean.
      if (known != null) testLibrary.folders[title] = known;
    } else {
      await testLibrary.addBook(name, parentId: parentId);
    }
  }
}

/// The titles in the first folder called [name], wherever it is.
Future<List<String>> titlesInFolder(String name) async {
  final repo = testLibrary.repository;
  final hits = await repo.searchLibrary(name);
  final folder = hits.firstWhere((h) => h.item.title == name).item;
  return [for (final i in await repo.listChildren(folder.id)) i.title];
}

/// The middle of the cover of [title].
Offset middleOf(WidgetTester tester, String title) {
  final tile = tester.getRect(tileFinder(title));
  return tile.topCenter + Offset(0, tile.width / 2);
}

/// The middle of the gap to the left of the tile of [title].
Offset gapBefore(WidgetTester tester, String title) =>
    middleOf(tester, title) -
    Offset(tester.getSize(tileFinder(title)).width / 2 + 10, 0);

/// The middle of the gap to its right.
Offset gapAfter(WidgetTester tester, String title) =>
    middleOf(tester, title) +
    Offset(tester.getSize(tileFinder(title)).width / 2 + 10, 0);

TestGesture? _finger;
Offset _at = Offset.zero;

/// Puts a finger on the cover of [title] and holds it until the tile lifts.
Future<void> liftTile(WidgetTester tester, String title) async {
  _at = middleOf(tester, title);
  _finger = await tester.startGesture(_at);
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
}

/// Moves the finger of [liftTile] to [to] in steps, as a finger does.
Future<void> moveFinger(WidgetTester tester, Offset to) async {
  final from = _at;
  for (var i = 1; i <= 8; i++) {
    await _finger!.moveTo(Offset.lerp(from, to, i / 8)!);
    await tester.pump(const Duration(milliseconds: 20));
  }
  _at = to;
}

/// Lifts the finger off.
Future<void> letGo(WidgetTester tester) async {
  await _finger!.up();
  _finger = null;
  await tester.pumpAndSettle();
}

/// Holds [from] and drops it on the middle of [to].
Future<void> dragOntoMiddle(WidgetTester tester, String from, String to) async {
  await liftTile(tester, from);
  await moveFinger(tester, middleOf(tester, to));
  await letGo(tester);
}

/// Drags [from] by its handle to [to], without holding first.
Future<void> dragByHandle(WidgetTester tester, String from, Offset to) async {
  final handle = find.descendant(
    of: find.ancestor(
      of: tileFinder(from),
      matching: find.byType(RowWithActions),
    ),
    matching: find.byKey(rowDragHandleKey),
  );
  _at = tester.getCenter(handle);
  _finger = await tester.startGesture(_at);
  await tester.pump(const Duration(milliseconds: 20));
  await moveFinger(tester, to);
  await letGo(tester);
}

/// Opens "Move to" from the menu of the tile of [title].
Future<void> openMoveSheet(WidgetTester tester, String title) async {
  await tester.tap(find.byTooltip('Actions for $title'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(rowMoveToKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(rowMoveToKey));
  await tester.pumpAndSettle();
}

/// Chooses "New folder" in the open list of folders and enters [name].
Future<void> nameNewFolder(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(moveNewFolderKey));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(newFolderNameKey), name);
  await tester.tap(find.byKey(newFolderCreateKey));
  await tester.pumpAndSettle();
}

/// What the app told a screen reader since [listenToAnnouncements].
List<String> announcements = [];

void listenToAnnouncements(WidgetTester tester) {
  announcements = [];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockDecodedMessageHandler<dynamic>(
    SystemChannels.accessibility,
    (message) async {
      final data = (message as Map?)?['data'] as Map?;
      if (data?['message'] case final String text) announcements.add(text);
    },
  );
  addTearDown(
    () => messenger.setMockDecodedMessageHandler<dynamic>(
      SystemChannels.accessibility,
      null,
    ),
  );
}

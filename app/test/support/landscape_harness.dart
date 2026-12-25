import 'dart:async';

import 'package:flutter/widgets.dart'
    show Key, Scrollable, ScrollableState, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_duplicate_dialog.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo/features/library/library_list.dart';
import 'package:golpo/shell/golpo_navigation_rail.dart';
import 'package:golpo_core/golpo_core.dart';

import 'device_fixtures.dart';
import 'import_harness.dart';
import 'shell_harness.dart';

/// The window shapes the Library is checked at (task 3.19 of add-library).
const landscapeSizes = <(String, Size)>[
  ('tablet landscape 1280x800', Size(1280, 800)),
  ('tablet portrait 800x1280', Size(800, 1280)),
  ('landscape 800x360', Size(800, 360)),
  ('landscape 640x320', Size(640, 320)),
  ('phone portrait 360x640', Size(360, 640)),
];

/// The two short landscape windows the dialogs must scroll in.
const shortLandscapeSizes = <(String, Size)>[
  ('landscape 800x360', Size(800, 360)),
  ('landscape 640x320', Size(640, 320)),
];

/// Puts a plain window of [size] (no cutout) and [scale] text on the test
/// view; safe before or after the app is pumped.
void setWindow(WidgetTester tester, Size size, {double scale = 1}) {
  device
    ..model = phone
    ..sizeOverride = size
    ..landscape = size.width > size.height
    ..cutout = false
    ..textScale = scale;
  applyDevice(tester);
}

/// Puts the on-screen keyboard over the lower [fraction] of the window.
void showKeyboard(WidgetTester tester, {double fraction = 0.5}) {
  tester.view.viewInsets = FakeViewPadding(
    bottom: tester.view.physicalSize.height * fraction,
  );
}

/// Expects the control [key] to be reachable by scrolling, then fully on
/// screen above the keyboard, hit-testable and at least 44 points in both
/// directions.
Future<void> expectReachable(
  WidgetTester tester,
  Key key, {
  required String reason,
  double keyboard = 0,
}) async {
  final finder = find.byKey(key);
  expect(finder, findsOneWidget, reason: '$reason $key');
  await tester.ensureVisible(finder);
  await tester.pump();
  final rect = tester.getRect(finder);
  final window = tester.view.physicalSize;
  expect(rect.left, greaterThanOrEqualTo(-0.5), reason: '$reason $key');
  expect(rect.right, lessThanOrEqualTo(window.width + 0.5), reason: reason);
  expect(rect.top, greaterThanOrEqualTo(-0.5), reason: '$reason $key');
  expect(
    rect.bottom,
    lessThanOrEqualTo(window.height - keyboard + 0.5),
    reason: '$reason $key above the keyboard',
  );
  expect(finder.hitTestable(), findsOneWidget, reason: '$reason $key');
  expect(rect.height, greaterThanOrEqualTo(43.5), reason: '$reason $key');
  expect(rect.width, greaterThanOrEqualTo(43.5), reason: '$reason $key');
}

/// The running duplicate dialog's state.
class DuplicateRun {
  DuplicateRun(this.tester, this.importer);

  final WidgetTester tester;
  final HeldImporter importer;
}

/// Starts an import that finds a duplicate with long titles, so the dialog is
/// open (the way `import_dialogs_test.dart` does it) at the current window.
Future<DuplicateRun> openDuplicateDialog(WidgetTester tester) async {
  const names = ['one.mp3', 'two.mp3', 'three.mp3', 'four.mp3'];
  final rig = ImportTestRig();
  rig.picker.nextFiles = [for (final n in names) ('untagged.mp3', n)];
  final importer = HeldImporter();
  final lifecycle = FakeLifecycleSource();
  await pumpGolpoApp(
    tester,
    storagePath: rig.storage.path,
    overrides: [...rig.overrides, importer.asOverride, lifecycle.asOverride],
  );
  await tester.tap(find.byKey(importAddButtonKey));
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  importer.advance(total: 4, completed: 1, name: names[1]);
  await tester.pump();
  unawaited(
    importer.duplicate(
      DuplicateInfo(
        existing: LibraryBook(
          id: 'b-existing',
          parentId: null,
          sortOrder: 0,
          title: "The Hitchhiker's Guide to the Galaxy, Complete Edition",
          addedAt: DateTime(2026),
        ),
        incomingFileNames: const ['a.mp3', 'b.mp3'],
        incomingTitle: "The Hitchhiker's Guide to the Galaxy (2021 remaster)",
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  expect(find.byKey(duplicateDialogKey), findsOneWidget);
  return DuplicateRun(tester, importer);
}

/// Every control of the duplicate dialog.
const duplicateControls = [
  duplicateApplyAllKey,
  duplicateSkipKey,
  duplicateKeepBothKey,
  duplicateReplaceKey,
  duplicateCancelKey,
];

/// Opens the "Add books" choice (Files or Folder) at the current window.
Future<void> pumpAddChoice(WidgetTester tester) async {
  final rig = ImportTestRig(folderSupported: true);
  await pumpGolpoApp(
    tester,
    storagePath: rig.storage.path,
    overrides: rig.overrides,
  );
  await tester.tap(find.byKey(importAddButtonKey));
  await tester.pumpAndSettle();
  expect(find.byKey(importChooseFilesKey), findsOneWidget);
}

/// What the "rotate the library" scenario recorded before the rotation.
double? scrollBeforeRotation;

/// The vertical scroll offset of the library or folder list on screen.
double visibleListScrollOffset(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byWidgetPredicate(
              (w) => w.key == libraryListKey || w.key == libraryFolderListKey,
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position
    .pixels;

/// Whether the navigation rail (and not the bottom bar) shows.
bool get railShows => find.byType(GolpoNavigationRail).evaluate().isNotEmpty;

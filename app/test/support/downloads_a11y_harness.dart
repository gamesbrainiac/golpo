// What the Downloads accessibility steps and a11y_test.dart share (task
// SRD-323 of add-search-and-downloads): the semantics node a screen reader
// reads for a row, what it says, the control nodes of a row, and the checks
// of targets and clipping.
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_row_keys.dart';

import 'downloads_harness.dart';
import 'player_ui_harness.dart';

/// The one node a screen reader reads for the info block of the row of
/// [title] (its label starts with the title and a comma).
SemanticsNode rowInfoNode(WidgetTester tester, String title) => tester
    .getSemantics(find.bySemanticsLabel(RegExp('^${RegExp.escape(title)}, ')));

/// What a screen reader says for [node]: its label, then its value.
String spokenWithValue(SemanticsNode node) {
  final data = node.getSemanticsData();
  return data.value.isEmpty ? data.label : '${data.label}, ${data.value}';
}

/// The controls of the entry [id] (every `download-<action>:<id>` key but
/// the row and its bar), in the order they are drawn.
Finder controlsOf(String id) => find.byWidgetPredicate((w) {
  final key = w.key;
  if (key is! ValueKey<String>) return false;
  final v = key.value;
  return v.startsWith('download-') &&
      v.endsWith(':$id') &&
      !v.startsWith('download-row:') &&
      !v.startsWith('download-progress:');
});

/// The semantics nodes of the controls of [id].
List<SemanticsNode> controlNodesOf(WidgetTester tester, String id) => [
  for (final e in controlsOf(id).evaluate())
    tester.getSemantics(find.byElementPredicate((x) => x == e)),
];

/// Turns the screen reader on and opens the tab.
Future<void> screenReaderOnDownloads(WidgetTester tester) async {
  ensureScreenReader(tester);
  await openDownloadsTab(tester);
  // Seeded rows arrive with the first stream event.
  await tester.pump();
  await tester.pump();
}

/// Fails when the last frame overflowed or a control of [id] cannot be hit
/// or is smaller than [min] points.
Future<void> expectControlsReachable(
  WidgetTester tester,
  String id, {
  double min = 44,
}) async {
  expect(tester.takeException(), isNull, reason: 'the frame overflowed');
  // The list builds rows as they scroll in: from the top, down to the row.
  tester
      .state<ScrollableState>(find.byType(Scrollable).first)
      .position
      .jumpTo(0);
  await tester.pump();
  await tester.scrollUntilVisible(
    find.byKey(downloadRowKey(id)),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  final controls = controlsOf(id);
  for (final e in controls.evaluate()) {
    final f = find.byElementPredicate((x) => x == e);
    await tester.ensureVisible(f);
    await tester.pump();
    expect(
      isReachable(tester, f),
      isTrue,
      reason: '${e.widget.key} is on screen and nothing covers it',
    );
    final size = tester.getSize(f);
    expect(size.width, greaterThanOrEqualTo(min), reason: '${e.widget.key}');
    expect(size.height, greaterThanOrEqualTo(min), reason: '${e.widget.key}');
  }
  expect(tester.takeException(), isNull, reason: 'scrolling overflowed');
}

/// Whether a touch at the middle of [finder] reaches it (it is on screen,
/// not clipped by a scroll view and not covered).
bool isReachable(WidgetTester tester, Finder finder) {
  final hit = tester.hitTestOnBinding(tester.getCenter(finder));
  final target = tester.renderObject(finder);
  return hit.path.any((x) => x.target == target);
}

/// The key of the pause control of [id] (re-exported for the steps).
Key pauseKey(String id) => downloadControlKey(id, 'pause');

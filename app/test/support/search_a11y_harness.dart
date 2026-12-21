// Helpers for the Search tab's accessibility steps and the a11y test (task
// 1.13 of add-search-and-downloads): the semantics a screen reader walks, the
// polite announcements the platform channel received, the focus before an
// arrival, and the narrow 200% phone.
import 'dart:ui' show Size, Tristate;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_filters.dart';
import 'package:material_ui/material_ui.dart';

import 'device_fixtures.dart';
import 'player_ui_harness.dart';

/// What the Search accessibility steps remember between steps.
class SearchA11y {
  /// The announcements the platform received: message and whether polite.
  final said = <(String, bool)>[];
  FocusNode? focusBefore;

  /// The nodes of the actions of the entry a screen reader focused.
  List<SemanticsNode> actionNodes = const [];
}

SearchA11y? _a11y;

SearchA11y get searchA11y {
  if (_a11y == null) {
    _a11y = SearchA11y();
    addTearDown(() => _a11y = null);
  }
  return _a11y!;
}

/// Starts recording announcements (polite ones have no assertiveness key).
void recordAnnouncements(WidgetTester tester) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockDecodedMessageHandler<dynamic>(
    SystemChannels.accessibility,
    (message) async {
      final map = message as Map<Object?, Object?>;
      if (map['type'] == 'announce') {
        final data = map['data']! as Map<Object?, Object?>;
        searchA11y.said.add((
          data['message']! as String,
          !data.containsKey('assertiveness'),
        ));
      }
      return null;
    },
  );
  addTearDown(
    () => messenger.setMockDecodedMessageHandler<dynamic>(
      SystemChannels.accessibility,
      null,
    ),
  );
}

/// The narrow phone of the spec: 320 points wide at [textScale] percent.
void useNarrowPhone(
  WidgetTester tester, {
  double textScale = 2,
  double height = 640,
}) => useDevice(tester, phone, textScale: textScale, size: Size(320, height));

/// The node a screen reader focuses on the widget [finder] finds.
SemanticsNode focusOn(WidgetTester tester, Finder finder) {
  ensureScreenReader(tester);
  final node = tester.getSemantics(finder);
  playerScenario.focusedNode = node;
  return node;
}

/// The keyboard's height on the narrow phone.
const double testKeyboardHeight = 260;

/// Raises an on-screen keyboard over the bottom of the window.
Future<void> showKeyboard(WidgetTester tester) async {
  tester.view.viewInsets = const FakeViewPadding(bottom: testKeyboardHeight);
  await tester.pumpAndSettle();
}

/// Lines a [Text] finder's paragraph is laid out in.
int linesOf(WidgetTester tester, Finder text) {
  final paragraph = tester.renderObject<RenderParagraph>(text);
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(
      baseOffset: 0,
      extentOffset: paragraph.text.toPlainText().length,
    ),
  );
  return {for (final b in boxes) b.top.round()}.length;
}

/// Expects the rectangles [rects] to be stacked without overlapping.
void expectNoOverlap(List<Rect> rects, String reason) {
  for (var i = 0; i < rects.length; i++) {
    for (var j = i + 1; j < rects.length; j++) {
      final overlap = rects[i].intersect(rects[j]);
      expect(
        overlap.width > 0.5 && overlap.height > 0.5,
        isFalse,
        reason: '$reason: ${rects[i]} overlaps ${rects[j]}',
      );
    }
  }
}

/// The ids of the chips on screen, in order.
List<Finder> chipFinders() => [
  for (final e
      in find
          .descendant(
            of: find.byKey(searchChipRowKey),
            matching: find.byType(ChoiceChip),
          )
          .evaluate())
    find.byElementPredicate((x) => x == e),
];

/// The semantics nodes of the headings a screen reader would visit.
List<String> headingLabels(WidgetTester tester) => [
  for (final node in tester.semantics.simulatedAccessibilityTraversal())
    if (node.getSemanticsData().flagsCollection.isHeader == true) node.label,
];

/// Whether [node] says it is selected.
bool isSelectedNode(SemanticsNode node) =>
    node.getSemanticsData().flagsCollection.isSelected == Tristate.isTrue;

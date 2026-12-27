import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/shift/shift_suggestion.dart';

/// Usage: the sentence is read before two buttons that name their action, each at least {44} points in size
Future<void>
theSentenceIsReadBeforeTwoButtonsThatNameTheirActionEachAtLeastPointsInSize(
  WidgetTester tester,
  num points,
) async {
  final handle = tester.ensureSemantics();
  await tester.pump();
  expect(tester.takeException(), isNull);
  final read = <String>[];
  void walk(SemanticsNode n) {
    read.add(n.getSemanticsData().label);
    n
        .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)
        .forEach(walk);
  }

  walk(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  final start = read.indexOf(
    'From audio chapter 6 on, the text seems to be one chapter off.',
  );
  expect(start, isNonNegative);
  expect(read.sublist(start + 1, start + 3), [
    'Move it by one chapter, from audio chapter 6 on',
    'Leave it, the chapter matches are right',
  ]);
  for (final key in [shiftApplyKey, shiftDismissKey]) {
    final size = tester.getSize(find.byKey(key));
    expect(size.height, greaterThanOrEqualTo(points));
    expect(size.width, greaterThanOrEqualTo(points));
  }
  handle.dispose();
}

// The scroll box under the shared screen scaffold (task 7.18 of
// bootstrap-foundation): a window tall enough leaves its child alone, a
// shorter one scrolls the child, and a lazy list inside keeps a bounded
// height.
@Timeout(Duration(seconds: 30))
library;

import 'dart:ui' show SemanticsAction, SemanticsActionEvent;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/shell/short_window_scroll.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(double height, {int rows = 100}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 300,
      height: height,
      child: ShortWindowScroll(
        minHeight: 200,
        child: Column(
          children: [
            const SizedBox(
              height: 100,
              child: Text('Header', key: ValueKey('header')),
            ),
            Expanded(
              child: ListView.builder(
                key: const ValueKey('list'),
                itemCount: rows,
                itemBuilder: (context, i) =>
                    SizedBox(height: 40, child: Text('Row $i')),
              ),
            ),
          ],
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('a tall enough window gets the child as it is', (tester) async {
    await tester.pumpWidget(_app(400));
    expect(tester.getSize(find.byType(Column)).height, 400);
    expect(tester.takeException(), isNull);
    await tester.drag(
      find.byKey(const ValueKey('header')),
      const Offset(0, -80),
    );
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(const ValueKey('header'))).dy, 0);
  });

  testWidgets('a short window scrolls the child, the list stays lazy', (
    tester,
  ) async {
    await tester.pumpWidget(_app(120));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(Column)).height, 200);
    // The list got a bounded height, so it builds a few rows, not all.
    expect(find.textContaining('Row '), findsAtLeastNWidgets(1));
    expect(find.textContaining('Row 99'), findsNothing);

    expect(tester.getTopLeft(find.byKey(const ValueKey('header'))).dy, 0);
    await tester.drag(
      find.byKey(const ValueKey('header')),
      const Offset(0, -60),
    );
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(const ValueKey('header'))).dy, -60);
    // It stops at the end of the child.
    await tester.dragFrom(const Offset(10, 10), const Offset(0, -300));
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(const ValueKey('header'))).dy, -80);
  });

  testWidgets('the accessibility scroll actions move the child', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(120));
    final node = tester.getSemantics(find.byType(ShortWindowScroll));
    expect(node.getSemanticsData().hasAction(SemanticsAction.scrollUp), isTrue);
    expect(
      node.getSemanticsData().hasAction(SemanticsAction.scrollDown),
      isFalse,
    );
    tester.binding.performSemanticsAction(
      SemanticsActionEvent(
        type: SemanticsAction.scrollUp,
        nodeId: node.id,
        viewId: tester.view.viewId,
      ),
    );
    await tester.pump();
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('header'))).dy,
      lessThan(0),
    );
    handle.dispose();
  });
}

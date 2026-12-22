import 'package:flutter/widgets.dart' show Text;
import 'package:flutter_test/flutter_test.dart';

/// Usage: all content reflows without clipping
///
/// No overflow was reported, and every text on screen lies inside the
/// window's width (it wrapped instead of running off the edge).
Future<void> allContentReflowsWithoutClipping(WidgetTester tester) async {
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
  for (final e in find.byType(Text).evaluate()) {
    final r = tester.getRect(find.byElementPredicate((x) => x == e));
    expect(r.left, greaterThanOrEqualTo(-0.5), reason: '${e.widget}');
    expect(r.right, lessThanOrEqualTo(width + 0.5), reason: '${e.widget}');
  }
}

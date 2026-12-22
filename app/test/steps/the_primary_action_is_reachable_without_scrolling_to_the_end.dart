import 'package:flutter/widgets.dart' show ScrollableState, Scrollable;
import 'package:flutter_test/flutter_test.dart';

/// Usage: the primary action {'Use 1 credit'} is reachable without scrolling to the end
///
/// The action is on screen, fully inside the window, while the long
/// description is still unread: the scroll view is not at its end.
Future<void> thePrimaryActionIsReachableWithoutScrollingToTheEnd(
  WidgetTester tester,
  String param1,
) async {
  await tester.pumpAndSettle();
  final action = find.text(param1);
  expect(action, findsOneWidget);
  final view = tester.view.physicalSize / tester.view.devicePixelRatio;
  final r = tester.getRect(action);
  expect(r.top, greaterThanOrEqualTo(0));
  expect(r.bottom, lessThanOrEqualTo(view.height));
  final position = tester
      .state<ScrollableState>(find.byType(Scrollable).first)
      .position;
  expect(position.pixels, lessThan(position.maxScrollExtent - 100));
}

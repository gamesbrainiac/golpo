import 'package:flutter_test/flutter_test.dart';

/// Usage: the user swipes down
Future<void> theUserSwipesDown(WidgetTester tester) async {
  // From the top of the screen, beside the close control.
  final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
  await tester.flingFrom(Offset(width / 2, 60), const Offset(0, 300), 1000);
  await tester.pumpAndSettle();
}

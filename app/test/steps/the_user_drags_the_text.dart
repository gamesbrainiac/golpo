import 'package:flutter_test/flutter_test.dart';

import '../support/follow_harness.dart';

/// Usage: the user drags the text
///
/// A short finger drag: the estimated paragraph stays in view.
Future<void> theUserDragsTheText(WidgetTester tester) async {
  final f = followScenario;
  f.marked = f.controller.location;
  await f.userDrag(tester, dy: -60);
}

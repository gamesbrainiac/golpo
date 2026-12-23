import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';

import '../support/player_text_layout_harness.dart';

/// Usage: a 12-inch tablet
///
/// A 1366 by 1024 window held on its side (the widest a tablet gets) with the
/// player open on Cover over a linked four-chapter text.
Future<void> a12inchTablet(WidgetTester tester) async {
  setWindow(tester, const Size(1366, 1024));
  await openPlayerOnLongText(tester);
}

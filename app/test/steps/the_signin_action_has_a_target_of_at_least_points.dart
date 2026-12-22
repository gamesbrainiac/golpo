import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';

import '../support/player_ui_harness.dart';

/// Usage: the sign-in action has a target of at least {44} points
Future<void> theSigninActionHasATargetOfAtLeastPoints(
  WidgetTester tester,
  num param1,
) async {
  final size = tester.getSize(find.byKey(pluginBookPrimaryKey));
  expect(size.width, greaterThanOrEqualTo(param1));
  expect(size.height, greaterThanOrEqualTo(param1));
  releaseScreenReader();
}

import 'package:flutter/widgets.dart' show FocusManager;
import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';
import '../support/search_a11y_harness.dart';

/// Usage: focus does not move
Future<void> focusDoesNotMove(WidgetTester tester) async {
  final before = searchA11y.focusBefore;
  if (before == null) throw UnimplementedError('focus does not move');
  expect(FocusManager.instance.primaryFocus, same(before));
  releaseScreenReader();
}

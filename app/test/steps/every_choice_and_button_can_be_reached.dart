import 'package:flutter/widgets.dart' show MediaQuery;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/copies/copy_choice.dart';

import '../support/player_ui_harness.dart';

/// Usage: every choice and button can be reached
Future<void> everyChoiceAndButtonCanBeReached(WidgetTester tester) async {
  ensureScreenReader(tester);
  final screen = MediaQuery.sizeOf(tester.element(find.byKey(copyChoiceKey)));
  expect(screen.width, 320);
  for (final key in [
    copyChoiceOptionKey(0),
    copyChoiceOptionKey(1),
    copyChoiceKeepAllKey,
    copyChoiceCancelKey,
    copyChoiceConfirmKey,
  ]) {
    final target = find.byKey(key);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    final box = tester.getRect(target);
    expect(box.left, greaterThanOrEqualTo(0), reason: '$key');
    expect(box.right, lessThanOrEqualTo(screen.width), reason: '$key');
    expect(target.hitTestable(), findsOneWidget, reason: '$key');
    expect(box.height, greaterThanOrEqualTo(48), reason: '$key');
    expect(tester.getSemantics(target).label, isNotEmpty, reason: '$key');
  }
  expect(tester.takeException(), isNull);
  releaseScreenReader();
}

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: a screen reader user presses the button {'Refresh results'}
///
/// The button is named by its tooltip.
Future<void> aScreenReaderUserPressesTheButton(
  WidgetTester tester,
  String param1,
) async {
  final handle = tester.ensureSemantics();
  await tester.pumpAndSettle();
  final node = tester.getSemantics(find.byTooltip(param1));
  final data = node.getSemanticsData();
  expect(data.tooltip, param1);
  expect(data.flagsCollection.isButton, isTrue);
  expect(data.hasAction(SemanticsAction.tap), isTrue);
  expect(node.rect.width, greaterThanOrEqualTo(44));
  expect(node.rect.height, greaterThanOrEqualTo(44));
  tester.platformDispatcher.onSemanticsActionEvent!(
    SemanticsActionEvent(
      type: SemanticsAction.tap,
      viewId: tester.view.viewId,
      nodeId: node.id,
    ),
  );
  await settleSearch(tester);
  handle.dispose();
}

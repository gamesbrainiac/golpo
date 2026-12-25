import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/queue_sheet.dart';
import 'package:golpo_core/golpo_core.dart' show GolpoSizes;

import '../support/player_ui_harness.dart';

/// Usage: {'Move up'} and {'Move down'} are available
///
/// Both are explicit, labelled, enabled menu entries of at least 48 points,
/// and the row offers them as screen reader actions too.
Future<void> andAreAvailable(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  for (final (key, text) in [
    (queueMoveUpKey, param1),
    (queueMoveDownKey, param2),
  ]) {
    expect(find.text(text), findsOneWidget);
    final node = nodeOf(tester, key).getSemanticsData();
    expect(node.label, startsWith(text));
    expect(node.flagsCollection.isEnabled, isNot(Tristate.isFalse));
    final size = tester.getSize(find.byKey(key));
    expect(size.height, greaterThanOrEqualTo(GolpoSizes.minTapTarget));
  }
  final row = nodeOf(tester, queueRowKey(playerScenario.queueIds[1]));
  final actions = row.getSemanticsData().customSemanticsActionIds;
  final labels = [
    for (final id in actions!) CustomSemanticsAction.getAction(id)!.label,
  ];
  expect(labels, containsAll([param1, param2]));
  releaseScreenReader();
}

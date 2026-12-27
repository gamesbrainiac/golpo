import 'dart:ui' show SemanticsAction;

import 'package:flutter/painting.dart' show Alignment;
import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: {'Install LibriVox'} is a button with a target of at least {48} points
Future<void> isAButtonWithATargetOfAtLeastPoints(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  final node = find.semantics.byLabel(param1);
  await tester.ensureVisible(
    find.bySemanticsLabel(param1).hitTestable(at: Alignment.topLeft).first,
  );
  await tester.pumpAndSettle();
  expect(node, findsOne);
  final data = node.evaluate().single.getSemanticsData();
  expect(data.flagsCollection.isButton, isTrue);
  expect(data.hasAction(SemanticsAction.tap), isTrue);
  final size = data.rect.size;
  expect(size.width, greaterThanOrEqualTo(param2));
  expect(size.height, greaterThanOrEqualTo(param2));
  releaseScreenReader();
}

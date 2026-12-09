import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:material_ui/material_ui.dart';

import '../support/shell_harness.dart';

/// Usage: each destination is announced with its name, its role and whether it is selected
Future<void> eachDestinationIsAnnouncedWithItsNameItsRoleAndWhetherItIsSelected(
  WidgetTester tester,
) async {
  try {
    _expectAnnounced(tester);
  } finally {
    screenReaderHandle?.dispose();
    screenReaderHandle = null;
  }
}

void _expectAnnounced(WidgetTester tester) {
  final group = tester.getSemantics(
    find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'Main navigation',
    ),
  );
  expect(group.getSemanticsData().role, SemanticsRole.tabBar);

  // The first destination is the one the app is running on.
  for (final (i, d) in primaryDestinations.indexed) {
    final node = tester.getSemantics(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == d.label,
      ),
    );
    final data = node.getSemanticsData();
    expect(data.label, d.label);
    expect(data.role, SemanticsRole.tab);
    expect(data.flagsCollection.isButton, isTrue);
    expect(
      data.flagsCollection.isSelected,
      i == 0 ? Tristate.isTrue : Tristate.isFalse,
      reason: '${d.label} selected state',
    );
  }
}

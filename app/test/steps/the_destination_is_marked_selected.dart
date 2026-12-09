import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the {'Search'} destination is marked selected
Future<void> theDestinationIsMarkedSelected(
  WidgetTester tester,
  String destination,
) async {
  final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
  final index = primaryDestinations.indexWhere((d) => d.label == destination);
  expect(bar.selectedIndex, index);
}

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

/// Usage: the user leaves the book screen
Future<void> theUserLeavesTheBookScreen(WidgetTester tester) async {
  // Back to the Search tab: the book screen is gone and its controller with
  // it; the queue keeps the download.
  GoRouter.of(tester.element(find.byType(Scaffold).first)).go(AppRoutes.search);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

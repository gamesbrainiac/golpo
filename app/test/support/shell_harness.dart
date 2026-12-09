import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/golpo_navigation_bar.dart';
import 'package:golpo/shell/placeholder_screen.dart';

/// The semantics handle held open while a scenario plays a screen reader user.
SemanticsHandle? screenReaderHandle;

/// Pumps the real app root, starting at [location], and waits for it to settle.
Future<void> pumpGolpoApp(
  WidgetTester tester, {
  String location = AppRoutes.library,
}) async {
  await tester.pumpWidget(
    ProviderScope(child: GolpoApp(initialLocation: location)),
  );
  await tester.pumpAndSettle();
}

/// The route path of the primary destination labelled [label].
String pathForDestination(String label) =>
    primaryDestinations.firstWhere((d) => d.label == label).path;

/// The heading of the on-screen tab screen titled [title].
Finder screenHeading(String title) => find.descendant(
  of: find.byType(PlaceholderScreen),
  matching: find.text(title),
);

/// The navigation bar destination labelled [label].
Finder destinationLabel(String label) => find.descendant(
  of: find.byType(GolpoNavigationBar),
  matching: find.text(label),
);

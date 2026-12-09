import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/library/library_screen.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/golpo_navigation_bar.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'device_fixtures.dart';

/// The semantics handle held open while a scenario plays a screen reader user.
SemanticsHandle? screenReaderHandle;

/// Pumps the real app root, starting at [location], and waits for it to settle.
Future<void> pumpGolpoApp(
  WidgetTester tester, {
  String location = AppRoutes.library,
}) async {
  recordedLibraryOffset = null;
  systemPops = [];
  applyDevice(tester);
  _recordSystemNavigatorPops(tester);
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

/// The destination labelled [label] in whichever of the bar or the rail is
/// shown.
Finder navDestination(String label) => find.byKey(navItemKey(label));

/// The `SystemNavigator.pop` calls (the app being left) seen since the app
/// was last pumped.
List<MethodCall> systemPops = [];

void _recordSystemNavigatorPops(WidgetTester tester) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'SystemNavigator.pop') systemPops.add(call);
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
}

/// Gives the Library tab [rows] placeholder rows so it can scroll.
Future<void> showLibraryRows(WidgetTester tester, int rows) async {
  ProviderScope.containerOf(tester.element(find.byType(GolpoApp)))
      .read(debugLibraryRowCountProvider.notifier)
      .setCount(rows);
  await tester.pumpAndSettle();
}

/// The Library list's scroll offset.
double libraryScrollOffset(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(
        of: find.byKey(libraryListKey),
        matching: find.byType(Scrollable),
      ),
    )
    .position
    .pixels;

/// The Library scroll offset recorded by the scroll step.
double? recordedLibraryOffset;

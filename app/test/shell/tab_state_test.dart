import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_screen.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:material_ui/material_ui.dart';

import '../support/shell_harness.dart';

const _pushedKey = ValueKey('pushed-route');

/// Pushes a route onto the branch navigator that holds the Downloads tab.
Future<void> _pushInDownloads(WidgetTester tester) async {
  Navigator.of(tester.element(find.byType(DownloadsScreen))).push(
    MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('Pushed', key: _pushedKey)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(destinationLabel(label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a pushed route survives a tab switch', (tester) async {
    await pumpGolpoApp(tester, location: AppRoutes.downloads);
    await _pushInDownloads(tester);
    expect(find.byKey(_pushedKey), findsOneWidget);

    await _tap(tester, 'Search');
    expect(find.byKey(_pushedKey), findsNothing);
    await _tap(tester, 'Downloads');

    expect(find.byKey(_pushedKey), findsOneWidget);
  });

  testWidgets('system back pops inside the branch before switching tabs', (
    tester,
  ) async {
    await pumpGolpoApp(tester, location: AppRoutes.downloads);
    await _pushInDownloads(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(_pushedKey), findsNothing);
    expect(screenHeading('Downloads'), findsOneWidget);
    expect(systemPops, isEmpty);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(screenHeading('Library'), findsOneWidget);
    expect(systemPops, isEmpty);
  });

  testWidgets('system back on the Library root leaves the app', (tester) async {
    await pumpGolpoApp(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(systemPops, hasLength(1));
  });

  testWidgets('tapping the selected destination returns to its root', (
    tester,
  ) async {
    await pumpGolpoApp(tester, location: AppRoutes.downloads);
    await _pushInDownloads(tester);

    await _tap(tester, 'Downloads');

    expect(find.byKey(_pushedKey), findsNothing);
    expect(screenHeading('Downloads'), findsOneWidget);
  });
}

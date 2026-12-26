import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/shell/destinations.dart';

import '../support/shell_harness.dart';

void main() {
  // The scene delegate keeps the Live Activity's address from Flutter. This is
  // the net below it, for a cold start where that is not possible.
  testWidgets("the Live Activity's address lands on Downloads", (tester) async {
    await pumpGolpoApp(tester, location: AppRoutes.settings);
    expect(screenHeading('Settings'), findsOneWidget);

    await tester.binding.handlePushRoute('golpo-activity://downloads');
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(screenHeading('Downloads'), findsOneWidget);
  });

  testWidgets('other routes are not redirected', (tester) async {
    await pumpGolpoApp(tester);
    final context = tester.element(screenHeading('Library'));
    GoRouter.of(context).go(AppRoutes.search);
    await tester.pumpAndSettle();
    expect(screenHeading('Search'), findsOneWidget);
  });
}

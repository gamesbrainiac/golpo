// A page inside a tab has a solid background, so the page underneath never
// shows through while one slides over the other (owner's report from an
// iPhone, 2026-12-28).
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/player/playback_settings_screen.dart';
import 'package:golpo/shell/app_router.dart';
import 'package:golpo/shell/sub_page_route.dart';
import 'package:material_ui/material_ui.dart';

import '../support/page_slide_checks.dart';
import '../support/shell_harness.dart';

final _iphone = TargetPlatformVariant.only(TargetPlatform.iOS);

/// Every route below the first page of a tab.
Iterable<RouteBase> _subRoutes(GoRouter router) sync* {
  Iterable<RouteBase> below(RouteBase route) sync* {
    for (final child in route.routes) {
      yield child;
      yield* below(child);
    }
  }

  final shell = router.configuration.routes
      .whereType<StatefulShellRoute>()
      .single;
  for (final branch in shell.branches) {
    yield* below(branch.routes.single);
  }
}

void main() {
  test('every page inside a tab is a SubPageRoute', () {
    final router = buildRouter();
    addTearDown(router.dispose);
    final routes = _subRoutes(router).toList();
    expect(routes, hasLength(greaterThan(10)));
    expect(
      [
        for (final route in routes)
          if (route is! SubPageRoute) (route as GoRoute).path,
      ],
      isEmpty,
      reason: 'the page underneath would show through while it slides',
    );
  });

  for (final mode in ['Dark', 'Light']) {
    testWidgets('$mode: opening a page covers the one underneath', (
      tester,
    ) async {
      await setDeviceBrightness(tester, mode.toLowerCase());
      await pumpGolpoApp(tester, location: AppRoutes.settings);
      await openPlaybackSettingsHalfway(tester);
      await expectOldPageCovered(tester);
      await tester.pumpAndSettle();
    }, variant: _iphone);
  }

  testWidgets('swiping a page back covers the one underneath', (tester) async {
    await pumpGolpoApp(tester, location: AppRoutes.settings);
    await openPlaybackSettingsHalfway(tester);
    await tester.pumpAndSettle();

    final gesture = await swipeBackHalfway(tester);
    await expectOldPageCovered(tester);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(PlaybackSettingsScreen), findsNothing);
  }, variant: _iphone);

  testWidgets('touch ripples are painted on the page, not behind it', (
    tester,
  ) async {
    await pumpGolpoApp(tester, location: AppRoutes.settings);
    await openPlaybackSettingsHalfway(tester);
    await tester.pumpAndSettle();
    final inside = tester.element(find.byType(PlaybackSettingsScreen));
    final page = tester.element(
      find
          .descendant(
            of: find.byType(SubPageBackground),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(inside.findAncestorWidgetOfExactType<Material>(), page.widget);
  });
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo_core/golpo_core.dart';

import 'the_user_has_scrolled_the_results_by_points.dart';

/// Usage: the items already on screen keep their position
Future<void> theItemsAlreadyOnScreenKeepTheirPosition(
  WidgetTester tester,
) async {
  // The new section answered (its rows are below the screen, so they are not
  // built) ...
  final container = ProviderScope.containerOf(
    tester.element(find.byKey(searchFieldKey)),
  );
  final late = container.read(searchStateProvider).stateOf('mock-store');
  expect(late?.status, SourceStatus.results);
  // ... and each row that was on screen is drawn exactly where it was.
  for (final MapEntry(:key, :value) in scrolledRowPositions.entries) {
    expect(tester.getTopLeft(find.text(key)), value, reason: key);
  }
}

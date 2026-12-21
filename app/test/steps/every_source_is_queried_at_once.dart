import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/plugin_ui_harness.dart';
import '../support/search_harness.dart';

/// Usage: every source is queried at once
///
/// The library and every enabled plugin of the scenario were asked for the
/// field's text, with the scenario clock still short of the debounce: the
/// query did not wait.
Future<void> everySourceIsQueriedAtOnce(WidgetTester tester) async {
  final text = searchFieldText(tester);
  final container = ProviderScope.containerOf(
    tester.element(find.byKey(searchFieldKey)),
  );
  final state = container.read(searchStateProvider);
  expect(state.query, text);
  expect(state.stateOf('library')?.status, isNot(SourceStatus.idle));
  for (final plugin in pluginScenario.plugins) {
    expect(
      searchScenario.port.callsFor(text).where((c) => c.pluginId == plugin.id),
      hasLength(1),
      reason: '${plugin.name} was queried once',
    );
  }
}

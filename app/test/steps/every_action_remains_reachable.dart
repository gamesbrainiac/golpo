import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/link/link_text_screen.dart';
import 'package:golpo_core/golpo_core.dart'
    show PluginCapability, TextFormatFilter;
import 'package:golpo_plugin_host/golpo_plugin_host.dart' show PluginEnabled;

import '../support/player_ui_harness.dart';
import '../support/plugin_ui_harness.dart';

/// Usage: every action remains reachable
Future<void> everyActionRemainsReachable(WidgetTester tester) async {
  // The search field is an action only while an enabled plugin offers texts.
  final offersTexts = pluginScenario.plugins.any(
    (p) =>
        p.capabilities.contains(PluginCapability.texts) &&
        p.state is PluginEnabled,
  );
  if (!offersTexts) expect(find.byKey(linkTextFieldKey), findsNothing);
  for (final key in [
    linkTextBackKey,
    if (offersTexts) linkTextFieldKey,
    linkTextChooseFileKey,
  ]) {
    await tester.ensureVisible(find.byKey(key));
    expect(find.byKey(key).hitTestable(), findsOneWidget, reason: '$key');
    final size = tester.getSize(find.byKey(key));
    expect(size.height, greaterThanOrEqualTo(44), reason: '$key');
  }
  // The filter chips: each a 44 pt target.
  for (final f in TextFormatFilter.values) {
    final chip = find.byKey(linkTextFilterChipKey(f));
    await tester.ensureVisible(chip);
    expect(chip.hitTestable(), findsOneWidget, reason: '$f');
    expect(tester.getSize(chip).height, greaterThanOrEqualTo(44));
  }
  releaseScreenReader();
}

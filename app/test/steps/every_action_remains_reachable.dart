import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/link/link_text_screen.dart';
import 'package:golpo_core/golpo_core.dart' show TextFormatFilter;

import '../support/player_ui_harness.dart';

/// Usage: every action remains reachable
Future<void> everyActionRemainsReachable(WidgetTester tester) async {
  for (final key in [
    linkTextBackKey,
    linkTextFieldKey,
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

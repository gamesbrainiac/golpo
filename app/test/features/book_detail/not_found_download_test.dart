// A recording the plugin does not have (add-librivox-debrid design D15, from
// REF-733): a first-request `not-entitled` with reason `not-found` of a
// plugin without an account reads "This title is not available from
// <plugin> right now." with neither "Try again" nor "Plugin settings", offers
// Download again, and shows no plugin text.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/preparing_world.dart';
import '../../support/search_a11y_harness.dart';

void main() {
  testWidgets('not-found: fixed host sentence and Download again', (
    tester,
  ) async {
    final world = preparingWorld;
    world.descriptors.handler = (_) async => const StartDescriptorFailed(
      'not-entitled',
      reason: 'not-found',
      pluginHasAccount: false,
    );
    useNarrowPhone(tester, height: 1100);
    await openFreeBookScreen(tester);
    await tapBookButton(tester, 'Download');
    await tester.pumpAndSettle();
    expect(
      find.text('This title is not available from LibriVox right now.'),
      findsOneWidget,
    );
    expect(find.textContaining('activity log'), findsNothing);
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Plugin settings'), findsNothing);
    expect(find.text('Download'), findsOneWidget);
    // Download asks getDownload again.
    final calls = world.descriptors.calls;
    await tapBookButton(tester, 'Download');
    await tester.pumpAndSettle();
    expect(world.descriptors.calls, calls + 1);
  });

  testWidgets('not-entitled without the reason keeps its fixes', (
    tester,
  ) async {
    preparingWorld.descriptors.handler = (_) async =>
        const StartDescriptorFailed('not-entitled', pluginHasAccount: false);
    useNarrowPhone(tester, height: 1100);
    await openFreeBookScreen(tester);
    await tapBookButton(tester, 'Download');
    await tester.pumpAndSettle();
    expect(
      find.text(
        'LibriVox could not prepare this download. Its activity log says why.',
      ),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Plugin settings'), findsOneWidget);
  });
}

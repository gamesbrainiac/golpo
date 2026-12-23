// The remove-confirmation scenarios (task 6.21 of add-plugin-runtime): the
// plugin detail screen over the scenario's host and a scripted downloads
// controller.
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import 'downloads_harness.dart';
import 'plugin_ui_harness.dart';
import 'shell_harness.dart';

FakeDownloadsController? _downloads;

/// The scripted controller of the running scenario.
FakeDownloadsController get removeScenarioDownloads {
  if (_downloads == null) {
    addTearDown(() => _downloads = null);
    _downloads = FakeDownloadsController();
  }
  return _downloads!;
}

/// Opens the detail screen of [name] and taps Remove.
Future<void> openRemoveConfirmation(WidgetTester tester, String name) async {
  final s = pluginScenario;
  final plugin = s.plugin(name);
  s.host.removeResult = Removed(
    plugin.id,
    RemoveReport(signOut: RemoteSignOut.notNeeded, steps: const []),
  );
  await pumpGolpoApp(
    tester,
    location: detailLocationOf(name),
    overrides: [
      ...s.overrides(),
      downloadsControllerProvider.overrideWithValue(removeScenarioDownloads),
    ],
  );
  await tester.dragUntilVisible(
    find.byKey(detailRemoveKey),
    find.byKey(detailListKey),
    const Offset(0, -200),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(detailRemoveKey));
  await tester.pumpAndSettle();
}

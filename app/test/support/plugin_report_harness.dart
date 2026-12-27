// The plugin detail screen with a launcher that records what the browser is
// asked to open (open-store-plugins, "Reporting a problem with a plugin").
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_report_section.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/platform/external_links/external_link_providers.dart';
import 'package:golpo/platform/external_links/url_launcher_external_link_launcher.dart';
import 'package:material_ui/material_ui.dart';

import 'outbound_requests.dart';
import 'plugin_ui_harness.dart';
import 'shell_harness.dart';

/// What the running test's browser was asked, and what the app requested.
class ReportRig {
  /// False: no browser on the device.
  bool hasBrowser = true;

  /// The addresses the real launcher handed to the platform.
  final launched = <Uri>[];
  final outbound = OutboundRecorder();
}

ReportRig? _rig;

/// The rig of the running test, created on first use.
ReportRig get reportRig {
  if (_rig == null) {
    addTearDown(() => _rig = null);
    _rig = ReportRig();
  }
  return _rig!;
}

/// A name with everything the spec's hostile name holds, longer than the
/// limit. The direction mark is a right-to-left override.
String hostileName(String parameter, String mention) =>
    'Books$parameter\n`$mention \u202Egnp.exe and a good deal more text';

/// Opens the detail screen of [name] and taps the report button.
Future<void> tapReport(WidgetTester tester, String name) async {
  final rig = reportRig;
  addTearDown(rig.outbound.install());
  await pumpGolpoApp(
    tester,
    location: pluginDetailLocation(pluginScenario.plugin(name).id),
    overrides: pluginScenario.overrides(),
    // The real launcher, so an address it refuses fails the test.
    externalLinks: externalLinkLauncherProvider.overrideWithValue(
      UrlLauncherExternalLinkLauncher.withLaunch((address, _) async {
        if (rig.hasBrowser) rig.launched.add(address);
        return rig.hasBrowser;
      }),
    ),
  );
  await scrollToReport(tester);
  await tester.tap(find.byKey(detailReportKey));
  await tester.pumpAndSettle();
}

Future<void> scrollToReport(WidgetTester tester) async {
  await tester.dragUntilVisible(
    find.byKey(detailReportKey),
    find.byKey(detailListKey),
    const Offset(0, -200),
  );
  await tester.ensureVisible(find.byKey(detailReportKey));
  await tester.pumpAndSettle();
}

/// The address on the sheet, exactly as shown.
Uri shownReportAddress(WidgetTester tester) => Uri.parse(
  tester.widget<SelectableText>(find.byKey(externalLinkAddressKey)).data!,
);

/// Answers the sheet with the button of [key].
Future<void> answerReportSheet(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
  expect(find.byKey(externalLinkAddressKey), findsNothing);
}

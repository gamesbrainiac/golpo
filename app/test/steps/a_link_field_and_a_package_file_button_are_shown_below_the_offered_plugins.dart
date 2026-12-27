import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/add_plugin_screen.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';
import 'package:golpo/features/plugins/add/offered_plugins.dart';

/// Usage: a link field and a package file button are shown below the offered plugins
Future<void> aLinkFieldAndAPackageFileButtonAreShownBelowTheOfferedPlugins(
  WidgetTester tester,
) async {
  final offered = tester.getRect(
    find.byKey(offeredPluginsKey, skipOffstage: false),
  );
  for (final key in [
    addPluginLinkAreaKey,
    installUrlFieldKey,
    installUrlButtonKey,
    installFileButtonKey,
  ]) {
    final finder = find.byKey(key, skipOffstage: false);
    expect(finder, findsOneWidget, reason: '$key');
    expect(tester.getRect(finder).top, greaterThanOrEqualTo(offered.bottom));
  }
}

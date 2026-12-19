import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the host downloads and validates the package
Future<void> theHostDownloadsAndValidatesThePackage(WidgetTester tester) async {
  // The host's install path is what fetches and validates; the scenario's
  // host records the source it was handed.
  final source = pluginScenario.installedSources.single;
  expect(source.kind, InstallSourceKind.url);
  expect(source.origin, 'https://plugins.example.org/mock-store.golpo');
}

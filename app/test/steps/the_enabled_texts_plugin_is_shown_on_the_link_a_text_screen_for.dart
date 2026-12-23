import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/link/link_text_port.dart';

import '../features/companion_text/fake_link_text_port.dart';
import '../support/link_text_harness.dart';
import '../support/plugin_ui_harness.dart';
import '../support/search_harness.dart';

/// Usage: the enabled texts plugin {'Project Gutenberg'} is shown on the Link a text screen for {'Dracula'}
///
/// The plugin would answer a search; offline it must not be asked. One
/// unlinked text is on the device.
Future<void> theEnabledTextsPluginIsShownOnTheLinkATextScreenFor(
  WidgetTester tester,
  String plugin,
  String book,
) async {
  addTextsPlugin(plugin);
  searchScenario.textPort.handlers[pluginScenario.plugin(plugin).id] = (
    _,
  ) async => textPageOf([textItem('g345', title: book)]);
  await seedLinkBook(book, 'Bram Stoker');
  linkScenario.device = LinkTextDevice(
    unlinked: [storedText('f1', title: 'Emma', authors: 'Jane Austen')],
  );
}

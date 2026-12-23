import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/link/link_text_row.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/link_text_harness.dart';
import '../support/plugin_ui_harness.dart';
import '../support/search_harness.dart';

/// Usage: the Link a text screen shows the text result {'Dracula'} by {'Bram Stoker'} in {'English'} from {'Project Gutenberg'} in the formats {'EPUB 1.1 MB and TXT 800 KB'}
///
/// The result is offered by the plugin in [formats] ("EPUB 1.1 MB and TXT 800
/// KB"). The language is set on the text item; the search result of the core
/// does not carry it yet, so it is not read (reported on task TXT-123).
Future<void> theLinkATextScreenShowsTheTextResultByInFromInTheFormats(
  WidgetTester tester,
  String title,
  String author,
  String language,
  String source,
  String formats,
) async {
  addTextsPlugin(source);
  final offers = [
    for (final part in formats.split(' and ')) _offer(part.trim()),
  ];
  final id = pluginScenario.plugin(source).id;
  searchScenario.textPort.handlers[id] = (_) async => textPageOf([
    TextItem(
      id: 'g1',
      title: title,
      authors: [author],
      language: 'en',
      formats: offers,
    ),
  ]);
  linkScenario.resultKey = linkTextResultKey(id, 'g1');
  await seedLinkBook(title, author);
  await openLinkScreen(tester, title: title);
}

/// "EPUB 1.1 MB" or "TXT 800 KB" as an offer.
TextFormatOffer _offer(String text) {
  final parts = text.split(' ');
  final format = TextFormat.values.firstWhere(
    (f) => f.wireName == parts[0].toLowerCase(),
  );
  final unit = parts[2] == 'MB' ? 1000000 : 1000;
  return TextFormatOffer(
    format: format,
    sizeBytes: (double.parse(parts[1]) * unit).round(),
  );
}

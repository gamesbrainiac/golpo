import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/search_harness.dart';

/// Usage: the Search tab shows the text result {'Dracula'} by {'Bram Stoker'} from {'Project Gutenberg'} in the formats {'EPUB and TXT'}
///
/// The texts plugin answers one text offered in the named formats ("EPUB and
/// TXT": the contract's `epub`, `mobi` and `txt`) and the user searches.
Future<void> theSearchTabShowsTheTextResultByFromInTheFormats(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
  String param4,
) => showTextItems(tester, [
  textItem(
    'text-1',
    title: param1,
    authors: [param2],
    formats: [
      for (final name in param4.split(' and '))
        TextFormat.fromWireName(name.toLowerCase()) ??
            (throw ArgumentError('not a text format: $name')),
    ],
  ),
], source: param3);

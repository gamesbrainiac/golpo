import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_port.dart';

import '../support/choose_audiobook_harness.dart';
import '../support/search_harness.dart';

/// Usage: the Search tab shows the text result {'Dracula'} from {'Project Gutenberg'} and the library holds {'Dracula'} and {'Dune'}
Future<void> theSearchTabShowsTheTextResultFromAndTheLibraryHoldsAnd(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
  String param4,
) async {
  final books = [
    for (final title in [param3, param4])
      chooseBook(
        title.toLowerCase(),
        title,
        author: title == 'Dracula' ? 'Bram Stoker' : 'Frank Herbert',
      ),
  ];
  for (final b in books) {
    chooseScenario.ids[b.title] = b.id;
  }
  await openChooseSearch(
    tester,
    data: ChooseAudiobookData(books: books),
    items: [
      textItem('text-1', title: param1, authors: const ['Bram Stoker']),
    ],
    source: param2,
  );
}

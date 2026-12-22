import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_port.dart';

import '../features/companion_text/fake_link_text_port.dart';
import '../support/choose_audiobook_harness.dart';
import '../support/search_harness.dart';

/// Usage: the Search tab shows the text result {'Dracula'} from {'Project Gutenberg'} and the library holds {'Dracula'} linked to a text
Future<void> theSearchTabShowsTheTextResultFromAndTheLibraryHoldsLinkedToAText(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  final book = chooseBook(
    param3.toLowerCase(),
    param3,
    author: 'Bram Stoker',
    state: ChooseBookTextState.hasText,
  );
  chooseScenario.ids[param3] = book.id;
  // Nothing may start before the user answers the replace question.
  chooseScenario.confirm.answer = false;
  await openChooseSearch(
    tester,
    data: ChooseAudiobookData(
      books: [book],
      texts: [
        storedText('t-old', title: 'Dracula (old edition)', bookId: book.id),
      ],
    ),
    items: [
      textItem('text-1', title: param1, authors: const ['Bram Stoker']),
    ],
    source: param2,
  );
}

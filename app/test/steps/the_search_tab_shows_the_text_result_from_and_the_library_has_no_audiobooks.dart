import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_port.dart';

import '../support/choose_audiobook_harness.dart';
import '../support/search_harness.dart';

/// Usage: the Search tab shows the text result {'Dracula'} from {'Project Gutenberg'} and the library has no audiobooks
Future<void> theSearchTabShowsTheTextResultFromAndTheLibraryHasNoAudiobooks(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await openChooseSearch(
    tester,
    data: const ChooseAudiobookData(),
    items: [
      textItem('text-1', title: param1, authors: const ['Bram Stoker']),
    ],
    source: param2,
  );
}

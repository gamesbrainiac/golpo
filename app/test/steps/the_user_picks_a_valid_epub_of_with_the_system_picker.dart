import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/add_file/add_text_file.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/companion_card_harness.dart';

/// Usage: the user picks a valid EPUB of {'2 MB'} with the system picker
Future<void> theUserPicksAValidEpubOfWithTheSystemPicker(
  WidgetTester tester,
  String param1,
) async {
  final bytes = (double.parse(param1.split(' ').first) * 1000000).round();
  final title = cardScenario.bookTitle;
  cardScenario.picker.next = PickedTextFile(
    name: '$title.epub',
    sizeBytes: bytes,
    path: '/cache/$title.epub',
  );
  cardScenario.gateway.autoResult = TextLinked(
    LinkedTextView.fromLink(
      CompanionTextLink(
        id: 't1',
        bookId: cardScenario.book!.id,
        format: TextFormat.epub,
        title: title,
        authors: '',
        language: null,
        sourceKind: TextSourceKind.device,
        pluginId: null,
        pluginItemId: null,
        size: bytes,
        sha256: 'abc',
        convertedVersion: 1,
        wholeBookEstimate: false,
        importedAt: DateTime.utc(2026, 12, 22),
      ),
    ),
  );
  await tapAddFile(tester);
}

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/add_file/add_text_file.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/companion_card_harness.dart';

/// Usage: the user picks a PDF with the system picker
///
/// The ingest decides by content, so the fake gateway answers what the core
/// pipeline answers for a PDF: refused as an unknown format.
Future<void> theUserPicksAPdfWithTheSystemPicker(WidgetTester tester) async {
  cardScenario.picker.next = const PickedTextFile(
    name: 'Dracula.pdf',
    sizeBytes: 1200000,
    path: '/cache/Dracula.pdf',
  );
  cardScenario.gateway.autoResult = linkResultOf(
    const CompanionLinkNotStored(
      TextIngestRefused(TextIngestStage.sniffing, TextRefusal.unknown),
    ),
  );
  await tapAddFile(tester);
}

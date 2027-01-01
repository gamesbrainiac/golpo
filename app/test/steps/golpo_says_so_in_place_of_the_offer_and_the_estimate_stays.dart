import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_catalog.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_status.dart';
import 'package:material_ui/material_ui.dart';

import '../support/auto_scroll_harness.dart';
import '../support/listening_tab_harness.dart';

/// Usage: Golpo says so in place of the offer and the estimate stays
Future<void> golpoSaysSoInPlaceOfTheOfferAndTheEstimateStays(
  WidgetTester tester,
) async {
  // The Text tab marks the estimated place as ever.
  final tab = listeningTab;
  expect(tab.markerAt, tab.follow.global(1, estimatedBlock));

  // The offer itself comes into the tab with task 3.2; this is what stands
  // in its place.
  final language = speechLanguageOf(tab.language);
  expect(language, isA<SpeechLanguageWithoutData>());
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: SpeechLanguageNotice(language: language)),
    ),
  );
  expect(
    find.text(
      'Golpo cannot follow the audio in Danish yet. It still estimates your '
      'place.',
    ),
    findsOneWidget,
  );
  expect(find.byType(ButtonStyleButton), findsNothing);
}

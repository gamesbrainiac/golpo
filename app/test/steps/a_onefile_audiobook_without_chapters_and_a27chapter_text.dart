import 'package:flutter_test/flutter_test.dart';

import '../support/clear_corrections_harness.dart';

/// Usage: a one-file audiobook without chapters and a 27-chapter text
///
/// The facts are the scenario's own: the card is built for a book without
/// chapters when the text is linked, and the reader for the same book in
/// whole-book mode with the switch off.
Future<void> aOnefileAudiobookWithoutChaptersAndA27chapterText(
  WidgetTester tester,
) async {
  noChaptersScenario;
}

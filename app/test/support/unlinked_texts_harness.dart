// Shared state of the Settings > Unlinked texts scenarios (task TXT-122): the
// fake port that holds the list and the screen opened over it.
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/unlinked/unlinked_texts_port.dart';
import 'package:golpo/features/settings/unlinked_texts_screen.dart';

import '../features/companion_text/fake_unlinked_texts_port.dart';
import 'shell_harness.dart';

/// The unlinked texts of the test; Dracula and Emma are the scenario's texts.
const draculaText = UnlinkedText(
  id: 'dracula',
  title: 'Dracula',
  format: 'EPUB',
  sizeBytes: 1200000,
);
const emmaText = UnlinkedText(
  id: 'emma',
  title: 'Emma',
  format: 'TXT',
  sizeBytes: 800000,
);

class UnlinkedScenario {
  final port = FakeUnlinkedTextsPort();
}

UnlinkedScenario? _scenario;

/// The scenario of this test (a fresh one per test).
UnlinkedScenario get unlinkedScenario {
  if (_scenario == null) {
    addTearDown(() {
      _scenario?.port.close();
      _scenario = null;
    });
  }
  return _scenario ??= UnlinkedScenario();
}

/// Opens the app on the Unlinked texts screen, over the scenario's port.
Future<void> openUnlinkedTexts(WidgetTester tester) => pumpGolpoApp(
  tester,
  location: unlinkedTextsLocation,
  overrides: [
    unlinkedTextsPortProvider.overrideWithValue(unlinkedScenario.port),
  ],
);

/// The scenario text with [title] ("Dracula" or "Emma").
UnlinkedText unlinkedTextTitled(String title) =>
    title == draculaText.title ? draculaText : emmaText;

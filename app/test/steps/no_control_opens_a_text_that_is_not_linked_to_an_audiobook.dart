import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/unlinked_texts_screen.dart';

import '../support/player_ui_harness.dart' show releaseScreenReader;
import '../support/standalone_reading_harness.dart';

/// A control that would read or open a text.
final _opensText = RegExp(
  r'^(read|open)\b|\b(read|open|view)\b.*\btext\b',
  caseSensitive: false,
);

/// Usage: no control opens a text that is not linked to an audiobook
Future<void> noControlOpensATextThatIsNotLinkedToAnAudiobook(
  WidgetTester tester,
) async {
  final browse = standaloneBrowse;
  expect(browse.screens.map((s) => s.name), [
    'Library',
    'Search',
    'Settings',
    'Unlinked texts',
  ], reason: 'the three tabs and the list were browsed');
  for (final screen in browse.screens) {
    expect(
      screen.controls.where(_opensText.hasMatch),
      isEmpty,
      reason: '${screen.name} offers a control that opens a text',
    );
  }
  // The one place the unlinked text appears: its only controls are Link and
  // Delete, and its own title opens nothing.
  final unlisted = browse.screens.last.controls.where(
    (c) => c.contains('Dracula'),
  );
  expect(
    unlisted,
    unorderedEquals(['Link "Dracula" to a book', 'Delete "Dracula"']),
  );
  expect(browse.routeAfterTap, browse.routeBeforeTap);
  expect(browse.routeAfterTap, unlinkedTextsLocation);
  releaseScreenReader();
}

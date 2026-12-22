import 'package:flutter_test/flutter_test.dart';

import '../support/book_a11y_harness.dart';
import '../support/book_detail_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: it reads title, authors, narrator, length, size, balance, actions and description in that order
///
/// Each part is looked up in what the traversal read and the positions must
/// increase. The size is checked only when the scenario's details have one.
Future<void>
itReadsTitleAuthorsNarratorLengthSizeBalanceActionsAndDescriptionInThatOrder(
  WidgetTester tester,
) async {
  final read = bookTraversal ?? '';
  final parts = <Pattern>[
    'Dracula',
    'Bram Stoker',
    'Narrated by Alex Clarke',
    '12 hours',
    if (read.contains('Size ')) 'Size ',
    RegExp(r'\d+ credits'),
    'Use 1 credit',
    scenarioDescription,
  ];
  var at = -1;
  for (final part in parts) {
    final i = read.indexOf(part, at + 1);
    expect(i, greaterThan(at), reason: '"$part" after $at in:\n$read');
    at = i;
  }
  releaseScreenReader();
}

import 'package:flutter_test/flutter_test.dart';

import '../support/companion_card_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: each card action is a separate target of at least {44} points with a label naming {'Dracula'}
Future<void> eachCardActionIsASeparateTargetOfAtLeastPointsWithALabelNaming(
  WidgetTester tester,
  num param1,
  String param2,
) async {
  for (final key in cardActionKeys) {
    final size = await cardActionSize(tester, key);
    expect(size.width, greaterThanOrEqualTo(param1));
    expect(size.height, greaterThanOrEqualTo(param1));
    expect(tester.getSemantics(find.byKey(key)).label, contains(param2));
  }
  releaseScreenReader();
}

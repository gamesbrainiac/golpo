import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_state.dart';

import '../support/companion_card_harness.dart';
import '../support/search_a11y_harness.dart';
import 'a_link_to_completes.dart';

/// Usage: a link to {'Dracula'} fails
Future<void> aLinkToFails(WidgetTester tester, String book) async {
  searchA11y.said.clear();
  cardScenario.port.emit(
    const CardError(CardFailure(CardFailureKind.unreadable)),
  );
  await settleCardChange(tester);
}

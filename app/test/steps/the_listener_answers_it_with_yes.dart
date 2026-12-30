import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener answers it with yes
Future<void> theListenerAnswersItWithYes(WidgetTester tester) async {
  await listeningTab.tap(tester, listeningOfferYesKey);
}

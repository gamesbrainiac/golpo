import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener opens the Text tab again
Future<void> theListenerOpensTheTextTabAgain(WidgetTester tester) async {
  await openListeningTab(
    tester,
    at: listeningPositionMs,
    leftAt: textLeftAt,
    hears: false,
  );
}

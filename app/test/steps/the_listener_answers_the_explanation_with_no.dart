import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_section.dart';

import '../support/listening_harness.dart';

/// Usage: the listener answers the explanation with no
Future<void> theListenerAnswersTheExplanationWithNo(WidgetTester tester) async {
  await tapExplanationButton(tester, listeningExplanationNoKey);
}

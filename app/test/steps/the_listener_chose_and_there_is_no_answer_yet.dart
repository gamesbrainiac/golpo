import 'package:flutter_test/flutter_test.dart';

import './the_listener_chooses_and_there_is_no_answer_yet.dart';

/// Usage: the listener chose {'Find my place'} and there is no answer yet
Future<void> theListenerChoseAndThereIsNoAnswerYet(
  WidgetTester tester,
  String param1,
) async {
  await theListenerChoosesAndThereIsNoAnswerYet(tester, param1);
}

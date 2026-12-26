import 'package:flutter_test/flutter_test.dart';

import '../support/notification_privacy_harness.dart';

/// Usage: the content reads as one sentence
Future<void> theContentReadsAsOneSentence(WidgetTester tester) async {
  final w = privacyWorld;
  expect(
    w.summary.spoken,
    'Downloading Dracula, 42 percent, 210 megabytes of 500 megabytes, '
    '12 minutes left, 2 queued',
  );
  expect(w.summary.spoken, isNot(contains('%')));
  for (final n in w.notifications) {
    expect(n.title, isNot(contains('\n')));
    expect(n.body, isNot(contains('\n')));
  }
}

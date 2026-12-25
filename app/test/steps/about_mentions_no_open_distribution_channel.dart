import 'package:flutter_test/flutter_test.dart';

import '../support/about_harness.dart';

/// Usage: About mentions no open distribution channel
Future<void> aboutMentionsNoOpenDistributionChannel(WidgetTester tester) async {
  final open = RegExp(
    'open edition|from links|releases|altstore|github|sideload',
    caseSensitive: false,
  );
  for (final text in aboutTexts(tester)) {
    expect(
      open.hasMatch(text),
      isFalse,
      reason: '"$text" names an open channel',
    );
  }
}

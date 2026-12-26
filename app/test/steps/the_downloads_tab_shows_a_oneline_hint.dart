import 'package:flutter/widgets.dart' show Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/notifications_off_hint.dart';

import '../support/notifications_off_world.dart';

/// Usage: the Downloads tab shows a one-line {'Notifications are off'} hint
Future<void> theDownloadsTabShowsAOnelineHint(
  WidgetTester tester,
  String param1,
) async {
  await openDownloadsTabByTap(tester);
  expect(find.byKey(notificationsOffHintKey), findsOneWidget);
  final sentence = find.descendant(
    of: find.byKey(notificationsOffHintKey),
    matching: find.text('$param1.'),
  );
  expect(sentence, findsOneWidget);
  // One line: the sentence is not wrapped over several lines.
  final line = tester.getSize(sentence);
  final style = tester.widget<Text>(sentence).style;
  final fontSize = style?.fontSize ?? 14;
  expect(line.height, lessThan(fontSize * 2.5), reason: 'one line of text');
}

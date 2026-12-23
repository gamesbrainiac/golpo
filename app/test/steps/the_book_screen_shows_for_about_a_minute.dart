import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: the book screen shows {'Preparing download'} for about a minute
///
/// Two waits of 30 seconds: still shown after 59 seconds, with a second
/// `getDownload` call made at 30.
Future<void> theBookScreenShowsForAboutAMinute(
  WidgetTester tester,
  String param1,
) async {
  expect(find.text(param1), findsOneWidget);
  await passTime(tester, const Duration(seconds: 30));
  expect(find.text(param1), findsOneWidget);
  expect(preparingWorld.descriptors.calls, 2);
  await passTime(tester, const Duration(seconds: 29));
  expect(find.text(param1), findsOneWidget);
}

import 'package:flutter_test/flutter_test.dart';

import '../support/link_text_harness.dart';

/// Usage: the Link a text screen opens for {'Dracula'}
Future<void> theLinkATextScreenOpensFor(
  WidgetTester tester,
  String param1,
) async {
  await openLinkScreen(tester, title: param1);
}

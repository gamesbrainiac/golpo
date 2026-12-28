import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener scrolls the text
Future<void> theListenerScrollsTheText(WidgetTester tester) async {
  await tester.drag(find.byType(CustomScrollView), const Offset(0, -60));
  await listeningTab.let(tester, const Duration(milliseconds: 400));
}

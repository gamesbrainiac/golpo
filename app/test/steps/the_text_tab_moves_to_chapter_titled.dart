import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/chrome_harness.dart';

/// Usage: the Text tab moves to chapter {7} titled {'The Letter'}
Future<void> theTextTabMovesToChapterTitled(
  WidgetTester tester,
  num param1,
  String param2,
) async {
  final rig = chromeScenario.open;
  await rig.controller!.jumpTo(TextLocation(chapterIndex: param1.toInt() - 1));
  await rig.settle(tester);
  // Past the quiet time that keeps a fling from being announced per chapter.
  await tester.pump(const Duration(seconds: 2));
}

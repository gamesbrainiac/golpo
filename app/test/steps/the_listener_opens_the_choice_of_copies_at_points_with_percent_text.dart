import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';

import '../support/copies_harness.dart';
import '../support/device_fixtures.dart';

/// Usage: the listener opens the choice of copies at 320 points with 200 percent text
Future<void> theListenerOpensTheChoiceOfCopiesAtPointsWithPercentText(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  useDevice(
    tester,
    phone,
    textScale: param2 / 100,
    size: Size(param1.toDouble(), 640),
  );
  await openCopyChoice(tester);
}

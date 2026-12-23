import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/preparing_world.dart';

/// Usage: getDownload of {'LibriVox'} keeps failing with {'rate-limited'} for {30} minutes
///
/// The failure repeats with a one minute wait; the minutes pass (on the
/// scenario clock) right after the tap of "Download".
Future<void> getdownloadOfKeepsFailingWithForMinutes(
  WidgetTester tester,
  String param1,
  String param2,
  num param3,
) async {
  final world = preparingWorld;
  world.descriptors.handler = (_) async => StartDescriptorFailed(
    param2,
    retryAfterSeconds: 60,
    pluginHasAccount: false,
  );
  world.elapseAfterTap = Duration(minutes: param3.toInt());
}

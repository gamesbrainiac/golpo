import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/preparing_world.dart';

/// Usage: getDownload of {'LibriVox'} fails twice with {'rate-limited'} and retryAfterSeconds {30} and then returns a descriptor
Future<void>
getdownloadOfFailsTwiceWithAndRetryaftersecondsAndThenReturnsADescriptor(
  WidgetTester tester,
  String param1,
  String param2,
  num param3,
) async {
  var failures = 0;
  preparingWorld.descriptors.handler = (_) async {
    if (failures++ < 2) {
      return StartDescriptorFailed(
        param2,
        retryAfterSeconds: param3.toInt(),
        pluginHasAccount: false,
      );
    }
    return StartDescriptorFetched(preparedDescriptor());
  };
}

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/preparing_world.dart';

/// Usage: getDownload of {'LibriVox'} rejects with {'not-entitled'} and reason {'not-found'}
///
/// Of a plugin without the `account` capability, at the first request.
Future<void> getdownloadOfRejectsWithAndReason(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  preparingWorld.descriptors.handler = (_) async =>
      StartDescriptorFailed(param2, reason: param3, pluginHasAccount: false);
}

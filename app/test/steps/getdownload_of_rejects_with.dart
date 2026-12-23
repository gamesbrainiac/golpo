import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/preparing_world.dart';

/// Usage: getDownload of {'LibriVox'} rejects with {'auth-required'}
///
/// Of a plugin without the `account` capability.
Future<void> getdownloadOfRejectsWith(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  preparingWorld.descriptors.handler = (_) async =>
      StartDescriptorFailed(param2, pluginHasAccount: false);
}

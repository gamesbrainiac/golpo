import 'package:flutter_test/flutter_test.dart';

import '../support/android_callback_scheme.dart';

/// Usage: {'golpo-plugin'} is the only plugin scheme the store build registers with the system
Future<void> isTheOnlyPluginSchemeTheStoreBuildRegistersWithTheSystem(
  WidgetTester tester,
  String param1,
) async {
  expect(registeredCallbackSchemes(), [r'${golpoCallbackScheme}']);
  expect(gradleCallbackScheme('store'), param1);
}

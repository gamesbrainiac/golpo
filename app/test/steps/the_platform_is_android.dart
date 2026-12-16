import 'package:flutter_test/flutter_test.dart';

import '../support/import_harness.dart';

/// Usage: the platform is Android
///
/// The scenario runs as on Android. Only Android's picker behaviour is
/// scripted here (the fake picker hands out the picked folder); the real
/// Android gateway is covered by `file_picker_gateway_test.dart`.
Future<void> thePlatformIsAndroid(WidgetTester tester) async {
  platformIsAndroid = true;
  addTearDown(() => platformIsAndroid = false);
}

// The host's run of the simulator journey "ios-keyboard" (SRD-420,
// integration_test/ios_keyboard_test.dart), with a made-up keyboard, so a
// mistake in the journey or in the app's half fails in the gate.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/ios_keyboard_test.dart' as journey;
import '../support/fake_ios_documents.dart';

void main() {
  final platform = FakeIosDocuments();
  setUp(platform.install);
  tearDown(platform.uninstall);
  journey.main();
}

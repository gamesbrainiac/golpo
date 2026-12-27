// The host's run of the simulator journey "ios-link" (LIB-230,
// integration_test/ios_link_test.dart) against a stand-in for the Swift side,
// so a mistake in the journey or in the Dart half fails in the gate. What the
// Swift side does is checked by `make test-ios-rules` and by `make e2e-ios`.
@Tags(['library-import'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/ios_link_test.dart' as journey;
import '../support/fake_ios_documents.dart';

void main() {
  final platform = FakeIosDocuments();
  setUp(platform.install);
  tearDown(() {
    platform.uninstall();
    expect(platform.openFiles, 0, reason: 'every opened file was closed');
  });
  journey.main();
}

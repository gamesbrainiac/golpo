// Device test for share sheet and open-in (LIB-213). Needs an Android device
// or emulator and an iOS device. On Android it is the journey
// "incoming-files" of `make e2e-android` (docs/device-tests.md); never
// `flutter test integration_test/...`, which installs over and then removes
// the app of the build's own id.
//
// It was NOT run by the agent that wrote it
// (no device was available). It asks the platform side's channel for the
// files the launching intent carried (none for a test launch) and recognises
// a file handed over as a plain path, as iOS open-in does. The system's own share and open-in
// deliveries (the intent filters and document types) are covered on the host
// by test/platform/incoming_files/incoming_files_config_test.dart.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/incoming_files/incoming_files.dart';
import 'package:golpo/platform/incoming_files/incoming_files_resolver.dart';
import 'package:golpo/platform/incoming_files/method_channel_incoming_files.dart';
import 'package:golpo_core/library/testing.dart' show FakeDocumentAccess;
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the channel answers and a shared file is recognised', (
    tester,
  ) async {
    // Nothing was shared to the test activity: an empty answer, not an error.
    final port = MethodChannelIncomingFiles();
    expect(await port.takeInitial(), isEmpty);

    final dir = Directory.systemTemp.createTempSync('golpo-incoming-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/chapter.m4a')
      ..writeAsBytesSync(Uint8List(16));
    final batch = await resolveIncoming([
      IncomingFile(uri: Uri.file(file.path).toString()),
    ], FakeDocumentAccess());
    expect(batch.paths, [file.path]);
    expect(batch.unsupported, isEmpty);
  });
}

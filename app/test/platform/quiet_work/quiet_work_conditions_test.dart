// The channel that says whether the device charges on an unmetered network
// (add-book-summaries task 4.2). What the systems answer is only seen on a
// device.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/quiet_work/quiet_work_conditions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel(quietWorkChannelName);
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  for (final (answer, met) in [
    ({'charging': true, 'unmetered': true}, true),
    ({'charging': true, 'unmetered': false}, false),
    ({'charging': false, 'unmetered': true}, false),
    ({'charging': true}, false),
    (<String, Object?>{}, false),
    (null, false),
  ]) {
    test('$answer: $met', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'conditions');
        return answer;
      });
      expect(await const ChannelQuietWorkConditions().areMet(), met);
    });
  }

  test('an error or a missing channel is a no', () async {
    expect(await const ChannelQuietWorkConditions().areMet(), isFalse);
    messenger.setMockMethodCallHandler(
      channel,
      (_) => throw PlatformException(code: 'other'),
    );
    expect(await const ChannelQuietWorkConditions().areMet(), isFalse);
  });
}

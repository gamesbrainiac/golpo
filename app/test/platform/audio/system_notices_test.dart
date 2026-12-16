// PLY-604: the Android notices channel of the media service.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/audio/system_notices.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/notices');
  final calls = <MethodCall>[];

  void answer(Object? Function(MethodCall call) reply) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return reply(call);
        });
  }

  setUp(calls.clear);
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );

  test('off Android nothing touches the channel', () async {
    answer((_) => true);
    final notices = SystemNotices(android: false, channel: channel);
    expect(await notices.startedWithoutActivity(), isFalse);
    await notices.nothingToResume();
    expect(await notices.shareArtwork(Uri.file('/a/Covers/c.jpg')), isNull);
    expect(calls, isEmpty);
  });

  test('asks whether the process started without an activity', () async {
    answer((_) => true);
    final notices = SystemNotices(android: true, channel: channel);
    expect(await notices.startedWithoutActivity(), isTrue);
    expect(calls.single.method, 'startedWithoutActivity');
  });

  test('a failing channel means an ordinary start', () async {
    answer((_) => throw PlatformException(code: 'x'));
    final notices = SystemNotices(android: true, channel: channel);
    expect(await notices.startedWithoutActivity(), isFalse);
  });

  test('shows the nothing-to-resume notice', () async {
    answer((_) => true);
    await SystemNotices(android: true, channel: channel).nothingToResume();
    expect(calls.single.method, 'nothingToResume');
    expect(calls.single.arguments, {
      'title': nothingToResumeTitle,
      'text': nothingToResumeText,
    });
  });

  test('shares a file artwork as the URI the platform returns', () async {
    answer((_) => 'content://me.nafiulis.golpo.artwork/Covers/c.jpg');
    final notices = SystemNotices(android: true, channel: channel);
    expect(
      await notices.shareArtwork(Uri.file('/a/Covers/c.jpg')),
      Uri.parse('content://me.nafiulis.golpo.artwork/Covers/c.jpg'),
    );
    expect(calls.single.arguments, {'path': '/a/Covers/c.jpg'});
  });

  test('keeps an artwork that is not a file', () async {
    answer((_) => null);
    final notices = SystemNotices(android: true, channel: channel);
    final web = Uri.parse('https://example.org/c.jpg');
    expect(await notices.shareArtwork(web), web);
    expect(calls, isEmpty);
  });
}

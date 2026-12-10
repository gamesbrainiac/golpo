import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/audio/notification_permission_adapter.dart';
import 'package:golpo_core/golpo_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(notificationPermissionChannelName);
  final calls = <String>[];

  void answer(Object? Function(String method) reply) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return reply(call.method);
        });
  }

  setUp(calls.clear);
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('Android maps the channel answers', () async {
    final adapter = NotificationPermissionAdapter(android: true);
    for (final (text, status) in [
      ('granted', NotificationPermissionStatus.granted),
      ('denied', NotificationPermissionStatus.denied),
      ('notRequired', NotificationPermissionStatus.notRequired),
      ('surprise', NotificationPermissionStatus.denied),
    ]) {
      answer((_) => text);
      expect(await adapter.status(), status);
      expect(await adapter.request(), status);
    }
    expect(calls.take(2), ['status', 'request']);
  });

  test('without Android the channel is never used', () async {
    answer((_) => 'denied');
    final adapter = NotificationPermissionAdapter(android: false);
    expect(await adapter.status(), NotificationPermissionStatus.notRequired);
    expect(await adapter.request(), NotificationPermissionStatus.notRequired);
    expect(calls, isEmpty);
  });
}

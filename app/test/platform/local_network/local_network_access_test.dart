/// The permission for the home network over its channel, and what the native
/// project files declare for it (add-book-summaries task 2.3).
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/local_network/local_network_access.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(localNetworkPermissionChannelName);
  final calls = <MethodCall>[];

  void answer(Object? Function(MethodCall call) reply) {
    calls.clear();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return reply(call);
          });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  LocalNetworkAccess on(TargetPlatform platform) =>
      ChannelLocalNetworkAccess(platform: platform);

  test('Android: every answer of the channel', () async {
    final access = on(TargetPlatform.android);
    for (final (word, status, verdict) in [
      ('granted', LocalNetworkStatus.allowed, LocalNetworkVerdict.unknown),
      ('notRequired', LocalNetworkStatus.allowed, LocalNetworkVerdict.unknown),
      ('denied', LocalNetworkStatus.notAllowed, LocalNetworkVerdict.refused),
      ('unknown', LocalNetworkStatus.unknown, LocalNetworkVerdict.unknown),
      ('unavailable', LocalNetworkStatus.unknown, LocalNetworkVerdict.unknown),
    ]) {
      answer((_) => word);
      expect(await access.status(), status, reason: word);
      expect(await access.request(), status, reason: word);
      expect(await access.afterFailure('10.0.0.1', 1), verdict, reason: word);
      // Only `request` may show the question of the system.
      expect(calls.map((c) => c.method), ['status', 'request', 'status']);
    }
  });

  test('iOS: only a failed connection is looked into', () async {
    final access = on(TargetPlatform.iOS);
    for (final (word, verdict) in [
      ('refused', LocalNetworkVerdict.refused),
      ('reached', LocalNetworkVerdict.reached),
      ('unknown', LocalNetworkVerdict.unknown),
    ]) {
      answer((_) => word);
      expect(await access.status(), LocalNetworkStatus.askedOnConnect);
      expect(await access.request(), LocalNetworkStatus.askedOnConnect);
      expect(calls, isEmpty);
      expect(await access.afterFailure('nas.local', 11434), verdict);
      expect(calls.single.method, 'probe');
      expect(calls.single.arguments, {'host': 'nas.local', 'port': 11434});
    }
  });

  test(
    'a channel that is missing or fails says nothing, and logs no host',
    () async {
      final said = <String>[];
      final print = debugPrint;
      debugPrint = (message, {wrapWidth}) => said.add('$message');
      addTearDown(() => debugPrint = print);
      Future<void> check() async {
        final android = on(TargetPlatform.android);
        expect(await android.status(), LocalNetworkStatus.unknown);
        expect(
          await on(TargetPlatform.iOS).afterFailure('nas.local', 1),
          LocalNetworkVerdict.unknown,
        );
      }

      await check();
      answer((_) => throw PlatformException(code: 'x', message: 'nas.local'));
      await check();
      expect(said, hasLength(4));
      expect(said.join(), isNot(contains('nas')));
    },
  );

  test('Android declares it only for a build that targets API 37', () {
    const permission = 'android.permission.ACCESS_LOCAL_NETWORK';
    final declared = [
      for (final file in Directory(
        'android/app/src',
      ).listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.xml') &&
            file.readAsStringSync().contains(permission))
          file.path,
    ];
    expect(declared, ['android/app/src/localNetwork/AndroidManifest.xml']);
    expect(
      File('android/app/build.gradle.kts').readAsStringSync(),
      matches(
        r'targetSdk\.apiLevel >= 37\) \{\s+variant\.sources\.manifests'
        r'\.addStaticManifestFile\("src/localNetwork/AndroidManifest\.xml"\)',
      ),
    );
  });
}

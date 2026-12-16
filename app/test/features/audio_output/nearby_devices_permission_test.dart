@Tags(['audio-output'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo/platform/audio/nearby_devices_permission_adapter.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/play_on_harness.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../theme/font_loader.dart';

void main() {
  setUpAll(loadGolpoFonts);

  group('manifest', () {
    late String manifest;

    setUpAll(() {
      manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
    });

    test('declares the two Nearby devices permissions, never for location', () {
      expect(manifest, contains('android.permission.BLUETOOTH_CONNECT'));
      final scan = RegExp(
        r'<uses-permission\s+android:name="android\.permission\.BLUETOOTH_SCAN"'
        r'\s+android:usesPermissionFlags="neverForLocation"\s*/>',
      );
      expect(scan.hasMatch(manifest), isTrue);
    });

    test('adds no location, Wi-Fi or Cast permission (task 7.13)', () {
      for (final other in [
        'ACCESS_FINE_LOCATION',
        'ACCESS_COARSE_LOCATION',
        'NEARBY_WIFI_DEVICES',
        'CHANGE_WIFI_MULTICAST_STATE',
        'BLUETOOTH_ADVERTISE',
      ]) {
        expect(manifest, isNot(contains('android.permission.$other')));
      }
    });
  });

  group('no prompt at launch', () {
    testWidgets('using the app and the player never reads or asks', (
      tester,
    ) async {
      testPlayer.nearby.current = NearbyDevicesStatus.denied;
      await ensurePlayerOpen(tester);
      await tester.pumpAndSettle();
      expect(testPlayer.nearby.requests, 0);
      expect(testPlayer.nearby.statusReads, 0);
      expect(find.byKey(playOnNearbyExplainKey), findsNothing);
    });

    testWidgets('opening the picker shows the reason, not the prompt', (
      tester,
    ) async {
      testPlayer.nearby.current = NearbyDevicesStatus.denied;
      await openPlayOnPicker(tester);
      expect(find.text(playOnNearbyReason), findsOneWidget);
      expect(testPlayer.nearby.requests, 0);
    });
  });

  group('the picker', () {
    testWidgets('Allow then a refusal offers allowing it later', (
      tester,
    ) async {
      testPlayer.nearby
        ..current = NearbyDevicesStatus.denied
        ..answer = NearbyDevicesStatus.denied;
      await openPlayOnPicker(tester);
      await tester.tap(find.byKey(playOnNearbyAllowKey));
      await tester.pumpAndSettle();
      expect(testPlayer.nearby.requests, 1);
      expect(find.byKey(playOnNearbyExplainKey), findsNothing);
      expect(find.byKey(playOnNearbyLaterKey), findsOneWidget);
    });

    testWidgets('allowing later from the quiet line asks once more', (
      tester,
    ) async {
      testPlayer.nearby
        ..current = NearbyDevicesStatus.denied
        ..answer = NearbyDevicesStatus.deniedForGood;
      await openPlayOnPicker(tester);
      await tester.tap(find.byKey(playOnNearbyNotNowKey));
      await tester.pumpAndSettle();
      expect(testPlayer.nearby.requests, 0);
      await tester.tap(find.text('Allow Nearby devices'));
      await tester.pumpAndSettle();
      expect(testPlayer.nearby.requests, 1);
      // Refused so that the prompt stays away: the settings line replaces it.
      expect(find.byKey(playOnNearbyLaterKey), findsNothing);
      expect(find.byKey(playOnNearbySettingsKey), findsOneWidget);
    });

    testWidgets('an allowed permission shows nothing about it', (tester) async {
      testPlayer.nearby.current = NearbyDevicesStatus.granted;
      await openPlayOnPicker(tester);
      expect(find.byKey(playOnNearbyExplainKey), findsNothing);
      expect(find.byKey(playOnNearbyLaterKey), findsNothing);
      expect(find.byKey(playOnNearbySettingsKey), findsNothing);
    });

    testWidgets('iOS shows nothing about it', (tester) async {
      testPlayer
        ..platform = OutputPlatform.ios
        ..nearby.current = NearbyDevicesStatus.denied;
      await openPlayOnPicker(tester);
      expect(find.byKey(playOnNearbyExplainKey), findsNothing);
    });

    testWidgets('buttons are 44 points and the reason reads aloud', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      testPlayer.nearby.current = NearbyDevicesStatus.denied;
      await openPlayOnPicker(tester);
      for (final key in [playOnNearbyAllowKey, playOnNearbyNotNowKey]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.height, greaterThanOrEqualTo(44), reason: '$key');
        expect(size.width, greaterThanOrEqualTo(44), reason: '$key');
      }
      expect(find.bySemanticsLabel(playOnNearbyReason), findsOneWidget);
      handle.dispose();
    });

    testWidgets('landscape at 200 percent text scrolls and stays usable', (
      tester,
    ) async {
      useDevice(tester, phone, landscape: true, textScale: 2);
      testPlayer.nearby.current = NearbyDevicesStatus.denied;
      await openPlayOnPicker(tester);
      await tester.ensureVisible(find.byKey(playOnNearbyNotNowKey));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(playOnNearbyAllowKey), findsOneWidget);
    });

    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets(
        'Play on sheet with the Nearby devices reason, ${brightness.name}',
        tags: ['golden'],
        (tester) async {
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          testPlayer.nearby.current = NearbyDevicesStatus.denied;
          testPlayer.localOutputs.outputsNow = [
            phoneOutput(current: false),
            airPodsOutput(current: true),
          ];
          await openPlayOnPicker(tester);
          await expectLater(
            find.byType(BottomSheet),
            matchesGoldenFile(
              'goldens/play_on_nearby_reason_${brightness.name}.png',
            ),
          );
        },
      );

      testWidgets(
        'Play on sheet with the settings line, ${brightness.name}',
        tags: ['golden'],
        (tester) async {
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          testPlayer.nearby.current = NearbyDevicesStatus.deniedForGood;
          testPlayer.localOutputs.outputsNow = [
            phoneOutput(current: false),
            airPodsOutput(current: true),
          ];
          await openPlayOnPicker(tester);
          await expectLater(
            find.byType(BottomSheet),
            matchesGoldenFile(
              'goldens/play_on_nearby_settings_${brightness.name}.png',
            ),
          );
        },
      );
    }
  });

  group('NearbyDevicesPermissionAdapter', () {
    const channel = MethodChannel(nearbyDevicesPermissionChannelName);
    final calls = <String>[];

    NearbyDevicesPermissionAdapter adapter(Object? Function(String) answer) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            return answer(call.method);
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      calls.clear();
      return NearbyDevicesPermissionAdapter(android: true);
    }

    test('maps each answer of the channel', () async {
      for (final (wire, status) in [
        ('granted', NearbyDevicesStatus.granted),
        ('denied', NearbyDevicesStatus.denied),
        ('deniedForGood', NearbyDevicesStatus.deniedForGood),
        ('notRequired', NearbyDevicesStatus.notRequired),
      ]) {
        expect(await adapter((_) => wire).status(), status, reason: wire);
      }
    });

    test('asks only when told to and opens the settings page', () async {
      final port = adapter((m) => m == 'openSettings' ? true : 'granted');
      expect(calls, isEmpty);
      expect(await port.request(), NearbyDevicesStatus.granted);
      expect(await port.openSettings(), isTrue);
      expect(calls, ['request', 'openSettings']);
    });

    test('without Android it never touches the channel', () async {
      final port = NearbyDevicesPermissionAdapter(android: false);
      expect(await port.status(), NearbyDevicesStatus.notRequired);
      expect(await port.request(), NearbyDevicesStatus.notRequired);
      expect(await port.openSettings(), isFalse);
    });
  });
}

@Tags(['audio-output'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo/platform/audio/route_picker_view.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../support/device_fixtures.dart';
import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

void main() {
  group('the native view', () {
    testWidgets('on iOS it is the AVRoutePickerView platform view', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final created = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform_views,
        (call) async {
          if (call.method == 'create') created.add(call.arguments);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform_views,
          null,
        ),
      );
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(builder: nativeRoutePickerView),
        ),
      );
      expect(find.byType(UiKitView), findsOneWidget);
      expect(
        tester.widget<UiKitView>(find.byType(UiKitView)).viewType,
        'me.nafiulis.golpo/route_picker_view',
      );
    });

    testWidgets('on Android there is no native view', (tester) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(builder: nativeRoutePickerView),
        ),
      );
      expect(find.byType(UiKitView), findsNothing);
    });
  });

  group('the present channel', () {
    const channel = MethodChannel(routePickerChannelName);

    void answer(Future<Object?> Function(MethodCall) handler) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, handler);
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
    }

    test('true when the native view opened the picker', () async {
      final calls = <String>[];
      answer((call) async {
        calls.add(call.method);
        return true;
      });
      expect(await openNativeRoutePicker(), isTrue);
      expect(calls, ['present']);
    });

    test('false without a live view', () async {
      answer((call) async => false);
      expect(await openNativeRoutePicker(), isFalse);
    });

    test('false without the native side or when it fails', () async {
      expect(await openNativeRoutePicker(), isFalse);
      answer((call) async => throw PlatformException(code: 'x'));
      expect(await openNativeRoutePicker(), isFalse);
    });
  });

  group('the "AirPlay and Bluetooth" button', () {
    void iPhone(WidgetTester tester, {bool landscape = false, double? text}) {
      testPlayer.platform = OutputPlatform.ios;
      useDevice(tester, phone, landscape: landscape, textScale: text ?? 1);
      testPlayer.localOutputs.outputsNow = [
        phoneOutput(current: false),
        airPodsOutput(current: true),
      ];
      testPlayer.cast.addDevice(kitchen);
    }

    testWidgets('lies over the native view and is one labelled element', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      iPhone(tester);
      await openPlayOnPicker(tester);
      expect(find.byKey(fakeRoutePickerViewKey), findsOneWidget);
      // The native view covers the whole visible button.
      expect(
        tester.getRect(find.byKey(fakeRoutePickerViewKey)),
        tester.getRect(find.byKey(playOnSystemPickerKey)),
      );
      final size = tester.getSize(find.byKey(playOnSystemPickerKey));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      // One element with the visible label, and none from the native view.
      expect(find.bySemanticsLabel('AirPlay and Bluetooth'), findsOneWidget);
      expect(find.bySemanticsLabel('native view'), findsNothing);
      expect(
        tester.getSemantics(find.byKey(playOnSystemPickerKey)),
        isSemantics(
          label: 'AirPlay and Bluetooth',
          isButton: true,
          hasTapAction: true,
          hasEnabledState: true,
          isEnabled: true,
          hasFocusAction: true,
          isFocusable: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('the accessibility tap asks the native view to open it', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      iPhone(tester);
      await openPlayOnPicker(tester);
      tester.semantics.tap(find.semantics.byLabel('AirPlay and Bluetooth'));
      await tester.pumpAndSettle();
      expect(testPlayer.systemPickerOpens, 1);
      handle.dispose();
    });

    testWidgets('the rows stay the current route, This phone and Cast', (
      tester,
    ) async {
      iPhone(tester);
      await openPlayOnPicker(tester);
      expectRow('AirPods', OutputKind.bluetooth, current: true);
      expectRow('This phone', OutputKind.phoneSpeaker, current: false);
      expectRow('Kitchen', OutputKind.cast, current: false);
    });

    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets('meets the guidelines, ${brightness.name}', (tester) async {
        final handle = tester.ensureSemantics();
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        iPhone(tester);
        await openPlayOnPicker(tester);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }

    testWidgets('holds in landscape at 200 percent text', (tester) async {
      iPhone(tester, landscape: true, text: 2);
      await openPlayOnPicker(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(playOnSystemPickerKey), findsOneWidget);
      await tester.ensureVisible(find.byKey(playOnVolumeKey));
      await tester.pumpAndSettle();
      expect(find.byKey(playOnVolumeKey), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('holds in portrait at 200 percent text', (tester) async {
      iPhone(tester, text: 2);
      await openPlayOnPicker(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(playOnSystemPickerKey), findsOneWidget);
      expect(find.byKey(playOnVolumeKey), findsOneWidget);
    });

    testWidgets('Android shows no such button and no native view', (
      tester,
    ) async {
      useDevice(tester, phone);
      testPlayer.localOutputs.outputsNow = [phoneOutput()];
      await openPlayOnPicker(tester);
      expect(find.byKey(playOnSystemPickerKey), findsNothing);
      expect(find.text('AirPlay and Bluetooth'), findsNothing);
      expect(find.byKey(fakeRoutePickerViewKey), findsNothing);
    });
  });
}

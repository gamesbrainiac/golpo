import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/notification_taps.dart';

import 'shell_harness.dart';

StreamController<void>? _clicks;

/// The stand-in for audio_service's `notificationClicked` stream in the
/// running test: a tap on the media notification or lock-screen card is
/// `add(null)`. Created on first use and closed with the test.
StreamController<void> get notificationClicks {
  var clicks = _clicks;
  if (clicks == null) {
    clicks = _clicks = StreamController<void>.broadcast();
    addTearDown(() async {
      _clicks = null;
      await clicks!.close();
    });
  }
  return clicks;
}

/// The override that feeds [notificationClicks] to the app.
Override notificationClicksOverride() =>
    notificationClicksProvider.overrideWithValue(notificationClicks.stream);

/// Pumps the app with [notificationClicks] connected, unless the test did
/// already.
Future<void> ensureAppWithNotificationTaps(WidgetTester tester) async {
  if (golpoAppPumped) return;
  await pumpGolpoApp(tester, overrides: [notificationClicksOverride()]);
}

/// Taps the body of the media notification and lets the app react.
Future<void> tapNotificationBody(WidgetTester tester) async {
  notificationClicks.add(null);
  await tester.pump();
  await tester.pumpAndSettle();
}

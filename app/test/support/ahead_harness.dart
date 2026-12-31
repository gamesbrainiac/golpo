/// TEST ONLY: the player of `recap_harness.dart` in an app that makes summaries
/// ahead of time, on a device whose charger and network are what the test says.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/summaries_ahead_starter.dart';
import 'package:golpo/features/settings/ai_server/ai_ahead_setting.dart';
import 'package:golpo/platform/quiet_work/quiet_work_conditions.dart';
import 'package:golpo_core/golpo_core.dart';

import 'player_harness.dart';
import 'player_ui_harness.dart';
import 'recap_harness.dart';
import 'shell_harness.dart';

/// At home, and encrypted: over plain http nothing is made ahead of time.
const secureHomeAddress = 'https://192.168.1.20:11434/v1';

/// Charging on an unmetered network while [met].
final class FakeQuietWork implements QuietWorkConditions {
  bool met = true;
  int asked = 0;

  @override
  Future<bool> areMet() async {
    asked++;
    return met;
  }
}

Future<RecapWorld> openAheadPlayer(
  WidgetTester tester,
  FakeQuietWork device, {
  double heard = 2.5,
  bool consent = true,
  String address = secureHomeAddress,
}) {
  recapWorld.moreOverrides.add(
    quietWorkConditionsProvider.overrideWithValue(device),
  );
  wrapAppForThisTest((app) => SummariesAheadStarter(child: app));
  return openRecapPlayer(
    tester,
    heard: heard,
    consent: consent,
    address: address,
  );
}

/// Turns "Prepare while charging" on or off in the settings of the library.
Future<void> turnAhead(WidgetTester tester, {required bool on}) async {
  final store = await appContainer(tester).read(aiAheadStoreProvider.future);
  await store.setBool(summariesAheadSettingKey, on);
  await settleRecap(tester);
}

/// Lets the time pass after which the app looks again.
Future<void> passAheadInterval(WidgetTester tester) async {
  testPlayer.clock.advance(summariesAheadInterval);
  await settleRecap(tester);
}

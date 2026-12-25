import 'package:flutter_test/flutter_test.dart';

import '../support/update_check_harness.dart';

/// Usage: the app starts twice within {24} hours
///
/// Two starts of the open edition on the same stored settings, the second
/// one minute short of [hours] after the first; each start runs the
/// automatic update check against a fake releases API.
Future<void> theAppStartsTwiceWithinHours(
  WidgetTester tester,
  num hours,
) async {
  final world = updateCheckWorld = UpdateCheckWorld();
  world.transport
    ..then(ok(releaseFixture('latest-v1.4.0.json')))
    ..then(ok(releaseFixture('latest-v1.4.0.json')));
  await world.start();
  world.clock.advance(Duration(minutes: (hours * 60).round() - 1));
  await world.start();
}

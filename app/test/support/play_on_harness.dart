import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/output_presentation.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'device_fixtures.dart';
import 'player_ui_harness.dart';

/// The phone, as the platform reports it.
LocalOutput phoneOutput({bool current = true}) => LocalOutput(
  id: 'phone',
  route: OutputRoute.phoneSpeaker,
  isCurrent: current,
);

/// AirPods, as the platform reports them.
LocalOutput airPodsOutput({bool current = false}) => LocalOutput(
  id: 'airpods',
  route: const OutputRoute(kind: OutputKind.bluetooth, name: 'AirPods'),
  isCurrent: current,
);

/// A wired headset, as the platform reports it.
LocalOutput wiredOutput({bool current = false}) => LocalOutput(
  id: 'wired',
  route: const OutputRoute(kind: OutputKind.wiredHeadphones),
  isCurrent: current,
);

/// The Cast speaker "Kitchen" the fake client finds.
const kitchen = FakeCastDevice(id: 'kitchen', name: 'Kitchen');

/// Opens the "Play on" picker through the full-screen player's Output
/// control, unless it is open already.
Future<void> openPlayOnPicker(WidgetTester tester) async {
  if (find.text('Play on').evaluate().isNotEmpty) return;
  await ensurePlayerOpen(tester);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(playerOutputKey));
  await tester.tap(find.byKey(playerOutputKey));
  await tester.pumpAndSettle();
}

/// The row of the choice [id].
Finder playOnRow(String id) => find.byKey(playOnRowKey(id));

/// Finds the row showing [name] (icon, name and kind in one row).
Finder rowNamed(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(InkWell));

/// Expects a row named [name] showing the icon of [kind], current or not.
void expectRow(String name, OutputKind kind, {required bool current}) {
  final row = rowNamed(name);
  expect(row, findsOneWidget, reason: 'row $name');
  expect(
    find.descendant(of: row, matching: find.byIcon(outputKindIcon(kind))),
    findsOneWidget,
    reason: 'icon of $name',
  );
  expect(
    find.descendant(of: row, matching: find.textContaining(kind.displayName)),
    findsOneWidget,
    reason: 'kind of $name',
  );
  expect(
    find.descendant(of: row, matching: find.byIcon(Icons.check_circle)),
    current ? findsOneWidget : findsNothing,
    reason: 'current mark of $name',
  );
}

/// A Bluetooth output named [name], current or not.
LocalOutput bluetoothOutput(String id, String name, {bool current = false}) =>
    LocalOutput(
      id: id,
      route: OutputRoute(kind: OutputKind.bluetooth, name: name),
      isCurrent: current,
    );

/// The phone (current) and [count] - 1 named Bluetooth speakers.
List<LocalOutput> manyOutputs(int count) => [
  phoneOutput(),
  for (var i = 1; i < count; i++) bluetoothOutput('speaker$i', 'Speaker $i'),
];

/// What a Bluetooth output with a name too long for one line is called.
const longOutputName =
    'Living room stereo system with the extra long Bluetooth speaker name';

/// Puts the device in landscape and applies it; the next pump shows it.
void holdPhoneInLandscape(WidgetTester tester) {
  device.landscape = true;
  applyDevice(tester);
}

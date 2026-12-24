// Shared by the steps of features/plugin-management/secret-settings.feature
// (task 3.2 of add-librivox-debrid): the scenario's secret settings, its
// keychain fake, and the checks that a typed key shows up nowhere.
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_secret_row.dart';
import 'package:golpo/features/plugins/host/host_plugin_port.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'device_fixtures.dart';
import 'player_ui_harness.dart';
import 'plugin_ui_harness.dart';
import 'shell_harness.dart';

/// The one value tests type into a key field (and seed as a stored key).
const sentinelKey = 'TEST-KEY';

/// What `debugPrint` said during the test.
final secretTestLog = <String>[];

void _captureLogs() {
  final previous = debugPrint;
  secretTestLog.clear();
  debugPrint = (message, {wrapWidth}) {
    secretTestLog.add(message ?? '');
  };
  addTearDown(() => debugPrint = previous);
}

SettingField secretSetting(String key, String label) => SettingField(
  key: key,
  label: label,
  type: SettingType.secret,
  defaultValue: '',
);

/// Declares two secret settings on the plugin [name].
void declareSecretSettings(
  String name,
  String key1,
  String label1,
  String key2,
  String label2,
) {
  _captureLogs();
  pluginScenario.plugin(name).settings = [
    secretSetting(key1, label1),
    secretSetting(key2, label2),
  ];
}

({ScenarioPlugin plugin, SettingField field}) _find(String label) {
  for (final p in pluginScenario.plugins) {
    for (final f in p.settings) {
      if (f.label == label) return (plugin: p, field: f);
    }
  }
  throw StateError('no secret setting labelled $label');
}

/// Puts [sentinelKey] in the keychain as the value of [key] of [pluginName].
Future<void> seedSecret(String pluginName, String key) async {
  final plugin = pluginScenario.plugin(pluginName);
  final fake = pluginScenario.settingsPort.secrets;
  fake.keychain.seed(fake.itemName(plugin.id, key), sentinelKey);
}

/// The stored key of [key] of [pluginName], as the plugin would read it.
Future<String?> storedSecret(String pluginName, String key) => pluginScenario
    .settingsPort
    .secrets
    .read(pluginScenario.plugin(pluginName).id, key);

/// Whether the keychain holds an entry for [key] of [pluginName].
bool keychainHolds(String pluginName, String key) {
  final fake = pluginScenario.settingsPort.secrets;
  return fake.keychain.items.containsKey(
    fake.itemName(pluginScenario.plugin(pluginName).id, key),
  );
}

Future<void> openSecretScenarioScreen(WidgetTester tester) async {
  if (golpoAppPumped) return;
  final plugin = pluginScenario.plugins.first;
  await openPluginScreen(tester, detailLocationOf(plugin.name));
}

Future<void> _scrollTo(WidgetTester tester, Key key) async {
  await tester.fling(find.byKey(detailListKey), const Offset(0, 5000), 5000);
  await tester.pumpAndSettle();
  await tester.dragUntilVisible(
    find.byKey(key),
    find.byKey(detailListKey),
    const Offset(0, -200),
  );
  await tester.pumpAndSettle();
}

/// Scrolls the row labelled [label] into view.
Future<void> showSecretRow(WidgetTester tester, String label) async {
  await openSecretScenarioScreen(tester);
  await _scrollTo(tester, secretRowKey(_find(label).field.key));
  // The row reads the keychain once it is built.
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pumpAndSettle();
}

/// Opens the sheet of the row labelled [label].
Future<void> openSecretSheet(WidgetTester tester, String label) async {
  await showSecretRow(tester, label);
  expect(secretRowState(tester, label), anyOf('Set', 'Not set'));
  await tester.tap(find.byKey(secretRowKey(_find(label).field.key)));
  await tester.pumpAndSettle();
  expect(find.byKey(secretSheetKey), findsOneWidget);
}

Future<void> typeSecret(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(secretFieldKey), text);
  await tester.pump();
}

Future<void> tapKey(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

/// What the row of [label] shows as its state.
String secretRowState(WidgetTester tester, String label) => tester
    .widget<Text>(
      find.byKey(ValueKey('plugin-secret-state-${_find(label).field.key}')),
    )
    .data!;

SemanticsNode secretRowNode(WidgetTester tester, String label) =>
    tester.getSemantics(find.byKey(secretRowKey(_find(label).field.key)));

String keyOf(String label) => _find(label).field.key;

/// Fails when [sentinelKey] is in any text, any semantics node or any log.
Future<void> expectNoTypedValueAnywhere(WidgetTester tester) async {
  for (final w in tester.widgetList<Text>(find.byType(Text))) {
    expect(
      w.data ?? w.textSpan?.toPlainText() ?? '',
      isNot(contains(sentinelKey)),
    );
  }
  for (final w in tester.widgetList<RichText>(find.byType(RichText))) {
    expect(w.text.toPlainText(), isNot(contains(sentinelKey)));
  }
  final handle = tester.ensureSemantics();
  await tester.pump();
  for (final node in find.semantics.byPredicate((_) => true).evaluate()) {
    for (final s in [node.label, node.value, node.hint, node.tooltip]) {
      expect(s, isNot(contains(sentinelKey)));
    }
  }
  handle.dispose();
  for (final line in secretTestLog) {
    expect(line, isNot(contains(sentinelKey)));
  }
}

/// The semantics node a screen reader focused.
SemanticsNode? secretFocus;

double secretRowHeight(WidgetTester tester, String label) =>
    tester.getSize(find.byKey(secretRowKey(_find(label).field.key))).height;

/// At [scale] times the text size nothing overflows, the row is still tall
/// enough and still opens the sheet with its buttons reachable.
Future<void> expectSecretRowUsableAtScale(
  WidgetTester tester,
  String label,
  double scale,
) async {
  device.textScale = scale;
  applyDevice(tester);
  await tester.pumpAndSettle();
  await showSecretRow(tester, label);
  expect(tester.takeException(), isNull);
  expect(secretRowHeight(tester, label), greaterThanOrEqualTo(44));
  await tester.tap(find.byKey(secretRowKey(_find(label).field.key)));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  await tester.ensureVisible(find.byKey(secretSaveKey));
  expect(find.byKey(secretSaveKey), findsOneWidget);
  expect(find.byKey(secretCancelKey), findsOneWidget);
  expect(tester.takeException(), isNull);
  releaseScreenReader();
}

// ---------------------------------------------------------------------------
// The real host behind the removal and update scenarios.

SecretWipeWorld? _wipeWorld;

/// The real plugin host the wipe scenarios run on. It is built when the
/// scenario first needs it from what the Given steps put in the scenario:
/// the plugin [name] with the secret settings it declares and the keys the
/// scenario's keychain holds, each installed and stored (as [sentinelKey])
/// in a real [PluginHost] on a scratch device, so removal and update run
/// the host's own wiring, not a fake.
Future<SecretWipeWorld> wipeWorldOf(WidgetTester tester, String name) async {
  final existing = _wipeWorld;
  if (existing != null) return existing;
  final plugin = pluginScenario.plugin(name);
  final declared = {for (final f in plugin.settings) f.key: f.label};
  final set = [
    for (final f in plugin.settings)
      if (keychainHolds(name, f.key)) f.key,
  ];
  final world = await tester.runAsync(() async {
    final w = await SecretWipeWorld.start();
    await w.install(declared);
    for (final key in set) {
      await w.setSecret(key, sentinelKey);
    }
    return w;
  });
  _wipeWorld = world!;
  addTearDown(() async {
    _wipeWorld = null;
    await tester.runAsync(world.close);
  });
  // The keys the scenario says are set are really in the host's keychain.
  expect(world.keychainItems(), hasLength(set.length));
  return world;
}

/// The app's port over the real host, as the Plugins screens use it.
HostPluginPort wipePortOf(SecretWipeWorld world) =>
    HostPluginPort(world.host, storeSafe: false);

/// The scenario plugin's secret setting keys.
List<String> declaredSecretKeys(String name) => [
  for (final f in pluginScenario.plugin(name).settings) f.key,
];

/// The keys and labels the scenario plugin declares.
Map<String, String> declaredSecrets(String name) => {
  for (final f in pluginScenario.plugin(name).settings) f.key: f.label,
};

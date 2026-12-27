import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the signed-in plugin {'Example Books'} has a stored key and changed settings
Future<void> theSignedinPluginHasAStoredKeyAndChangedSettings(
  WidgetTester tester,
  String param1,
) async {
  final plugin = pluginScenario.plugin(param1)
    ..account = signedInSnapshot('Ada', 120, 7, const Duration(minutes: 5))
    ..settings = [
      enumSetting('region'),
      SettingField(
        key: 'apiKey',
        label: 'API key',
        type: SettingType.secret,
        defaultValue: '',
      ),
    ];
  final port = pluginScenario.settingsPort;
  await port.writeSetting(plugin.id, 'region', 'uk');
  await port.writeSecret(plugin.id, 'apiKey', 'stored-key-0123456789');
  expect(await port.isSecretSet(plugin.id, 'apiKey'), isTrue);
}

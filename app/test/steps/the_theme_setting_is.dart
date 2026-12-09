import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the theme setting is {'System'}
Future<void> theThemeSettingIs(WidgetTester tester, String setting) async {
  await themeStore().save(themeModeNamed(setting));
  await pumpGolpoApp(tester);
}

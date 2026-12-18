// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-management', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_manifest_install_failed_with_the_message.dart';
import './../../../steps/a_screen_reader_focuses_the_manifest_error_message.dart';
import './../../../steps/it_announces_the_message_text_and_the_retry_action.dart';

void main() {
  group('''Manifest link install errors on screen''', () {
    testWidgets('''Manifest link entry is accessible''', (tester) async {
      await theManifestInstallFailedWithTheMessage(
        tester,
        'The plugin file named in this manifest was not found next to it',
      );
      await aScreenReaderFocusesTheManifestErrorMessage(tester);
      await itAnnouncesTheMessageTextAndTheRetryAction(tester);
    }, tags: ['wip']);
  });
}

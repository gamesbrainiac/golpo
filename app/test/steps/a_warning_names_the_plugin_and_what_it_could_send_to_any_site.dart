import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_any_website_dialog.dart';

/// Usage: a warning names the plugin and what it could send to any site
Future<void> aWarningNamesThePluginAndWhatItCouldSendToAnySite(
  WidgetTester tester,
) async {
  for (final text in [
    'Let Cloud Library contact any website?',
    'Cloud Library can then send what you type into it, including keys you '
        'enter, to any site. Golpo does not check those sites.',
    'Allow this only for a plugin you trust.',
  ]) {
    expect(
      find.descendant(
        of: find.byKey(anyWebsiteDialogKey),
        matching: find.text(text),
      ),
      findsOneWidget,
      reason: text,
    );
  }
}

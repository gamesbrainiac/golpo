// "Report a problem with this plugin" on the plugin detail screen
// (open-store-plugins task 7.2): the smallest phone at 200% text, by keyboard
// and by screen reader, with and without a browser.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/detail/plugin_report_address.dart';
import 'package:golpo/features/plugins/detail/plugin_report_section.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/device_fixtures.dart';
import '../../../support/plugin_report_harness.dart';
import '../../../theme/font_loader.dart';

const _name = 'Example Books';

void _smallPhone(WidgetTester tester, {bool dark = false}) {
  tester.platformDispatcher.platformBrightnessTestValue = dark
      ? Brightness.dark
      : Brightness.light;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  device
    ..sizeOverride = const Size(320, 640)
    ..textScale = 2;
  applyDevice(tester);
}

Future<void> _guidelines(WidgetTester tester, {bool contrast = true}) async {
  expect(tester.takeException(), isNull);
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  if (contrast) {
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  }
}

Future<void> _golden(String name, {required bool dark}) => expectLater(
  find.byType(MaterialApp).first,
  matchesGoldenFile('../goldens/report_${name}_${dark ? 'dark' : 'light'}.png'),
);

/// Moves the keyboard focus with Tab until it is inside [target].
Future<void> _tabTo(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 60; i++) {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused != null &&
        find
            .descendant(
              of: target,
              matching: find.byElementPredicate((e) => e == focused),
              matchRoot: true,
            )
            .evaluate()
            .isNotEmpty) {
      return;
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
  }
  fail('Tab never reaches $target');
}

void main() {
  setUpAll(loadGolpoFonts);

  for (final dark in [true, false]) {
    final theme = dark ? 'dark' : 'light';

    testWidgets(
      'sheet and button at 320 points and 200% text, $theme',
      tags: ['golden'],
      (tester) async {
        final handle = tester.ensureSemantics();
        _smallPhone(tester, dark: dark);
        await tapReport(tester, _name);
        await _guidelines(tester);
        await _golden('sheet', dark: dark);
        await tester.ensureVisible(find.byKey(externalLinkOpenKey));
        await tester.pumpAndSettle();
        await _guidelines(tester, contrast: false);
        await _golden('sheet_end', dark: dark);
        await answerReportSheet(tester, externalLinkCancelKey);
        await tester.ensureVisible(find.text(reportHint));
        await tester.pumpAndSettle();
        await _guidelines(tester, contrast: false);
        await _golden('button', dark: dark);
        handle.dispose();
      },
    );

    testWidgets(
      'no browser, at 320 points and 200% text, $theme',
      tags: ['golden'],
      (tester) async {
        final handle = tester.ensureSemantics();
        _smallPhone(tester, dark: dark);
        reportRig.hasBrowser = false;
        await tapReport(tester, _name);
        await answerReportSheet(tester, externalLinkOpenKey);
        await _guidelines(tester, contrast: false);
        expect(find.byKey(detailReportPageKey).hitTestable(), findsOneWidget);
        await _golden('no_browser', dark: dark);
        handle.dispose();
      },
    );
  }

  testWidgets('the sheet says what is public, needed and sent, and nothing '
      'about a book', (tester) async {
    await tapReport(tester, _name);
    expect(find.text(reportSheetText), findsOneWidget);
    expect(reportSheetText, contains('public'));
    expect(reportSheetText, contains('needs a GitHub account'));
    expect(find.textContaining('comes from the book'), findsNothing);
    expect(find.text('Site: github.com'), findsOneWidget);
    // Exactly the shown address is opened.
    final shown = shownReportAddress(tester);
    await answerReportSheet(tester, externalLinkOpenKey);
    expect(reportRig.launched, [shown]);
    expect(find.byKey(detailReportFailedKey), findsNothing);
  });

  testWidgets('without a browser the message stays, is announced, and goes '
      'away with the next try', (tester) async {
    final handle = tester.ensureSemantics();
    reportRig.hasBrowser = false;
    await tapReport(tester, _name);
    await answerReportSheet(tester, externalLinkOpenKey);
    expect(find.byType(SnackBar), findsNothing);
    expect(
      tester.getSemantics(find.text(reportFailedTitle)),
      isSemantics(
        isLiveRegion: true,
        label: '$reportFailedTitle\n$reportFailedText',
      ),
    );
    expect(
      tester.widget<SelectableText>(find.byKey(detailReportPageKey)).data,
      pluginReportPage,
    );

    // It is still there after scrolling to the top and back.
    await tester.drag(find.byKey(detailListKey), const Offset(0, 5000));
    await tester.pumpAndSettle();
    await scrollToReport(tester);
    expect(find.byKey(detailReportFailedKey), findsOneWidget);

    reportRig.hasBrowser = true;
    await tester.tap(find.byKey(detailReportKey));
    await tester.pumpAndSettle();
    await answerReportSheet(tester, externalLinkOpenKey);
    expect(reportRig.launched, hasLength(1));
    expect(find.byKey(detailReportFailedKey), findsNothing);
    handle.dispose();
  });

  testWidgets('works with the keyboard alone', (tester) async {
    await tapReport(tester, _name);
    // Escape closes the sheet and opens nothing.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(externalLinkAddressKey), findsNothing);
    expect(reportRig.launched, isEmpty);

    await _tabTo(tester, find.byKey(detailReportKey));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await _tabTo(tester, find.byKey(externalLinkOpenKey));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(reportRig.launched, hasLength(1));
  });

  testWidgets('a screen reader opens the sheet and reads it in order', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tapReport(tester, _name);
    await answerReportSheet(tester, externalLinkCancelKey);
    tester.semantics.tap(find.semantics.byLabel(reportSpoken));
    await tester.pumpAndSettle();
    final labels = [
      for (final n in tester.semantics.simulatedAccessibilityTraversal())
        if (n.label.isNotEmpty) n.label else n.value,
    ];
    var from = 0;
    for (final part in [
      'Open this link?',
      reportSheetText,
      pluginReportPage,
      'Site: github.com',
      'Cancel',
      'Open',
    ]) {
      final at = labels.indexWhere((l) => l.contains(part), from);
      expect(at, isNonNegative, reason: '"$part" after $from in $labels');
      from = at + 1;
    }
    handle.dispose();
  });

  test('no text of the report names another way to get the app', () {
    for (final text in [
      reportHint,
      reportSheetText,
      reportFailedText,
      pluginReportPage,
      '${pluginReportAddress(name: _name, version: '1.2.0')}',
    ]) {
      expect(
        text.toLowerCase(),
        isNot(matches(RegExp('edition|release|store|apk|download|install'))),
      );
    }
  });
}

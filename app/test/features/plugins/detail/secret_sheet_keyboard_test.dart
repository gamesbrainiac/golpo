// The secret key sheet with the on-screen keyboard open (task 6.1 of
// add-librivox-debrid): on a Galaxy Tab S8 in landscape the sheet was blank
// while the keyboard was open. The title, the hint, the field and every
// button must stay above the keyboard; the content scrolls when it cannot
// all fit.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_secret_row.dart';
import 'package:golpo/features/plugins/detail/plugin_settings_text.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/device_fixtures.dart';
import '../../../support/secret_settings_harness.dart';

const _torbox = 'TorBox API key';
const _other = 'Premiumize API key';

Future<void> _openWithKeyboard(
  WidgetTester tester, {
  required Size size,
  required double keyboard,
  required bool isSet,
  double textScale = 1,
}) async {
  declareSecretSettings('LibriVox', 'torboxApiKey', _torbox, 'p', _other);
  if (isSet) await seedSecret('LibriVox', 'torboxApiKey');
  device
    ..sizeOverride = size
    ..textScale = textScale;
  applyDevice(tester);
  await openSecretSheet(tester, _torbox);
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void _expectAboveKeyboard(
  WidgetTester tester,
  Finder finder,
  double visibleBottom,
) {
  expect(finder, findsOneWidget);
  final rect = tester.getRect(finder);
  expect(rect.top, greaterThanOrEqualTo(0), reason: '$finder top');
  expect(
    rect.bottom,
    lessThanOrEqualTo(visibleBottom + 0.5),
    reason:
        '$finder is behind the keyboard (bottom ${rect.bottom} > '
        '$visibleBottom)',
  );
}

Future<void> _expectAllVisible(
  WidgetTester tester, {
  required double visibleBottom,
  required bool isSet,
  bool scroll = false,
}) async {
  final finders = [
    find.descendant(
      of: find.byKey(secretSheetKey),
      matching: find.text(_torbox),
    ),
    find.text(secretSheetHint(isSet)),
    find.byKey(secretFieldKey),
    find.byKey(secretCancelKey),
    find.byKey(secretSaveKey),
    if (isSet) find.byKey(secretRemoveKey),
  ];
  for (final f in finders) {
    if (scroll) {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
    }
    _expectAboveKeyboard(tester, f, visibleBottom);
  }
  expect(tester.takeException(), isNull);
}

void main() {
  const tablet = Size(1205, 753);
  const phone = Size(360, 780);

  for (final isSet in [false, true]) {
    final what = isSet ? 'key set' : 'key not set';
    testWidgets('tablet landscape, keyboard 400: everything above it ($what)', (
      tester,
    ) async {
      await _openWithKeyboard(
        tester,
        size: tablet,
        keyboard: 400,
        isSet: isSet,
      );
      await _expectAllVisible(
        tester,
        visibleBottom: tablet.height - 400,
        isSet: isSet,
      );
    });

    testWidgets('phone portrait, keyboard 300: everything above it ($what)', (
      tester,
    ) async {
      await _openWithKeyboard(tester, size: phone, keyboard: 300, isSet: isSet);
      await _expectAllVisible(
        tester,
        visibleBottom: phone.height - 300,
        isSet: isSet,
      );
    });

    testWidgets('200% text, tablet and phone: reachable by scrolling ($what)', (
      tester,
    ) async {
      await _openWithKeyboard(
        tester,
        size: phone,
        keyboard: 300,
        isSet: isSet,
        textScale: 2,
      );
      await _expectAllVisible(
        tester,
        visibleBottom: phone.height - 300,
        isSet: isSet,
        scroll: true,
      );
    });

    testWidgets('200% text, tablet landscape ($what)', (tester) async {
      await _openWithKeyboard(
        tester,
        size: tablet,
        keyboard: 400,
        isSet: isSet,
        textScale: 2,
      );
      await _expectAllVisible(
        tester,
        visibleBottom: tablet.height - 400,
        isSet: isSet,
        scroll: true,
      );
    });
  }
}

// The secret row and sheet on a plugin's detail screen (task 3.2 of
// add-librivox-debrid; spec "Secret setting rows"). Every test types the
// one value `TEST-KEY` and then checks that it is in no Text, no semantics
// node, no log line and no golden.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_secret_row.dart';
import 'package:golpo/features/plugins/detail/plugin_settings_text.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/secret_settings_harness.dart';

const _torbox = 'TorBox API key';
const _premiumize = 'Premiumize API key';

Future<void> _open(
  WidgetTester tester, {
  bool torboxSet = false,
  bool premiumizeSet = false,
}) async {
  declareSecretSettings(
    'LibriVox',
    'torboxApiKey',
    _torbox,
    'premiumizeApiKey',
    _premiumize,
  );
  if (torboxSet) await seedSecret('LibriVox', 'torboxApiKey');
  if (premiumizeSet) await seedSecret('LibriVox', 'premiumizeApiKey');
  await openSecretScenarioScreen(tester);
  await showSecretRow(tester, _torbox);
}

TextField _field(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(secretFieldKey));

void main() {
  testWidgets('a key that is not set shows Not set and offers Save', (
    tester,
  ) async {
    await _open(tester);
    expect(secretRowState(tester, _torbox), 'Not set');
    await openSecretSheet(tester, _torbox);
    expect(
      find.descendant(
        of: find.byKey(secretSaveKey),
        matching: find.text('Save'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(secretRemoveKey), findsNothing);
  });

  testWidgets('set: the pasted key is trimmed, stored, and shown nowhere', (
    tester,
  ) async {
    await _open(tester);
    await openSecretSheet(tester, _torbox);
    await typeSecret(tester, '  $sentinelKey \n');
    await expectNoTypedValueAnywhere(tester);
    await tapKey(tester, secretSaveKey);
    expect(find.byKey(secretSheetKey), findsNothing);
    expect(secretRowState(tester, _torbox), 'Set');
    expect(await storedSecret('LibriVox', 'torboxApiKey'), sentinelKey);
    expect(keychainHolds('LibriVox', 'premiumizeApiKey'), isFalse);
    await expectNoTypedValueAnywhere(tester);
  });

  testWidgets('masked: obscured, no learning, no autofill, never pre-filled', (
    tester,
  ) async {
    await _open(tester, torboxSet: true);
    expect(secretRowState(tester, _torbox), 'Set');
    await openSecretSheet(tester, _torbox);
    final field = _field(tester);
    expect(field.controller!.text, isEmpty);
    expect(field.obscureText, isTrue);
    expect(field.autocorrect, isFalse);
    expect(field.enableSuggestions, isFalse);
    expect(field.enableIMEPersonalizedLearning, isFalse);
    expect(field.autofillHints, isNull);
    expect(field.keyboardType, TextInputType.visiblePassword);
    // Typed text is dots on screen.
    await typeSecret(tester, sentinelKey);
    await expectNoTypedValueAnywhere(tester);
  });

  testWidgets('replace: starts empty, overwrites the stored key', (
    tester,
  ) async {
    await _open(tester, torboxSet: true);
    await openSecretSheet(tester, _torbox);
    expect(
      find.descendant(
        of: find.byKey(secretSaveKey),
        matching: find.text('Replace'),
      ),
      findsOneWidget,
    );
    await typeSecret(tester, 'NEW-TEST-KEY');
    await tapKey(tester, secretSaveKey);
    expect(await storedSecret('LibriVox', 'torboxApiKey'), 'NEW-TEST-KEY');
    expect(secretRowState(tester, _torbox), 'Set');
  });

  testWidgets('remove: asks first, says downloads keep the key, then deletes', (
    tester,
  ) async {
    await _open(tester, premiumizeSet: true);
    await openSecretSheet(tester, _premiumize);
    await tapKey(tester, secretRemoveKey);
    expect(find.text(secretRemoveBody), findsOneWidget);
    expect(keychainHolds('LibriVox', 'premiumizeApiKey'), isTrue);
    await tapKey(tester, secretRemoveConfirmKey);
    expect(keychainHolds('LibriVox', 'premiumizeApiKey'), isFalse);
    expect(secretRowState(tester, _premiumize), 'Not set');
  });

  testWidgets('remove: cancelling the confirmation keeps the key', (
    tester,
  ) async {
    await _open(tester, premiumizeSet: true);
    await openSecretSheet(tester, _premiumize);
    await tapKey(tester, secretRemoveKey);
    await tapKey(tester, secretRemoveCancelKey);
    expect(keychainHolds('LibriVox', 'premiumizeApiKey'), isTrue);
  });

  testWidgets('blank: empty and all-space values are refused', (tester) async {
    await _open(tester);
    await openSecretSheet(tester, _torbox);
    await tapKey(tester, secretSaveKey);
    expect(
      tester.widget<Text>(find.byKey(secretErrorKey)).data,
      secretBlankText,
    );
    await typeSecret(tester, '   ');
    await tapKey(tester, secretSaveKey);
    expect(
      tester.widget<Text>(find.byKey(secretErrorKey)).data,
      secretBlankText,
    );
    expect(find.byKey(secretSheetKey), findsOneWidget);
    expect(keychainHolds('LibriVox', 'torboxApiKey'), isFalse);
  });

  testWidgets('too long: refused with host text, nothing stored', (
    tester,
  ) async {
    await _open(tester);
    await openSecretSheet(tester, _torbox);
    await typeSecret(tester, 'K' * 1025);
    await tapKey(tester, secretSaveKey);
    expect(
      tester.widget<Text>(find.byKey(secretErrorKey)).data,
      secretTooLongText,
    );
    expect(keychainHolds('LibriVox', 'torboxApiKey'), isFalse);
  });

  testWidgets('a locked keychain says so and keeps the sheet and old key', (
    tester,
  ) async {
    await _open(tester, torboxSet: true);
    await openSecretSheet(tester, _torbox);
    pluginScenario.settingsPort.secrets.keychain.failNext(
      SecureStoreOperation.write,
      SecureStoreFailure.unavailable,
    );
    await typeSecret(tester, sentinelKey);
    await tapKey(tester, secretSaveKey);
    final error = tester.widget<Text>(find.byKey(secretErrorKey)).data!;
    expect(error, secretKeychainText);
    expect(error, isNot(contains(sentinelKey)));
    expect(find.byKey(secretSheetKey), findsOneWidget);
    await expectNoTypedValueAnywhere(tester);
  });

  testWidgets('cancel clears the field; reopening it is empty', (tester) async {
    await _open(tester);
    await openSecretSheet(tester, _torbox);
    await typeSecret(tester, sentinelKey);
    await tapKey(tester, secretCancelKey);
    expect(keychainHolds('LibriVox', 'torboxApiKey'), isFalse);
    await openSecretSheet(tester, _torbox);
    expect(_field(tester).controller!.text, isEmpty);
  });

  testWidgets('the row announces label and state, never the value', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _open(tester, torboxSet: true);
    final node = secretRowNode(tester, _torbox);
    expect(node.label, 'TorBox API key, Set');
    expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
    expect(secretRowHeight(tester, _torbox), greaterThanOrEqualTo(44));
    await expectNoTypedValueAnywhere(tester);
    handle.dispose();
  });

  testWidgets('200% text: no overflow, row and sheet stay usable', (
    tester,
  ) async {
    await _open(tester, torboxSet: true);
    await expectSecretRowUsableAtScale(tester, _torbox, 2);
    expect(find.byKey(secretRemoveKey), findsOneWidget);
    await tester.ensureVisible(find.byKey(secretRemoveKey));
    expect(tester.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'golden: the sheet with a typed key shows dots only (${dark ? 'dark' : 'light'})',
      tags: ['golden'],
      (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        useDevice(tester, phone);
        await _open(tester, torboxSet: true);
        await openSecretSheet(tester, _torbox);
        await typeSecret(tester, sentinelKey);
        await expectNoTypedValueAnywhere(tester);
        await expectLater(
          find.byType(MaterialApp).first,
          matchesGoldenFile(
            'goldens/secret_sheet_${dark ? 'dark' : 'light'}.png',
          ),
        );
      },
    );
  }
}

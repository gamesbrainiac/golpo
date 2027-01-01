// The switch "Prepare while charging" on the page of the AI server
// (add-book-summaries task 4.2).
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_ahead_section.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/ai_server_harness.dart';
import '../../../support/player_ui_harness.dart' show appContainer;

const _secureAddress = 'https://ai.example/v1';

void main() {
  late AiServerLab lab;
  setUp(() async => lab = await AiServerLab.start());

  bool? stored() =>
      AiSourceList.fromStored(lab.settings.values[aiSourcesSettingKey])
          ?.entries
          .single
          .isPreparing;

  testWidgets('is not there without a server', (tester) async {
    await openAiServerScreen(tester, lab);
    expect(find.byKey(aiAheadSwitchKey), findsNothing);
  });

  testWidgets('is off, and is kept when it is turned on and off', (
    tester,
  ) async {
    await seedAiServer(lab.store, address: _secureAddress);
    await openAiServerScreen(tester, lab);
    Switch shown() => tester.widget<Switch>(
      find.descendant(
        of: find.byKey(aiAheadSwitchKey),
        matching: find.byType(Switch),
      ),
    );
    expect(shown().value, isFalse);
    expect(stored(), isFalse);
    await tapAi(tester, aiAheadSwitchKey);
    expect(shown().value, isTrue);
    expect(stored(), isTrue);
    await tapAi(tester, aiAheadSwitchKey);
    expect(shown().value, isFalse);
    expect(stored(), isFalse);
    expect(lab.connected, isEmpty);
  });

  testWidgets(
    'says what to expect',
    (tester) async {
      await seedAiServer(lab.store, address: _secureAddress);
      await openAiServerScreen(tester, lab);
      expect(find.text(aiAheadExplanation(null)), findsOneWidget);
      expect(find.text(aiAheadLimits(defaultTargetPlatform)), findsOneWidget);
      expect(
        aiAheadLimits(defaultTargetPlatform),
        contains(
          defaultTargetPlatform == TargetPlatform.iOS ? 'iOS' : 'Android',
        ),
      );
      expect(find.text(aiAheadNeedsHttps), findsNothing);
      expect(
        aiAheadLimits(defaultTargetPlatform).contains('"Test connection"'),
        defaultTargetPlatform == TargetPlatform.iOS,
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('cannot be turned on with an http address, and says why', (
    tester,
  ) async {
    await seedAiServer(lab.store);
    await openAiServerScreen(tester, lab);
    expect(find.text(aiAheadNeedsHttps), findsOneWidget);
    await tapAi(tester, aiAheadSwitchKey);
    expect(stored(), isFalse);
    // One that is on all the same can be turned off.
    await appContainer(tester)
        .read(aiServerProvider.notifier)
        .setPreparing(firstAiSourceId, on: true);
    await tester.pumpAndSettle();
    expect(stored(), isTrue);
    await tapAi(tester, aiAheadSwitchKey);
    expect(stored(), isFalse);
  });

  testWidgets('works with a company, and says that it may be charged', (
    tester,
  ) async {
    await seedAiServer(lab.store, address: AiCompany.openAi.baseAddress);
    await openAiServerScreen(tester, lab);
    final said = aiAheadExplanation(AiCompany.openAi);
    expect(said, allOf(contains('OpenAI'), contains('charge your account')));
    expect(find.text(said), findsOneWidget);
    await tapAi(tester, aiAheadSwitchKey);
    expect(stored(), isTrue);
  });

  testWidgets('a screen reader hears one switch', (tester) async {
    final handle = tester.ensureSemantics();
    await seedAiServer(lab.store, address: _secureAddress);
    await openAiServerScreen(tester, lab);
    await tester.ensureVisible(find.byKey(aiAheadSwitchKey));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.byKey(aiAheadSwitchKey)),
      matchesSemantics(
        label: aiAheadTitle,
        hasToggledState: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    handle.dispose();
  });
}

// The switch "Prepare while charging" on the page of the AI server
// (add-book-summaries task 4.2).
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_ahead_section.dart';
import 'package:golpo/features/settings/ai_server/ai_ahead_setting.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/ai_server_harness.dart';
import '../../../support/player_ui_harness.dart';

void main() {
  late AiServerLab lab;
  setUp(() async => lab = await AiServerLab.start());

  Future<String?> stored(WidgetTester tester) async =>
      (await appContainer(tester).read(aiAheadStoreProvider.future))
          .getString(summariesAheadSettingKey);

  testWidgets('is not there without a server', (tester) async {
    await openAiServerScreen(tester, lab);
    expect(find.byKey(aiAheadSwitchKey), findsNothing);
  });

  testWidgets('is off, and is kept when it is turned on and off', (
    tester,
  ) async {
    await seedAiServer(lab.store);
    await openAiServerScreen(tester, lab);
    Switch shown() => tester.widget<Switch>(
      find.descendant(
        of: find.byKey(aiAheadSwitchKey),
        matching: find.byType(Switch),
      ),
    );
    expect(shown().value, isFalse);
    expect(await stored(tester), isNull);
    await tapAi(tester, aiAheadSwitchKey);
    expect(shown().value, isTrue);
    expect(await stored(tester), 'true');
    await tapAi(tester, aiAheadSwitchKey);
    expect(shown().value, isFalse);
    expect(await stored(tester), 'false');
    expect(lab.connected, isEmpty);
  });

  testWidgets(
    'says what to expect, and warns beside an http address',
    (tester) async {
      await seedAiServer(lab.store);
      await openAiServerScreen(tester, lab);
      expect(find.text(aiAheadExplanation), findsOneWidget);
      expect(find.text(aiAheadLimits(defaultTargetPlatform)), findsOneWidget);
      expect(
        aiAheadLimits(defaultTargetPlatform),
        contains(
          defaultTargetPlatform == TargetPlatform.iOS ? 'iOS' : 'Android',
        ),
      );
      expect(find.text(aiAheadPlainHttp), findsOneWidget);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('has no such warning for https', (tester) async {
    await seedAiServer(lab.store, address: 'https://ai.example/v1');
    await openAiServerScreen(tester, lab);
    expect(find.byKey(aiAheadSwitchKey), findsOneWidget);
    expect(find.text(aiAheadPlainHttp), findsNothing);
  });

  testWidgets('a screen reader hears one switch', (tester) async {
    final handle = tester.ensureSemantics();
    await seedAiServer(lab.store);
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

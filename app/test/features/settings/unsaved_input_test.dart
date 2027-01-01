// The question before typed input is dropped (settings-overview design D7).
// What the feature file says is not repeated here.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/settings_screen.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/unsaved_input.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/ai_server_harness.dart';
import '../../support/device_fixtures.dart';
import '../../support/fake_ai_connector.dart';
import '../../support/player_ui_harness.dart';
import '../../support/real_font_harness.dart';
import '../../support/settings_section.dart';
import '../../support/shell_harness.dart';
import '../../support/unsaved_input_harness.dart';

const _android = TargetPlatformVariant({TargetPlatform.android});
const _iphone = TargetPlatformVariant({TargetPlatform.iOS});

final _ai = settingsPage(SettingsSection.aiSummaries);
final _addPage = find.byType(AiSourceScreen);

GoRouter _router(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).first));

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.tap(what);
  await tester.pumpAndSettle();
}

/// The page for a new source, over the one of the only source, with an
/// address typed in it.
Future<void> _openTypedAddPage(WidgetTester tester) async {
  await openTypedAiPage(tester, saved: true);
  await goTo(tester, aiSourceAddLocation);
  expect(_addPage, findsOneWidget);
  await typeAi(tester, address: typedAddress);
}

void main() {
  setUpAll(useRealFonts);

  group('going back', () {
    testWidgets('the button asks, and leaves once', (tester) async {
      useDevice(tester, phone);
      await openTypedAiPage(tester, token: typedToken);
      await _tap(tester, find.byKey(aiServerBackKey));
      await answerUnsaved(tester, leave: false);
      expectTyped(tester, token: typedToken);
      await _tap(tester, find.byKey(aiServerBackKey));
      await answerUnsaved(tester, leave: true);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(_router(tester).state.matchedLocation, AppRoutes.settings);
      await goBackInSystem(tester);
      expect(screenHeading('Library'), findsOneWidget);
    });

    testWidgets('Back on the question and a tap beside it keep editing', (
      tester,
    ) async {
      useDevice(tester, phone);
      await openTypedAiPage(tester, token: typedToken);
      await goBackInSystem(tester);
      await goBackInSystem(tester);
      expect(unsavedQuestion, findsNothing);
      expectTyped(tester, token: typedToken);
      await goBackInSystem(tester);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(unsavedQuestion, findsNothing);
      expectTyped(tester, token: typedToken);
    });

    testWidgets('beside the list it leaves Settings, without the input', (
      tester,
    ) async {
      useDevice(tester, tablet, landscape: true);
      await openTypedAiPage(tester, token: typedToken);
      await goBackInSystem(tester);
      await answerUnsaved(tester, leave: false);
      expectTyped(tester, token: typedToken);
      await goBackInSystem(tester);
      await answerUnsaved(tester, leave: true);
      expect(screenHeading('Library'), findsOneWidget);
      await _tap(tester, navDestination('Settings'));
      expect(openSettingsRows(tester), [SettingsSection.aiSummaries]);
      expectTyped(tester);
    });

    testWidgets('from the page of a new source leads to the page below', (
      tester,
    ) async {
      useDevice(tester, phone);
      await _openTypedAddPage(tester);
      await goBackInSystem(tester);
      await answerUnsaved(tester, leave: true);
      expect(_addPage, findsNothing);
      expectTyped(tester, address: homeAddress);
    });

    testWidgets('the predictive gesture asks and does not pull the page away', (
      tester,
    ) async {
      useDevice(tester, phone);
      await openTypedAiPage(tester, token: typedToken);
      Future<void> send(String method, [Object? arguments]) async {
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'flutter/backgesture',
          const StandardMethodCodec().encodeMethodCall(
            MethodCall(method, arguments),
          ),
          (_) {},
        );
        await tester.pump();
      }

      Future<void> gesture() async {
        final place = tester.getRect(_ai);
        await send('startBackGesture', {
          'touchOffset': [5.0, 300.0],
          'progress': 0.0,
          'swipeEdge': 0,
        });
        await send('updateBackGestureProgress', {
          'x': 200.0,
          'y': 300.0,
          'progress': 0.5,
          'swipeEdge': 0,
        });
        expect(tester.getRect(_ai), place);
        await send('commitBackGesture');
        await tester.pumpAndSettle();
      }

      await gesture();
      await answerUnsaved(tester, leave: false);
      expectTyped(tester, token: typedToken);
      await gesture();
      await answerUnsaved(tester, leave: true);
      expect(_ai, findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(systemPops, isEmpty);
    }, variant: _android);

    testWidgets('the swipe asks and does not pull the page away', (
      tester,
    ) async {
      useDevice(tester, phone);
      await openTypedAiPage(tester, token: typedToken);
      // How far the page followed the finger.
      var swiped = 0.0;
      Future<void> swipe(double distance) async {
        final place = tester.getRect(_ai);
        final finger = await tester.startGesture(Offset(place.left + 5, 600));
        for (var i = 0; i < 10; i++) {
          await finger.moveBy(Offset(distance / 10, 0));
          await tester.pump();
        }
        swiped = tester.getRect(_ai).left - place.left;
        await finger.up();
        await tester.pumpAndSettle();
      }

      await swipe(100);
      expect(unsavedQuestion, findsNothing);
      await swipe(300);
      expect(swiped, 0);
      await answerUnsaved(tester, leave: false);
      expectTyped(tester, token: typedToken);
      // Nothing to lose: the system's own swipe.
      await typeAi(tester, token: '');
      await swipe(300);
      expect(unsavedQuestion, findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(swiped, greaterThan(100));
    }, variant: _iphone);

    testWidgets('the swipe asks on a page below a section, beside the list, '
        'and does nothing on its first page', (tester) async {
      useDevice(tester, tablet, landscape: true);
      await openTypedAiPage(tester, saved: true, address: typedAddress);
      Future<void> swipe() async {
        final left = tester.getRect(find.byType(SettingsScreen)).right;
        await tester.dragFrom(Offset(left + 5, 400), const Offset(600, 0));
        await tester.pumpAndSettle();
      }

      await swipe();
      expect(unsavedQuestion, findsNothing);
      expectTyped(tester, address: typedAddress);
      await typeAi(tester, address: homeAddress);
      await goTo(tester, aiSourceAddLocation);
      await typeAi(tester, token: typedToken);
      await swipe();
      await answerUnsaved(tester, leave: true);
      expect(_addPage, findsNothing);
      expect(_ai, findsOneWidget);
    }, variant: _iphone);
  });

  group('beside the list', () {
    testWidgets('a row opens its page also from a page below a section', (
      tester,
    ) async {
      useDevice(tester, tablet, landscape: true);
      await _openTypedAddPage(tester);
      final row = settingsRow(SettingsSection.downloads);
      await _tap(tester, row);
      await answerUnsaved(tester, leave: false);
      expectTyped(tester, address: typedAddress);
      await _tap(tester, row);
      await answerUnsaved(tester, leave: true);
      expect(settingsPage(SettingsSection.downloads), findsOneWidget);
    });

    testWidgets('the row of the open page leaves nothing, so nothing asks', (
      tester,
    ) async {
      useDevice(tester, tablet, landscape: true);
      await openTypedAiPage(tester, token: typedToken);
      await _tap(tester, settingsRow(SettingsSection.aiSummaries));
      expect(unsavedQuestion, findsNothing);
      expectTyped(tester, token: typedToken);
    });
  });

  testWidgets('a second tap on the Settings tab asks', (tester) async {
    useDevice(tester, phone);
    await openTypedAiPage(tester, token: typedToken);
    await _tap(tester, navDestination('Settings'));
    await answerUnsaved(tester, leave: false);
    expectTyped(tester, token: typedToken);
    await _tap(tester, navDestination('Settings'));
    await answerUnsaved(tester, leave: true);
    expect(_ai, findsNothing);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  group('links', () {
    testWidgets('while the question is open, the newest counts, and there is '
        'one question', (tester) async {
      useDevice(tester, phone);
      await openTypedAiPage(tester, token: typedToken);
      await goToDownloads(tester);
      await goTo(tester, AppRoutes.search);
      await answerUnsaved(tester, leave: true);
      expect(_router(tester).state.matchedLocation, AppRoutes.search);
      await _tap(tester, navDestination('Settings'));
      expectTyped(tester);
    });

    testWidgets('the one that was refused works the next time', (tester) async {
      useDevice(tester, phone);
      await openTypedAiPage(tester, token: typedToken);
      for (final leave in [false, false, true]) {
        await goToDownloads(tester);
        await answerUnsaved(tester, leave: leave);
      }
      expect(screenHeading('Downloads'), findsOneWidget);
    });

    testWidgets('the player opens over the page without a question, and a '
        'link from there asks', (tester) async {
      useDevice(tester, phone);
      await openTypedAiPage(tester);
      await _tap(tester, navDestination('Library'));
      await ensureBookLoaded(tester);
      await goTo(tester, aiServerLocation);
      await typeAi(tester, token: typedToken);
      await ensurePlayerOpen(tester);
      expect(find.byType(FullScreenPlayer), findsOneWidget);
      expect(unsavedQuestion, findsNothing);
      await goToDownloads(tester);
      await answerUnsaved(tester, leave: false);
      expect(find.byType(FullScreenPlayer), findsOneWidget);
      await goBackInSystem(tester);
      expectTyped(tester, token: typedToken);
    });
  });

  group('no question', () {
    Future<void> leaves(WidgetTester tester) async {
      await goBackInSystem(tester);
      expect(unsavedQuestion, findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);
    }

    testWidgets('when nothing was typed', (tester) async {
      useDevice(tester, phone);
      await openTypedAiPage(tester);
      await leaves(tester);
    });

    testWidgets('when the field was emptied', (tester) async {
      useDevice(tester, phone);
      await openTypedAiPage(tester, saved: true, address: ' ');
      await leaves(tester);
    });

    testWidgets('when what was typed is taken back', (tester) async {
      useDevice(tester, phone);
      await openTypedAiPage(tester, address: typedAddress, token: typedToken);
      await typeAi(tester, address: '', token: '');
      await leaves(tester);
    });

    testWidgets('when the saved token is kept after all', (tester) async {
      useDevice(tester, phone);
      await openTypedAiPage(tester, saved: true);
      await tapAi(tester, aiServerTokenReplaceKey);
      await typeAi(tester, token: typedToken);
      await goBackInSystem(tester);
      await answerUnsaved(tester, leave: false);
      await tapAi(tester, aiServerTokenKeepKey);
      await leaves(tester);
    });
  });

  group('with a server', () {
    late AiServerLab lab;
    setUp(() async => lab = await AiServerLab.start());

    testWidgets('what was saved does not ask', (tester) async {
      useDevice(tester, phone);
      lab.connectorOverride = FakeAiConnector(const []).connect;
      await openAiServerScreen(tester, lab);
      await testAiConnection(
        tester,
        address: 'https://ai.example/v1',
        token: typedToken,
      );
      await goBackInSystem(tester);
      expect(unsavedQuestion, findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);
    });

    testWidgets('removing it takes what was typed along', (tester) async {
      useDevice(tester, phone);
      for (final id in ['one', 'two']) {
        await seedAiSource(
          lab.store,
          lab.settings,
          id,
          name: id,
          inUse: id == 'one',
        );
      }
      await openAiServerScreen(tester, lab);
      await goTo(tester, aiSourceLocation('two'));
      await typeAi(tester, address: typedAddress);
      await tapAi(tester, aiServerRemoveKey);
      await _tap(tester, find.byKey(aiServerRemoveYesKey));
      expect(unsavedQuestion, findsNothing);
      expect(_addPage, findsNothing);
      expect(find.text(aiServerTitle), findsWidgets);
    });
  });

  testWidgets('what was typed is never logged', (tester) async {
    final lines = <String?>[];
    final before = debugPrint;
    debugPrint = (line, {wrapWidth}) => lines.add(line);
    try {
      useDevice(tester, phone);
      await openTypedAiPage(tester, address: typedAddress, token: typedToken);
      await goToDownloads(tester);
      await answerUnsaved(tester, leave: true);
    } finally {
      debugPrint = before;
    }
    expect(lines.join(), isNot(contains('attic')));
    expect(lines.join(), isNot(contains(typedToken)));
  });

  testWidgets('works on a page outside the router too', (tester) async {
    final field = TextEditingController();
    addTearDown(field.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => unawaited(
              Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    body: UnsavedInput(
                      fields: field,
                      isUnsaved: () => field.text.isNotEmpty,
                      onDrop: field.clear,
                      child: TextField(controller: field),
                    ),
                  ),
                ),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await _tap(tester, find.text('Open'));
    await tester.enterText(find.byType(TextField), 'note');
    await goBackInSystem(tester);
    await answerUnsaved(tester, leave: true);
    expect(find.text('Open'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  group('goldens', () {
    for (final dark in [false, true]) {
      final mode = dark ? 'dark' : 'light';
      for (final (what, device, size, landscape, scale) in [
        ('phone', phone, null, false, 1.0),
        ('tablet', tablet, null, true, 1.0),
        ('large_text', phone, const Size(320, 640), false, 2.0),
      ]) {
        testWidgets('$what, $mode', tags: ['golden'], (tester) async {
          tester.platformDispatcher.platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          useDevice(
            tester,
            device,
            size: size,
            landscape: landscape,
            textScale: scale,
          );
          await openTypedAiPage(tester, address: typedAddress);
          await goBackInSystem(tester);
          expect(unsavedQuestion, findsOneWidget);
          expect(tester.takeException(), isNull);
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('goldens/unsaved_input_${what}_$mode.png'),
          );
        });
      }
    }
  });
}

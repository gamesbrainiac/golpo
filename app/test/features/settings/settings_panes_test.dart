// The overview of Settings beside the open page on a wide window
// (settings-overview design D5). What the feature files say is not repeated
// here.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/downloads/network_settings_text.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/log/plugin_log_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/listening_attempts_screen.dart';
import 'package:golpo/features/settings/overview/settings_panes.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/settings_screen.dart';
import 'package:golpo/features/updates/update_banner.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/shell_layout.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/ai_server_harness.dart';
import '../../support/device_fixtures.dart';
import '../../support/landscape_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/settings_overview_harness.dart';
import '../../support/settings_section.dart';
import '../../support/shell_harness.dart';
import '../../support/update_ui_harness.dart';
import '../../support/watched_folder_harness.dart';
import '../../theme/font_loader.dart';

const _android = TargetPlatformVariant({TargetPlatform.android});
const _iphone = TargetPlatformVariant({TargetPlatform.iOS});
const _both = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

final _list = find.byType(SettingsScreen);
final _back = find.byTooltip('Back');

Future<void> _openWide(WidgetTester tester) async {
  useDevice(tester, tablet, landscape: true);
  await openFullOverview(tester);
}

Future<void> _tapRow(WidgetTester tester, SettingsSection section) async {
  await tester.ensureVisible(settingsRow(section));
  await tester.pumpAndSettle();
  await tester.tap(settingsRow(section));
  await tester.pumpAndSettle();
}

Future<void> _systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

GoRouter _router(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).first));

Future<void> _go(WidgetTester tester, String location) async {
  _router(tester).go(location);
  await tester.pumpAndSettle();
}

ScrollPosition _positionIn(WidgetTester tester, Finder within) => tester
    .state<ScrollableState>(
      find.descendant(of: within, matching: find.byType(Scrollable)).first,
    )
    .position;

void main() {
  setUpAll(loadGolpoFonts);

  group('the room', () {
    for (final (what, size, scale, expected) in [
      ('tablet landscape', const Size(1280, 800), 1.0, 432.0),
      ('tablet landscape, large text', const Size(1280, 800), 2.0, 432.0),
      ('tablet portrait', const Size(800, 1280), 1.0, null),
      ('large tablet portrait', const Size(1024, 1366), 1.0, 432.0),
      ('small tablet landscape', const Size(1000, 600), 1.0, 415.0),
      ('phone landscape', const Size(932, 430), 1.0, null),
      ('phone portrait', const Size(390, 844), 1.0, null),
    ]) {
      test(what, () {
        final width = SettingsPanes.listWidthIn(
          size,
          ShellLayout.contentWidth(
            MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
          ),
        );
        expect(width, expected == null ? isNull : closeTo(expected, 1));
      });
    }

    test('the insets are no room', () {
      expect(
        ShellLayout.contentWidth(
          const MediaQueryData(
            size: Size(1000, 500),
            padding: EdgeInsets.only(left: 50, right: 30),
          ),
        ),
        ShellLayout.contentWidth(const MediaQueryData(size: Size(920, 500))),
      );
    });
  });

  testWidgets('every page opens beside the list, marked and without a way '
      'back', (tester) async {
    await _openWide(tester);
    expect(settingsPage(SettingsSection.appearance), findsOneWidget);
    for (final section in SettingsSection.values) {
      await _tapRow(tester, section);
      expect(settingsPage(section), findsOneWidget);
      expect(openSettingsRows(tester), [section]);
      expect(_back, findsNothing);
      expect(_list, findsOneWidget);
      final page = tester.getRect(settingsPage(section));
      expect(page.left, tester.getRect(_list).right);
      expect(page.right, 1280);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a page below a section opens there too, with a way back', (
    tester,
  ) async {
    pluginScenario.plugin('Clock');
    await _openWide(tester);
    await _tapRow(tester, SettingsSection.plugins);
    await tester.tap(
      find.descendant(
        of: find.byType(PluginListScreen),
        matching: find.text('Clock'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PluginDetailScreen), findsOneWidget);
    expect(openSettingsRows(tester), [SettingsSection.plugins]);
    await _go(tester, pluginLogLocation(pluginScenario.plugins.single.id));
    expect(find.byType(PluginLogScreen), findsOneWidget);
    expect(openSettingsRows(tester), [SettingsSection.plugins]);

    await tester.tap(_back);
    await tester.pumpAndSettle();
    expect(find.byType(PluginDetailScreen), findsOneWidget);
    await _systemBack(tester);
    expect(settingsPage(SettingsSection.plugins), findsOneWidget);
    expect(_back, findsNothing);

    // The row of the open section leads back to its first page.
    await _go(tester, detailLocationOf('Clock'));
    await _tapRow(tester, SettingsSection.plugins);
    expect(find.byType(PluginDetailScreen), findsNothing);
    expect(settingsPage(SettingsSection.plugins), findsOneWidget);
  });

  testWidgets('a page of a plugin over another tab keeps its way back', (
    tester,
  ) async {
    pluginScenario.plugin('Clock');
    await _openWide(tester);
    await tester.tap(navDestination('Downloads'));
    await tester.pumpAndSettle();
    unawaited(_router(tester).push(detailLocationOf('Clock')));
    await tester.pumpAndSettle();
    expect(find.byType(PluginDetailScreen), findsOneWidget);
    expect(_list, findsNothing);
    await tester.tap(_back);
    await tester.pumpAndSettle();
    expect(screenHeading('Downloads'), findsOneWidget);
  });

  group('going back', () {
    testWidgets('leaves Settings, and the page is still open there', (
      tester,
    ) async {
      await _openWide(tester);
      await _tapRow(tester, SettingsSection.downloads);
      await _systemBack(tester);
      expect(screenHeading('Library'), findsOneWidget);
      expect(systemPops, isEmpty);
      await tester.tap(navDestination('Settings'));
      await tester.pumpAndSettle();
      expect(settingsPage(SettingsSection.downloads), findsOneWidget);
      expect(openSettingsRows(tester), [SettingsSection.downloads]);
      // Once more on the tab: its root.
      await tester.tap(navDestination('Settings'));
      await tester.pumpAndSettle();
      expect(openSettingsRows(tester), [SettingsSection.appearance]);
      await _systemBack(tester);
      expect(screenHeading('Library'), findsOneWidget);
    });

    testWidgets('the predictive gesture does not pull the page away', (
      tester,
    ) async {
      await _openWide(tester);
      await _tapRow(tester, SettingsSection.downloads);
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

      final place = tester.getRect(settingsPage(SettingsSection.downloads));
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
      expect(tester.getRect(settingsPage(SettingsSection.downloads)), place);
      await send('commitBackGesture');
      await tester.pumpAndSettle();
      expect(screenHeading('Library'), findsOneWidget);
      expect(systemPops, isEmpty);
    }, variant: _android);

    testWidgets('the swipe works on a page below a section only', (
      tester,
    ) async {
      await _openWide(tester);
      Future<void> swipe() async {
        final left = tester.getRect(_list).right;
        await tester.dragFrom(Offset(left + 5, 400), const Offset(600, 0));
        await tester.pumpAndSettle();
      }

      await _tapRow(tester, SettingsSection.listening);
      await swipe();
      expect(settingsPage(SettingsSection.listening), findsOneWidget);
      await _go(tester, listeningAttemptsLocation);
      await swipe();
      expect(find.byType(ListeningAttemptsScreen), findsNothing);
      expect(settingsPage(SettingsSection.listening), findsOneWidget);
    }, variant: _iphone);
  });

  group('turning the device', () {
    testWidgets('keeps the page, what is typed in it and its place', (
      tester,
    ) async {
      useDevice(tester, tablet, size: const Size(1280, 360));
      await openFullOverview(tester);
      await _tapRow(tester, SettingsSection.aiSummaries);
      final page = find.byType(AiServerScreen);
      await tester.enterText(find.byKey(aiServerAddressKey), 'my-attic');
      await tester.pumpAndSettle();
      _positionIn(tester, page).jumpTo(40);
      await tester.pump();
      for (final size in const [Size(500, 360), Size(1280, 360)]) {
        useDevice(tester, tablet, size: size);
        await tester.pumpAndSettle();
        expect(page, findsOneWidget);
        expect(find.text('my-attic'), findsOneWidget);
        expect(_positionIn(tester, page).pixels, 40);
        final isBeside = size.width > 1000;
        expect(_list, isBeside ? findsOneWidget : findsNothing);
        expect(_back, isBeside ? findsNothing : findsOneWidget);
      }
      expect(openSettingsRows(tester), [SettingsSection.aiSummaries]);
    });

    testWidgets('without a choice keeps the overview where it was', (
      tester,
    ) async {
      useDevice(tester, tablet, size: const Size(1280, 360));
      await openFullOverview(tester);
      await tester.drag(_list, const Offset(0, -200));
      await tester.pumpAndSettle();
      final place = _positionIn(tester, _list).pixels;
      expect(place, greaterThan(100));
      useDevice(tester, tablet, size: const Size(500, 360));
      await tester.pumpAndSettle();
      expect(_list, findsOneWidget);
      expect(openSettingsRows(tester), isEmpty);
      expect(_positionIn(tester, _list).pixels, place);
    });

    testWidgets('a page opened on a narrow window stands beside the list', (
      tester,
    ) async {
      useDevice(tester, tablet);
      await openFullOverview(tester);
      await _tapRow(tester, SettingsSection.about);
      expect(_list, findsNothing);
      await rotateDevice(tester, landscape: true);
      expect(settingsPage(SettingsSection.about), findsOneWidget);
      expect(openSettingsRows(tester), [SettingsSection.about]);
    });
  });

  testWidgets('a page that holds on to its place is asked, as with Back', (
    tester,
  ) async {
    await _openWide(tester);
    await _tapRow(tester, SettingsSection.backup);
    var asked = 0;
    var holds = true;
    late StateSetter change;
    unawaited(
      Navigator.of(tester.element(settingsPage(SettingsSection.backup)))
          .push<void>(
            MaterialPageRoute(
              builder: (_) => StatefulBuilder(
                builder: (_, setState) {
                  change = setState;
                  return PopScope(
                    canPop: !holds,
                    onPopInvokedWithResult: (didPop, _) =>
                        didPop ? null : asked++,
                    child: const Text('Busy'),
                  );
                },
              ),
            ),
          ),
    );
    await tester.pumpAndSettle();
    await _tapRow(tester, SettingsSection.downloads);
    expect(find.text('Busy'), findsOneWidget);
    expect(asked, 1);
    change(() => holds = false);
    await tester.pumpAndSettle();
    await _tapRow(tester, SettingsSection.downloads);
    expect(find.text('Busy'), findsNothing);
    expect(settingsPage(SettingsSection.downloads), findsOneWidget);
  });

  testWidgets('a link opens the page and shows its row', (tester) async {
    useDevice(tester, tablet, size: const Size(1280, 400));
    await openFullOverview(tester);
    await tester.tap(navDestination('Library'));
    await tester.pumpAndSettle();
    await _go(tester, SettingsSection.about.location);
    expect(settingsPage(SettingsSection.about), findsOneWidget);
    expect(openSettingsRows(tester), [SettingsSection.about]);
    expect(settingsRow(SettingsSection.about).hitTestable(), findsOneWidget);
  });

  testWidgets('the mini player lies over both, and both end above it', (
    tester,
  ) async {
    useDevice(tester, tablet, size: const Size(1280, 420), textScale: 2);
    await ensureBookLoaded(tester);
    await _go(tester, SettingsSection.playback.location);
    final player = tester.getRect(find.byType(MiniPlayer));
    final page = settingsPage(SettingsSection.playback);
    expect(player.left, lessThanOrEqualTo(tester.getRect(_list).left));
    expect(player.right, 1280);
    for (final (pane, last) in [
      (_list, settingsRow(SettingsSection.about)),
      (page, find.descendant(of: page, matching: find.byType(Text)).last),
    ]) {
      for (var i = 0; i < 40; i++) {
        await tester.dragFrom(
          Offset(tester.getCenter(pane).dx, 180),
          const Offset(0, -120),
        );
        await tester.pumpAndSettle();
      }
      expect(tester.getRect(last).bottom, lessThanOrEqualTo(player.top));
    }
    expect(tester.takeException(), isNull);
  }, variant: _both);

  testWidgets('a short window with the keyboard shows the field', (
    tester,
  ) async {
    useDevice(tester, tablet, size: const Size(1000, 420));
    await openFullOverview(tester);
    await _tapRow(tester, SettingsSection.aiSummaries);
    await tester.tap(find.byKey(aiServerAddressKey));
    showKeyboard(tester);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final field = tester.getRect(find.byKey(aiServerAddressKey));
    expect(field.top, greaterThanOrEqualTo(0));
    expect(field.bottom, lessThanOrEqualTo(210));
    expect(_list, findsOneWidget);
  });

  group('a screen reader', () {
    testWidgets('reads the list, then the page, and goes to a page that '
        'opens', (tester) async {
      final focused = <int>[];
      tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (
            message,
          ) async {
            final event = message as Map;
            if (event['type'] == 'focus') focused.add(event['nodeId'] as int);
          });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler<dynamic>(
              SystemChannels.accessibility,
              null,
            ),
      );
      final handle = tester.ensureSemantics();
      await _openWide(tester);
      expect(focused, isEmpty);
      await _tapRow(tester, SettingsSection.downloads);

      final row = tester.getSemantics(settingsRow(SettingsSection.downloads));
      expect(
        row,
        isSemantics(
          label: 'Downloads, Over Wi-Fi only',
          isButton: true,
          isSelected: true,
        ),
      );
      final heading = tester.getSemantics(
        find.descendant(
          of: settingsPage(SettingsSection.downloads),
          matching: find.text(downloadsSettingsHeading),
        ),
      );
      expect(heading, isSemantics(isHeader: true));
      expect(focused, [heading.id]);

      final order = [
        for (final node in tester.semantics.simulatedAccessibilityTraversal())
          node.id,
      ];
      final about = tester.getSemantics(settingsRow(SettingsSection.about));
      expect(order.indexOf(row.id), greaterThan(-1));
      expect(order.indexOf(row.id), lessThan(order.indexOf(about.id)));
      expect(order.indexOf(about.id), lessThan(order.indexOf(heading.id)));
      handle.dispose();
    });

    testWidgets('a row alone is neither selected nor unselected', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      useDevice(tester, tablet);
      await openFullOverview(tester);
      expect(
        tester.getSemantics(settingsRow(SettingsSection.downloads)),
        isSemantics(hasSelectedState: false),
      );
      handle.dispose();
    });
  });

  testWidgets('with a hardware keyboard the focus goes into the page and '
      'on to the list', (tester) async {
    await _openWide(tester);
    await _tapRow(tester, SettingsSection.downloads);
    bool isIn(Finder pane) {
      final focus = FocusManager.instance.primaryFocus!.context!;
      final element = pane.evaluate().single;
      var found = false;
      focus.visitAncestorElements((e) => !(found = e == element));
      return found;
    }

    final page = settingsPage(SettingsSection.downloads);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(isIn(page), isTrue);
    var presses = 0;
    while (!isIn(_list) && presses++ < 30) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(isIn(_list), isTrue);
  });

  for (final size in const [Size(800, 360), Size(640, 320), Size(1280, 360)]) {
    testWidgets('the update banner leaves About within reach at 200 percent, '
        '${size.width.round()} x ${size.height.round()}', (tester) async {
      useDevice(tester, phone, size: size, textScale: 2);
      await UpdateRig().start(tester, location: AppRoutes.settings);
      final row = settingsRow(SettingsSection.about);
      for (var i = 0; i < 25; i++) {
        await tester.dragFrom(
          Offset(tester.getCenter(_list).dx, 120),
          const Offset(0, -90),
        );
        await tester.pumpAndSettle();
      }
      expect(
        tester.getRect(row).bottom,
        lessThan(tester.getRect(find.byKey(updateBannerKey)).top),
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(settingsPage(SettingsSection.about), findsOneWidget);
    }, variant: _android);
  }

  testWidgets('no name breaks inside a word on a small phone at 200 percent', (
    tester,
  ) async {
    useDevice(tester, phone, size: const Size(320, 2600), textScale: 2);
    await openFullOverview(tester);
    for (final section in SettingsSection.values) {
      final name = find.descendant(
        of: settingsRow(section),
        matching: find.text(section.title),
      );
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: name, matching: find.byType(RichText)),
      );
      expect(
        paragraph.size.width,
        greaterThanOrEqualTo(
          paragraph.getMinIntrinsicWidth(double.infinity) - 0.5,
        ),
        reason: section.title,
      );
    }
  });

  group('goldens', () {
    for (final dark in [false, true]) {
      final name = dark ? 'dark' : 'light';
      for (final (what, landscape, scale, section) in [
        ('landscape', true, 1.0, SettingsSection.downloads),
        ('landscape_plugins', true, 1.0, SettingsSection.plugins),
        ('landscape_large_text', true, 2.0, SettingsSection.notifications),
        ('portrait', false, 1.0, null),
      ]) {
        testWidgets('tablet $what, $name', tags: ['golden'], (tester) async {
          tester.platformDispatcher.platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          useDevice(tester, tablet, landscape: landscape, textScale: scale);
          pluginScenario
            ..plugin('Mock Store')
            ..plugin('Clock');
          seedWatchedTree();
          await openFullOverview(tester, watched: true, aiAddress: homeAddress);
          if (section != null) {
            await tester.tap(settingsRow(section));
            await tester.pumpAndSettle();
          }
          expectOverviewReadable(tester);
          await expectLater(
            find.byType(Scaffold).first,
            matchesGoldenFile('goldens/settings_tablet_${what}_$name.png'),
          );
        });
      }
    }
  });
}

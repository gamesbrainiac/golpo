// Theming of the player in the light and dark variants (task 3.9 of
// add-playback): every surface's text meets 4.5:1 and its icons and
// non-text parts meet 3:1, measured from the colours the widget tree paints;
// a theme change applies live with a sheet open; the generated cover's
// initials stay readable on every generated tint.
//
// Goldens are not part of this file: the light variants exist already in
// full_screen_player_test.dart, bookmark_sheet_test.dart,
// queue_sheet_test.dart and sleep_timer_sheet_test.dart; the dark ones are
// the app default there.
@Tags(['player-ui'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo/features/player/speed_sheet.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart'
    show contrastRatio;
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/bookmark_harness.dart';
import '../../support/device_fixtures.dart';
import '../../support/player_text_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/queue_harness.dart';
import '../../support/rendered_contrast.dart';
import '../../support/shell_harness.dart';
import '../../support/sleep_timer_harness.dart';
import '../../theme/font_loader.dart';

GolpoPalette _palette(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(Scaffold).first))
        .extension<GolpoPalette>()!;

void _setUpDevice(WidgetTester tester, Brightness brightness, Size size) {
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  device
    ..model = phone
    ..sizeOverride = size
    ..landscape = size.width > size.height;
  applyDevice(tester);
}

Future<void> _tapPlayerControl(WidgetTester tester, Key key) async {
  await ensurePlayerOpen(tester);
  await tester.ensureVisible(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

/// A surface: how to open it and where its painted parts are.
class _Surface {
  const _Surface(this.name, this.open, this.scope);
  final String name;
  final Future<void> Function(WidgetTester) open;
  final Finder Function() scope;
}

Finder _sheet() => find.byType(BottomSheet);

final _surfaces = <_Surface>[
  _Surface(
    'full-screen player',
    ensurePlayerOpen,
    () => find
        .ancestor(
          of: find.byKey(playerCloseKey),
          matching: find.byType(Scaffold),
        )
        .first,
  ),
  _Surface('mini player', (t) async {
    await ensureBookLoaded(t);
  }, () => find.byKey(miniPlayerKey)),
  _Surface(
    'chapter list',
    (t) => _tapPlayerControl(t, playerChapterButtonKey),
    _sheet,
  ),
  _Surface('speed sheet', (t) => _tapPlayerControl(t, playerSpeedKey), _sheet),
  _Surface(
    'sleep timer idle',
    (t) => _tapPlayerControl(t, playerSleepTimerKey),
    _sheet,
  ),
  _Surface('sleep timer running', (t) async {
    await ensureBookLoaded(t);
    (await appSleepTimer(t)).startPreset(30);
    await t.pump();
    await _tapPlayerControl(t, playerSleepTimerKey);
  }, _sheet),
  _Surface('bookmark sheet', (t) async {
    final service = await loadBookWithoutBookmarks(t);
    for (var i = 1; i <= 3; i++) {
      await addBookmark(t, service, Duration(minutes: i), note: 'Mark $i');
    }
    await addBookmark(t, service, const Duration(minutes: 9), auto: true);
    await _tapPlayerControl(t, playerBookmarksKey);
  }, _sheet),
  _Surface('queue sheet', (t) async {
    await ensureBookLoaded(t);
    final engine = await queueEngine(t);
    for (final title in ['Emma', 'Persuasion']) {
      engine.queue.add((await seedQueueBook(title)).id);
    }
    await t.pump(const Duration(milliseconds: 10));
    await _tapPlayerControl(t, playerQueueKey);
  }, _sheet),
  _Surface(
    'output picker',
    (t) => _tapPlayerControl(t, playerOutputKey),
    _sheet,
  ),
];

/// What a surface paints that falls below the guideline.
List<String> _failures(WidgetTester tester, _Surface surface) {
  final palette = _palette(tester);
  final painted = paintedUnder(
    tester,
    surface.scope(),
    fallbackBackground: palette.ground,
  );
  expect(painted, isNotEmpty, reason: surface.name);
  return [
    for (final p in painted)
      if (p.ratio < (p.isText ? textContrast : nonTextContrast)) '$p',
  ];
}

double _ratio(Color a, Color b) => contrastRatio(a, b);

void main() {
  setUpAll(loadGolpoFonts);

  for (final brightness in Brightness.values) {
    group('${brightness.name} theme', () {
      for (final (shape, size) in const [
        ('portrait', Size(390, 844)),
        ('landscape', Size(844, 390)),
      ]) {
        for (final surface in _surfaces) {
          // The mini player and the sheets look the same in both shapes
          // apart from width; the landscape player is the one that differs.
          if (shape == 'landscape' &&
              surface.name != 'full-screen player' &&
              surface.name != 'speed sheet') {
            continue;
          }
          testWidgets('${surface.name}, $shape: text 4.5:1, icons 3:1', (
            tester,
          ) async {
            _setUpDevice(tester, brightness, size);
            await surface.open(tester);
            expect(
              _palette(tester),
              brightness == Brightness.dark
                  ? GolpoPalette.dark
                  : GolpoPalette.light,
            );
            expect(_failures(tester, surface), isEmpty, reason: surface.name);
          });
        }
      }

      testWidgets('the scrubber and the progress tracks keep 3:1', (
        tester,
      ) async {
        _setUpDevice(tester, brightness, const Size(390, 844));
        await ensureBookLoaded(tester);
        final palette = _palette(tester);
        final progress = tester.widget<LinearProgressIndicator>(
          find.byKey(miniPlayerProgressKey),
        );
        final miniBackground = backgroundBehind(
          tester.element(find.byKey(miniPlayerProgressKey)),
          palette.ground,
        );
        expect(
          _ratio(progress.color!, miniBackground),
          greaterThanOrEqualTo(nonTextContrast),
          reason: 'mini player progress fill',
        );
        expect(
          _ratio(progress.backgroundColor!, miniBackground),
          greaterThanOrEqualTo(nonTextContrast),
          reason: 'mini player progress track',
        );

        await ensurePlayerOpen(tester);
        final painter = tester
            .widgetList<CustomPaint>(
              find.descendant(
                of: find.byKey(playerScrubberKey),
                matching: find.byType(CustomPaint),
              ),
            )
            .map((c) => c.painter)
            .whereType<ScrubberBarPainter>()
            .first;
        final track = painter.track;
        final fill = painter.active;
        final background = backgroundBehind(
          tester.element(find.byKey(playerScrubberKey)),
          palette.ground,
        );
        expect(
          _ratio(track, background),
          greaterThanOrEqualTo(nonTextContrast),
          reason: 'scrubber track',
        );
        expect(
          _ratio(fill, background),
          greaterThanOrEqualTo(nonTextContrast),
          reason: 'scrubber fill',
        );
      });

      testWidgets('disabled transport buttons keep 3:1', (tester) async {
        playerScenario.withChapters = false;
        _setUpDevice(tester, brightness, const Size(390, 844));
        await ensurePlayerOpen(tester);
        final palette = _palette(tester);
        for (final key in [playerPreviousChapterKey, playerNextChapterKey]) {
          final button = tester.widget<IconButton>(find.byKey(key));
          expect(button.onPressed, isNull, reason: 'disabled $key');
          final icon = find.descendant(
            of: find.byKey(key),
            matching: find.byType(Icon),
          );
          final painted = paintedUnder(
            tester,
            icon,
            fallbackBackground: palette.ground,
          ).single;
          expect(
            painted.ratio,
            greaterThanOrEqualTo(nonTextContrast),
            reason: 'disabled $key: $painted',
          );
        }
      });

      testWidgets('selected and unselected speed chips are told apart', (
        tester,
      ) async {
        _setUpDevice(tester, brightness, const Size(390, 844));
        await _tapPlayerControl(tester, playerSpeedKey);
        Color fillOf(PlaybackSpeed speed) => tester
            .widget<Material>(
              find
                  .descendant(
                    of: find.byKey(speedPresetKey(speed)),
                    matching: find.byType(Material),
                  )
                  .first,
            )
            .color!;
        final selected = fillOf(PlaybackSpeed.normal);
        final other = fillOf(
          speedPresets.firstWhere((s) => s != PlaybackSpeed.normal),
        );
        final sheet = backgroundBehind(
          tester.element(find.byKey(speedPresetKey(PlaybackSpeed.normal))),
          _palette(tester).ground,
        );
        expect(_ratio(selected, other), greaterThanOrEqualTo(nonTextContrast));
        expect(_ratio(selected, sheet), greaterThanOrEqualTo(nonTextContrast));
      });

      testWidgets('selected and unselected Cover and Text segments', (
        tester,
      ) async {
        _setUpDevice(tester, brightness, const Size(390, 844));
        await openPlayerWithText(tester);
        Color fillOf(Key key) => tester
            .widget<Material>(
              find
                  .descendant(
                    of: find.byKey(key),
                    matching: find.byType(Material),
                  )
                  .first,
            )
            .color!;
        final selected = fillOf(playerTabCoverKey);
        final holder = backgroundBehind(
          tester.element(find.byKey(playerTabTextKey)),
          _palette(tester).ground,
        );
        expect(_ratio(selected, holder), greaterThanOrEqualTo(nonTextContrast));
        final text = paintedUnder(
          tester,
          find.byKey(playerTabTextKey),
          fallbackBackground: holder,
        );
        expect(text.single.ratio, greaterThanOrEqualTo(textContrast));
      });
    });
  }

  testWidgets('a theme change applies live with a sheet open', (tester) async {
    _setUpDevice(tester, Brightness.dark, const Size(390, 844));
    await _tapPlayerControl(tester, playerSpeedKey);
    Color sheetColour() => backgroundBehind(
      tester.element(find.byKey(speedPresetKey(PlaybackSpeed.normal))),
      Colors.transparent,
    );
    expect(find.byType(BottomSheet), findsOneWidget);
    final dark = sheetColour();
    await setDeviceBrightness(tester, 'light');
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget, reason: 'sheet kept');
    expect(sheetColour(), isNot(dark));
    expect(
      _failures(tester, _surfaces.firstWhere((s) => s.name == 'speed sheet')),
      isEmpty,
    );
    await setDeviceBrightness(tester, 'dark');
    await tester.pumpAndSettle();
    expect(sheetColour(), dark);
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('the player cover paints its initials readably', (tester) async {
    for (final brightness in Brightness.values) {
      _setUpDevice(tester, brightness, const Size(390, 844));
    }
    await ensurePlayerOpen(tester);
    final cover = paintedUnder(
      tester,
      find.byKey(playerCoverKey),
      fallbackBackground: _palette(tester).ground,
    );
    expect(cover, isNotEmpty);
    for (final p in cover) {
      expect(p.ratio, greaterThanOrEqualTo(textContrast), reason: '$p');
    }
  });

  test('the initials are readable on every generated tint', () {
    for (final tint in coverTints) {
      expect(
        _ratio(const Color(0xFFFFFFFF), tint),
        greaterThanOrEqualTo(textContrast),
        reason: 'white on $tint',
      );
    }
  });
}

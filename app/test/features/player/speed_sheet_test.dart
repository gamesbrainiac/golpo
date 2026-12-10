@Tags(['player-ui'])
library;

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/speed_sheet.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/player_ui_harness.dart';

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));

PlaybackEngine _engine(WidgetTester tester) =>
    _container(tester).read(playbackEngineProvider).requireValue;

Future<void> _open(WidgetTester tester, {Size? size}) async {
  await ensurePlayerOpen(tester);
  if (size != null) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(find.byKey(playerSpeedKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(playerSpeedKey));
  await tester.pumpAndSettle();
}

SemanticsData _sliderData(WidgetTester tester) {
  return find.semantics
      .byAction(SemanticsAction.increase)
      .evaluate()
      .single
      .getSemanticsData();
}

String _valueLabel(WidgetTester tester) =>
    (tester.widget(find.byKey(speedValueKey)) as Text).data!;

void main() {
  testWidgets('every preset applies its speed and shows its label', (
    tester,
  ) async {
    await _open(tester);
    expect(speedPresets.map((p) => p.label), [
      '0.75×',
      '1.0×',
      '1.25×',
      '1.5×',
      '1.75×',
      '2.0×',
      '2.5×',
      '3.0×',
    ]);
    for (final preset in speedPresets) {
      await tester.tap(find.byKey(speedPresetKey(preset)));
      await settlePlayer(tester);
      expect(_engine(tester).state.speed, preset.value);
      expect(_valueLabel(tester), preset.label);
      final box = tester.getSize(find.byKey(speedPresetKey(preset)));
      expect(box.height, greaterThanOrEqualTo(44));
      expect(box.width, greaterThanOrEqualTo(44));
    }
  });

  testWidgets('the slider steps by 0.05 within 0.5 to 4.0 without noise', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _open(tester);
    final slider = tester.widget<Slider>(find.byKey(speedSliderKey));
    expect(slider.min, 0.5);
    expect(slider.max, 4.0);
    expect(slider.divisions, 70);

    expect(_sliderData(tester).value, '1.0 times');
    tester.semantics.increase(
      find.semantics.byAction(SemanticsAction.increase),
    );
    await settlePlayer(tester);
    tester.semantics.increase(
      find.semantics.byAction(SemanticsAction.increase),
    );
    await settlePlayer(tester);
    expect(_engine(tester).state.speed, 1.1);
    expect(_valueLabel(tester), '1.1×');
    tester.semantics.increase(
      find.semantics.byAction(SemanticsAction.increase),
    );
    await settlePlayer(tester);
    expect(_engine(tester).state.speed, 1.15);
    expect(_valueLabel(tester), '1.15×');
    tester.semantics.decrease(
      find.semantics.byAction(SemanticsAction.decrease),
    );
    await settlePlayer(tester);
    expect(_engine(tester).state.speed, 1.1);

    // Sweep the whole track: every value is a clean multiple of 0.05.
    final box = tester.getRect(find.byKey(speedSliderKey));
    for (final x in [box.left + 1, box.center.dx, box.right - 1]) {
      await tester.tapAt(Offset(x, box.center.dy));
      await settlePlayer(tester);
      final speed = _engine(tester).state.speed;
      expect(speed, PlaybackSpeed.of(speed).value);
      expect((speed * 100).round() % 5, 0);
      expect(_valueLabel(tester), PlaybackSpeed.of(speed).label);
      expect(_valueLabel(tester), isNot(contains('0000')));
    }
    await tester.tapAt(Offset(box.left + 1, box.center.dy));
    await settlePlayer(tester);
    expect(_engine(tester).state.speed, 0.5);
    await tester.tapAt(Offset(box.right - 1, box.center.dy));
    await settlePlayer(tester);
    expect(_engine(tester).state.speed, 4.0);
    expect(_valueLabel(tester), '4.0×');
    semantics.dispose();
  });

  testWidgets('the slider has a spoken value and its own label', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _open(tester);
    await tester.tap(find.byKey(speedPresetKey(PlaybackSpeed.of(1.25))));
    await settlePlayer(tester);
    final data = _sliderData(tester);
    expect(data.value, '1.25 times');
    expect(data.hasAction(SemanticsAction.increase), isTrue);
    expect(data.hasAction(SemanticsAction.decrease), isTrue);
    final preset = tester
        .getSemantics(find.byKey(speedPresetKey(PlaybackSpeed.of(1.25))))
        .label;
    expect(preset, '1.25 times');
    semantics.dispose();
  });

  testWidgets('the book keeps its own speed and the default stays', (
    tester,
  ) async {
    await _open(tester);
    await tester.tap(find.byKey(speedPresetKey(PlaybackSpeed.of(1.75))));
    await settlePlayer(tester);
    await tester.tap(find.byKey(speedUseForBookKey));
    await tester.pumpAndSettle();
    final engine = _engine(tester);
    expect(find.byKey(speedSliderKey), findsNothing);
    expect(engine.state.speed, 1.75);
    expect(engine.defaultSpeed, 1.0);
    final store = await _container(tester)
        .read(playbackSettingsStoreProvider.future);
    expect((await store.defaultSpeed()).value, 1.0);
    expect(
      find.descendant(
        of: find.byKey(playerSpeedKey),
        matching: find.text('1.75×'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('use for all books saves the default through the settings', (
    tester,
  ) async {
    await _open(tester);
    await tester.tap(find.byKey(speedPresetKey(PlaybackSpeed.of(2.0))));
    await settlePlayer(tester);
    await tester.tap(find.byKey(speedUseForAllKey));
    await tester.pumpAndSettle();
    expect(find.byKey(speedSliderKey), findsNothing);
    expect(_engine(tester).defaultSpeed, 2.0);
    expect(_engine(tester).state.speed, 2.0);
    final store = await _container(tester)
        .read(playbackSettingsStoreProvider.future);
    expect((await store.defaultSpeed()).value, 2.0);
  });

  testWidgets('reopening the picker shows the current speed', (tester) async {
    await _open(tester);
    await tester.tap(find.byKey(speedPresetKey(PlaybackSpeed.of(1.5))));
    await settlePlayer(tester);
    await tester.tap(find.byKey(speedUseForBookKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(playerSpeedKey));
    await tester.pumpAndSettle();
    expect(_valueLabel(tester), '1.5×');
    expect(tester.widget<Slider>(find.byKey(speedSliderKey)).value, 1.5);
  });

  testWidgets('the sheet buttons are at least 44 points and labelled', (
    tester,
  ) async {
    await _open(tester);
    for (final key in [speedUseForBookKey, speedUseForAllKey]) {
      expect(tester.getSize(find.byKey(key)).height, greaterThanOrEqualTo(44));
    }
    expect(find.text('Use for this book'), findsOneWidget);
    expect(find.text('Use for all books'), findsOneWidget);
  });

  testWidgets('the sheet fits a short landscape screen and scrolls', (
    tester,
  ) async {
    await _open(tester, size: const Size(800, 360));
    expect(tester.takeException(), isNull);
    expect(find.byKey(speedUseForAllKey), findsOneWidget);
    expect(
      tester.getRect(find.byKey(speedUseForAllKey)).bottom,
      lessThanOrEqualTo(360),
    );
  });
}

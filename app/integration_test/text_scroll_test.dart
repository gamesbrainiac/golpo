// Device journey "text-scroll" (`make e2e-android`, docs/device-tests.md):
// does the frosted panel over the text cost pictures while the text scrolls?
//
// The text scrolls on the display in real time, four times: under a solid
// panel, under the frosted one, and both again. The panel is solid where the
// system asks for high contrast, so the two scenes differ in the blur only.
// The frosted scene is judged against the solid one: more dropped pictures
// than [missedShareAllowance], slower or frozen ones fail the journey. Only a
// profile build says how smooth the app is (MODE=profile); a debug build shows
// a stall. `text-reader-perf` cannot tell: it simulates time and draws nothing.
//
// Never run it with `flutter test integration_test/...` or `flutter drive`.
library;

import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/frosted_panel.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../test/features/player/text/reader_fixtures.dart';
import '../test/theme/font_loader.dart';
import 'support/smoothness.dart';

/// As high as the player's controls are in portrait.
const double _panelHeight = 150;

/// Logical pixels per second: a brisk scroll of somebody looking for a place.
const double _speed = 1500;
const Duration _scrollTime = Duration(seconds: 6);

/// The first pictures of a scene also pay for building it.
const int _warmUp = 20;

/// No sound plays here: the two samples say that nothing was lost.
const List<AudioSample> _noSound = [
  AudioSample(clock: Duration.zero, position: Duration.zero),
  AudioSample(clock: _scrollTime, position: _scrollTime),
];

FakeReaderSource _longText() => FakeReaderSource([
  TextChapter(
    id: 'c0',
    title: 'A long chapter',
    blocks: [
      for (var p = 0; p < 1500; p++)
        ParagraphBlock([
          TextRun(
            'Paragraph $p. '
            '${'The keeper of the lighthouse counts the passing ships. ' * 5}',
          ),
        ]),
    ],
  ),
]);

Widget _scene({required bool solid}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: GolpoTheme.dark(),
  home: Scaffold(
    extendBody: true,
    bottomNavigationBar: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(highContrast: solid),
        child: const FrostedPanel(child: SizedBox(height: _panelHeight)),
      ),
    ),
    body: ReaderView(
      source: _longText(),
      appearance: const ReaderAppearance(typeface: ReaderTypeface.sans),
      launcher: RecordingLauncher(),
      controller: ReaderController(),
    ),
  ),
);

Future<List<FrameSample>> _scroll(
  WidgetTester tester, {
  required bool solid,
}) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(_scene(solid: solid));
  await Future<void>.delayed(const Duration(seconds: 1));
  expect(find.textContaining('Paragraph 0.'), findsOneWidget);
  final position = tester
      .state<ScrollableState>(find.byType(Scrollable).first)
      .position;
  final timings = <FrameTiming>[];
  SchedulerBinding.instance.addTimingsCallback(timings.addAll);
  final from = position.pixels;
  await position.animateTo(
    from + _speed * _scrollTime.inSeconds,
    duration: _scrollTime,
    curve: Curves.linear,
  );
  // The engine hands the times over in batches, up to a second late.
  await Future<void>.delayed(const Duration(milliseconds: 1500));
  SchedulerBinding.instance.removeTimingsCallback(timings.addAll);
  expect(
    position.pixels - from,
    greaterThan(_speed * _scrollTime.inSeconds * .9),
    reason: 'the text did not scroll all the way',
  );
  return [
    for (final t in timings.skip(_warmUp))
      FrameSample(
        finished: Duration(
          microseconds: t.timestampInMicroseconds(FramePhase.rasterFinish),
        ),
        build: t.buildDuration,
        raster: t.rasterDuration,
      ),
  ];
}

String _raster(List<FrameSample> frames) {
  final all = [for (final f in frames) f.raster]..sort();
  String at(double p) =>
      (all[((all.length - 1) * p).round()].inMicroseconds / 1000)
          .toStringAsFixed(1);
  return 'raster p50 ${at(.5)} ms, p90 ${at(.9)} ms, p99 ${at(.99)} ms';
}

void main() {
  testWidgets('the frosted panel costs no pictures while the text scrolls', (
    tester,
  ) async {
    await ensureGolpoFonts();
    final binding = tester.binding as LiveTestWidgetsFlutterBinding;
    final policy = binding.framePolicy;
    binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
    addTearDown(() => binding.framePolicy = policy);

    // The first scene compiles shaders and fills caches: not measured.
    await _scroll(tester, solid: false);
    final runs = <(bool, List<FrameSample>)>[
      for (final solid in [true, false, true, false])
        (solid, await _scroll(tester, solid: solid)),
    ];
    // One yardstick for all: a scene that only ever reaches half the rate of
    // the display must not be measured against itself.
    final period = [for (final (_, frames) in runs) usualInterval(frames)]
        .reduce((a, b) => a < b ? a : b);
    final results = [
      for (final (solid, frames) in runs)
        (solid, Smoothness.of(_noSound, frames, period: period)),
    ];
    final size = tester.view.physicalSize;
    debugPrint(
      'SCROLL display ${size.width.round()} x ${size.height.round()}, a '
      'picture every ${(period.inMicroseconds / 1000).toStringAsFixed(1)} ms',
    );
    for (final (i, (solid, result)) in results.indexed) {
      debugPrint(
        'SCROLL ${solid ? 'solid  ' : 'frosted'} $result; '
        '${_raster(runs[i].$2)}',
      );
    }
    Smoothness worst(bool solid) => [
      for (final (s, r) in results)
        if (s == solid) r,
    ].reduce((a, b) => a.worse(b));
    expect(worst(false).problemsAgainst(worst(true)), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}

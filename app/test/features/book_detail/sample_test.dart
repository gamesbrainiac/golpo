import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';
import 'package:golpo/features/book_detail/plugin_sample_control.dart';

import '../../support/book_detail_harness.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';

const _url = 'https://samples.example.org/dracula.mp3';

Future<void> _open(
  WidgetTester tester, {
  String url = _url,
  bool broken = false,
  bool any = false,
}) => openBookDetailWithSample(
  tester,
  domains: any ? const ['*'] : const ['samples.example.org'],
  title: 'Dracula',
  source: 'Mock Store',
  sample: url,
  broken: broken,
);

Finder get _play => find.byKey(pluginSampleButtonKey);

void main() {
  testWidgets(
    'play pauses the playing book, never resumes it, stops on leave',
    (tester) async {
      await ensureBookLoaded(tester);
      await _open(tester);
      final engine = bookDetailEngine(tester);
      expect(engine.state.isPlaying, isTrue);
      await tester.tap(_play);
      await tester.pumpAndSettle();
      final sample = bookScenario.samples.single;
      expect(sample.status.isSounding, isTrue);
      expect(sample.calls.any((c) => c.name == 'load'), isTrue);
      expect(engine.state.isPlaying, isFalse);
      expect(find.text('Pause sample'), findsOneWidget);
      testPlayer.clock.advance(const Duration(seconds: 3));
      await tester.pump();
      expect(find.byKey(pluginSampleTimeKey), findsOneWidget);
      // Leaving the screen stops the sample; the book stays paused.
      await tester.tap(find.byKey(pluginBookBackKey));
      await tester.pumpAndSettle();
      // The private player is released: a disposed backend refuses calls.
      await expectLater(sample.play(), throwsStateError);
      expect(engine.state.isPlaying, isFalse);
    },
  );

  testWidgets(
    'Stop ends the sample; the end of the sample resets the control',
    (tester) async {
      await _open(tester);
      await tester.tap(_play);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(pluginSampleStopKey));
      await tester.pumpAndSettle();
      expect(find.text('Play sample'), findsOneWidget);
      expect(find.byKey(pluginSampleStopKey), findsNothing);
      await tester.tap(_play);
      await tester.pumpAndSettle();
      testPlayer.clock.advance(const Duration(minutes: 11));
      await tester.pumpAndSettle();
      expect(find.text('Play sample'), findsOneWidget);
    },
  );

  testWidgets('the app going to the background stops the sample', (
    tester,
  ) async {
    await _open(tester);
    await tester.tap(_play);
    await tester.pumpAndSettle();
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pumpAndSettle();
    expect(find.text('Play sample'), findsOneWidget);
    await expectLater(bookScenario.samples.single.play(), throwsStateError);
  });

  testWidgets('starting the book stops the sample', (tester) async {
    await _open(tester);
    await tester.tap(_play);
    await tester.pumpAndSettle();
    expect(find.text('Pause sample'), findsOneWidget);
    // The book engine reports playing (the user pressed play elsewhere).
    await playBookInScope(tester);
    expect(find.text('Play sample'), findsOneWidget);
  });

  testWidgets('an unplayable sample says so and leaves the book paused', (
    tester,
  ) async {
    await _open(tester, url: brokenSampleUrl, broken: true);
    await playBookInScope(tester);
    await tester.tap(_play);
    await tester.pumpAndSettle();
    expect(find.text('Sample unavailable'), findsOneWidget);
    expect(bookDetailEngine(tester).state.isPlaying, isFalse);
    final (_, url, played) = bookScenario.streamedSamples.single;
    expect((url, played), (Uri.parse(brokenSampleUrl), false));
  });

  testWidgets('an address off the plugin allowlist shows no control', (
    tester,
  ) async {
    await _open(tester, url: 'https://elsewhere.example/dracula.mp3');
    expect(find.byKey(pluginSampleControlKey), findsNothing);
    expect(bookScenario.samples, isEmpty);
  });

  group('a plugin that may contact any website', () {
    late Directory dir;
    late File file;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('golpo-sample-test-');
      file = File('${dir.path}/sample.mp3')..writeAsStringSync('sound');
    });
    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    Future<void> open(WidgetTester tester) async {
      await _open(tester, any: true);
      bookScenario.sampleDownload = () async => file;
    }

    testWidgets('its sample is downloaded by the host, never streamed', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(_play);
      await tester.pumpAndSettle();
      expect(bookScenario.sampleDownloads.single.$2, Uri.parse(_url));
      // The host wrote the entry of the download; there is no second one.
      expect(bookScenario.streamedSamples, isEmpty);
      final sample = bookScenario.samples.single;
      final load = sample.calls.firstWhere((c) => c.name == 'load');
      expect('$load', contains(file.path));
      expect('$load', isNot(contains('https:')));
      // Stopping deletes the file.
      await tester.runAsync(() async {
        await tester.tap(find.byKey(pluginSampleStopKey));
        for (var i = 0; i < 100 && dir.existsSync(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      await tester.pumpAndSettle();
      expect(dir.existsSync(), isFalse);
      expect(find.text('Play sample'), findsOneWidget);
    });

    testWidgets('a refused download says the sample is unavailable', (
      tester,
    ) async {
      await open(tester);
      bookScenario.sampleDownload = () async => null;
      await tester.tap(_play);
      await tester.pumpAndSettle();
      expect(find.text('Sample unavailable'), findsOneWidget);
      expect(bookScenario.samples, isEmpty);
    });

    testWidgets('Stop ends a download that is still running', (tester) async {
      await open(tester);
      final answer = Completer<File?>();
      bookScenario.sampleDownload = () => answer.future;
      await tester.tap(_play);
      await tester.pump();
      expect(find.text('Loading sample'), findsOneWidget);
      await tester.tap(find.byKey(pluginSampleStopKey));
      await tester.pumpAndSettle();
      expect(bookScenario.sampleDownloadsEnded, 1);
      answer.complete(null);
      await tester.pumpAndSettle();
      expect(find.text('Play sample'), findsOneWidget);
      expect(bookScenario.samples, isEmpty);
    });
  });

  testWidgets('a plugin with a named list streams its sample', (tester) async {
    await _open(tester);
    await tester.tap(_play);
    await tester.pumpAndSettle();
    expect(bookScenario.sampleDownloads, isEmpty);
    final load = bookScenario.samples.single.calls.firstWhere(
      (c) => c.name == 'load',
    );
    expect('$load', contains(_url));
    // Pausing and playing again is not another request.
    await tester.tap(_play);
    await tester.pumpAndSettle();
    await tester.tap(_play);
    await tester.pumpAndSettle();
    final (pluginId, url, played) = bookScenario.streamedSamples.single;
    expect(pluginId, isNotEmpty);
    expect((url, played), (Uri.parse(_url), true));
  });

  testWidgets('no sample address shows no control', (tester) async {
    bookScenario.details = draculaDetails();
    await openBookFromSearch(tester);
    expect(find.byKey(pluginSampleControlKey), findsNothing);
  });
}

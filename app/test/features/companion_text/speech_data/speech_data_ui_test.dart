@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_catalog.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_question.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_state.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_status.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_text.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/real_font_harness.dart';
import '../../../support/speech_data_ui_harness.dart';

final _pack = speechDataPacks.single;

final _states = <String, SpeechDataState>{
  'missing': const SpeechDataMissing(),
  'waiting': const SpeechDataWaiting(forWifi: true),
  'loading': SpeechDataLoading(
    doneBytes: 12400000,
    totalBytes: _pack.downloadBytes,
  ),
  'ready': SpeechDataReady(bytes: _pack.installedBytes),
  'changed': const SpeechDataFailed(SpeechDataFailure.changed),
};

Widget _view(SpeechDataState state, {VoidCallback? onTap}) =>
    SpeechDataStatusView(
      pack: _pack,
      state: state,
      onDownload: onTap ?? () {},
      onTryAgain: onTap ?? () {},
      onCancel: onTap ?? () {},
      onRemove: onTap ?? () {},
    );

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool dark = true,
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
      debugShowCheckedModeBanner: false,
      builder: (context, page) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: page!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: child,
        ),
      ),
    ),
  );
}

/// The question over an empty page.
Future<void> _pumpQuestion(
  WidgetTester tester, {
  bool dark = true,
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  await _pump(
    tester,
    Builder(
      builder: (context) => TextButton(
        onPressed: () => unawaited(
          showModalBottomSheet<bool>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            showDragHandle: true,
            builder: (_) => SpeechDataQuestion(pack: _pack, wifiOnly: true),
          ),
        ),
        child: const Text('Open'),
      ),
    ),
    dark: dark,
    size: size,
    textScale: textScale,
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(useRealFonts);

  group('the question', () {
    testWidgets('a no, and closing it in another way, download nothing', (
      tester,
    ) async {
      final ui = await speechDataUi(tester);
      for (final close in <Future<void> Function()>[
        () => tester.tap(find.byKey(speechDataNoKey)),
        () => tester.tapAt(const Offset(200, 10)),
        () async => tester.binding.handlePopRoute(),
      ]) {
        await ui.tap(tester, find.byKey(speechDataButtonKey));
        expect(find.byKey(speechDataQuestionKey), findsOneWidget);
        expect(ui.data.state, isA<SpeechDataAsking>());
        await close();
        await ui.settle(tester);
        expect(find.byKey(speechDataQuestionKey), findsNothing);
        expect(ui.data.state, isA<SpeechDataMissing>());
      }
      expect(ui.rig.headers, isEmpty);
    });

    testWidgets('a yes downloads, and the data can be removed', (tester) async {
      final ui = await speechDataUi(tester);
      await ui.tap(tester, find.byKey(speechDataButtonKey));
      await ui.tap(tester, find.byKey(speechDataYesKey));
      await ui.until(tester, find.text(speechDataRemove));
      expect(find.textContaining('On this device, '), findsOneWidget);
      await ui.tap(tester, find.byKey(speechDataButtonKey));
      await ui.until(tester, find.text(speechDataYes));
      expect(ui.rig.onDisk, isEmpty);
    });

    testWidgets('is not asked for data that is there or on its way', (
      tester,
    ) async {
      final ui = await speechDataUi(tester);
      ui.rig.servedWords.holdAfter = 1000;
      await ui.tap(tester, find.byKey(speechDataButtonKey));
      await ui.tap(tester, find.byKey(speechDataYesKey));
      await ui.until(tester, find.text(speechDataCancel));
      final context = tester.element(find.byKey(speechDataStatusKey));
      bool? going;
      unawaited(
        askForSpeechData(
          context,
          ui.data,
          wifiOnly: true,
        ).then((value) => going = value),
      );
      await ui.settle(tester);
      expect(find.byKey(speechDataQuestionKey), findsNothing);
      expect(going, isTrue);
      await ui.tap(tester, find.text(speechDataCancel));
      await ui.until(tester, find.text(speechDataYes));
      expect(ui.rig.onDisk, isEmpty);
    });

    testWidgets('names Wi-Fi only while that is set', (tester) async {
      await _pump(tester, SpeechDataQuestion(pack: _pack, wifiOnly: false));
      expect(find.text(speechDataQuestionWifi), findsNothing);
      await _pump(tester, SpeechDataQuestion(pack: _pack, wifiOnly: true));
      expect(find.text(speechDataQuestionWifi), findsOneWidget);
    });

    testWidgets('can be used at 320 points and 200 %', (tester) async {
      await _pumpQuestion(tester, size: const Size(320, 568), textScale: 2);
      await tester.ensureVisible(find.byKey(speechDataNoKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(speechDataNoKey));
      await tester.pumpAndSettle();
      expect(find.byKey(speechDataQuestionKey), findsNothing);
    });
  });

  group('the state', () {
    for (final MapEntry(key: name, value: state) in _states.entries) {
      testWidgets('$name: words, one button, large enough', (tester) async {
        final semantics = tester.ensureSemantics();
        var taps = 0;
        await _pump(
          tester,
          _view(state, onTap: () => taps++),
          size: const Size(320, 640),
          textScale: 2,
        );
        expect(find.text(speechDataStateText(state, _pack)), findsOneWidget);
        await tester.tap(find.byKey(speechDataButtonKey));
        expect(taps, 1);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        semantics.dispose();
      });
    }

    testWidgets('what could not be deleted is deleted again, not downloaded', (
      tester,
    ) async {
      var removed = 0;
      await _pump(
        tester,
        SpeechDataStatusView(
          pack: _pack,
          state: const SpeechDataFailed(SpeechDataFailure.notDeleted),
          onDownload: () => fail('downloads'),
          onTryAgain: () => fail('downloads'),
          onCancel: () => fail('cancels'),
          onRemove: () => removed++,
        ),
      );
      await tester.tap(find.text(speechDataTryAgain));
      expect(removed, 1);
    });

    test('every failure has plain words without an address or a path', () {
      for (final reason in SpeechDataFailure.values) {
        final text = speechDataFailureText(reason, _pack);
        expect(text, endsWith('.'));
        expect(text, isNot(matches(RegExp('http|/|SHA|gzip|HTTP'))));
      }
    });
  });

  for (final dark in [true, false]) {
    final theme = dark ? 'dark' : 'light';
    for (final (name, size, scale) in [
      ('phone', const Size(390, 844), 1.0),
      ('tablet', const Size(1280, 800), 1.0),
      ('large_text', const Size(320, 1500), 2.0),
    ]) {
      testWidgets('golden: the question, $name, $theme', tags: ['golden'], (
        tester,
      ) async {
        await _pumpQuestion(tester, dark: dark, size: size, textScale: scale);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/question_${name}_$theme.png'),
        );
      });
    }

    testWidgets('golden: the states, $theme', tags: ['golden'], (tester) async {
      await _pump(
        tester,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final state in _states.values) ...[
              _view(state),
              const Divider(),
            ],
            SpeechLanguageNotice(language: speechLanguageOf('da')),
            const Divider(),
            SpeechLanguageNotice(language: speechLanguageOf(null)),
          ],
        ),
        dark: dark,
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/states_$theme.png'),
      );
    });
  }
}

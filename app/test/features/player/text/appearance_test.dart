// The reader's appearance settings: persistence and live updates, the style
// mapping for each block kind, 4.5 to 1 contrast in both themes, the controls'
// semantics and sizes, and layout at 200% system text on a 320 pt screen.
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader_appearance_providers.dart';
import 'package:golpo/features/player/text/reader_appearance_sheet.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../theme/font_loader.dart';

/// A [SettingsStore] in memory with live watching.
final class _MemorySettings implements SettingsStore {
  final Map<String, String> values = {};
  final Map<String, StreamController<String?>> _watchers = {};

  StreamController<String?> _controller(String key) =>
      _watchers.putIfAbsent(key, StreamController<String?>.broadcast);

  void _changed(String key) => _controller(key).add(values[key]);

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
    _changed(key);
  }

  @override
  Future<int?> getInt(String key) async => int.tryParse(values[key] ?? '');

  @override
  Future<void> setInt(String key, int value) => setString(key, '$value');

  @override
  Future<void> remove(String key) async {
    values.remove(key);
    _changed(key);
  }

  @override
  Future<Map<String, String>> readAll() async => Map.of(values);

  @override
  Stream<String?> watchString(String key) => Stream.multi((controller) {
    controller.add(values[key]);
    final sub = _controller(key).stream.listen(controller.add);
    controller.onCancel = sub.cancel;
  });

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

const _sample =
    'Extraordinarily unconventional circumstances, notwithstanding '
    'the weather, made the lighthouse keeper reconsider.';

GolpoPalette _palette(ThemeData theme) => theme.extension<GolpoPalette>()!;

final _themes = <String, ThemeData Function()>{
  'dark': GolpoTheme.dark,
  'light': GolpoTheme.light,
};

Future<_MemorySettings> _pumpSheet(
  WidgetTester tester, {
  ThemeData? theme,
  Size size = const Size(360, 800),
  double textScale = 1,
  _MemorySettings? store,
}) async {
  final settings = store ?? _MemorySettings();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        readerAppearanceSettingsProvider.overrideWith(
          (ref) async => ReaderAppearanceSettings(settings),
        ),
      ],
      child: MaterialApp(
        theme: theme ?? GolpoTheme.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const Scaffold(body: ReaderAppearanceSheet()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return settings;
}

List<String> _captureAnnouncements(WidgetTester tester) {
  final heard = <String>[];
  tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(
    SystemChannels.accessibility,
    (message) async {
      final map = message as Map;
      if (map['type'] == 'announce') {
        heard.add((map['data'] as Map)['message'] as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger
        .setMockDecodedMessageHandler<dynamic>(
          SystemChannels.accessibility,
          null,
        ),
  );
  return heard;
}

void main() {
  setUpAll(loadGolpoFonts);

  group('persistence and live updates', () {
    test(
      'defaults, round trip and fallback through the typed settings',
      () async {
        final store = _MemorySettings();
        final settings = ReaderAppearanceSettings(store);
        expect(await settings.load(), const ReaderAppearance());
        const chosen = ReaderAppearance(
          fontStep: 6,
          typeface: ReaderTypeface.sans,
          lineSpacing: ReaderLineSpacing.relaxed,
          margin: ReaderMargin.wide,
        );
        await settings.save(chosen);
        expect(await ReaderAppearanceSettings(store).load(), chosen);
        store.values[readerFontStepSettingKey] = '77';
        store.values[readerTypefaceSettingKey] = 'comic';
        final loaded = await settings.load();
        expect(loaded.fontStep, ReaderAppearance.defaultFontStep);
        expect(loaded.typeface, ReaderTypeface.serif);
        expect(loaded.lineSpacing, ReaderLineSpacing.relaxed);
      },
    );

    testWidgets('the provider is live and shared by every reader', (
      tester,
    ) async {
      final store = _MemorySettings();
      final container = ProviderContainer(
        overrides: [
          readerAppearanceSettingsProvider.overrideWith(
            (ref) async => ReaderAppearanceSettings(store),
          ),
        ],
      );
      addTearDown(container.dispose);
      final seen = <ReaderAppearance>[];
      container.listen(readerAppearanceProvider, (_, next) {
        final v = next.value;
        if (v != null) seen.add(v);
      }, fireImmediately: true);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      expect(seen.last, const ReaderAppearance());
      await tester.runAsync(() async {
        final settings = await container.read(
          readerAppearanceSettingsProvider.future,
        );
        await settings.save(
          const ReaderAppearance(
            typeface: ReaderTypeface.sans,
            lineSpacing: ReaderLineSpacing.relaxed,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      expect(seen.last.typeface, ReaderTypeface.sans);
      expect(seen.last.lineSpacing, ReaderLineSpacing.relaxed);
    });
  });

  group('style mapping', () {
    for (final entry in _themes.entries) {
      final palette = _palette(entry.value());

      test('${entry.key}: every block kind takes size, height and colour', () {
        for (var step = 0; step <= ReaderAppearance.maxFontStep; step++) {
          for (final spacing in ReaderLineSpacing.values) {
            final a = ReaderAppearance(fontStep: step, lineSpacing: spacing);
            final s = ReaderTextStyles.resolve(a, palette);
            final size = 18 * a.fontPercent / 100;
            expect(s.body.fontSize, closeTo(size, 1e-9));
            expect(s.body.height, spacing.height);
            expect(s.body.color, palette.text);
            expect(s.background, palette.ground);
            expect(s.blockQuote.fontSize, size);
            expect(s.blockQuote.color, palette.textSecondary);
            expect(s.preformatted.fontFamily, 'monospace');
            expect(s.preformatted.fontSize, lessThan(size));
            expect(s.footnote.fontSize, lessThan(size));
            expect(s.caption.fontSize, lessThan(size));
            expect(s.footnoteMarker.color, palette.accent);
            expect(s.link.color, palette.accent);
            expect(s.link.decoration, TextDecoration.underline);
            // Headings shrink with their level, h1 above the body.
            for (var level = 1; level < 6; level++) {
              expect(
                s.heading(level).fontSize!,
                greaterThanOrEqualTo(s.heading(level + 1).fontSize!),
              );
            }
            expect(s.heading(1).fontSize, greaterThan(size));
            expect(s.heading(0), s.heading(1));
            expect(s.heading(9), s.heading(6));
            expect(s.heading(3).fontWeight, FontWeight.w700);
          }
        }
      });
    }

    test('typeface and margins', () {
      const dark = GolpoPalette.dark;
      final serif = ReaderTextStyles.resolve(const ReaderAppearance(), dark);
      final sans = ReaderTextStyles.resolve(
        const ReaderAppearance(typeface: ReaderTypeface.sans),
        dark,
      );
      expect(serif.body.fontFamily, 'serif');
      expect(serif.body.fontFamilyFallback, contains('Georgia'));
      expect(sans.body.fontFamily, GolpoFonts.body);
      for (final m in ReaderMargin.values) {
        expect(
          ReaderTextStyles.resolve(
            ReaderAppearance(margin: m),
            dark,
          ).horizontalMargin,
          m.logicalPixels,
        );
      }
      expect(
        ReaderMargin.values.map((m) => m.logicalPixels),
        orderedEquals(
          [...ReaderMargin.values.map((m) => m.logicalPixels)]..sort(),
        ),
      );
    });

    test('the system text scale multiplies the step', () {
      final s = ReaderTextStyles.resolve(
        const ReaderAppearance(fontStep: 9),
        GolpoPalette.light,
      );
      expect(s.scaledSize(s.body, TextScaler.noScaling), closeTo(45, 1e-9));
      expect(
        s.scaledSize(s.body, const TextScaler.linear(2)),
        closeTo(90, 1e-9),
      );
    });
  });

  group('contrast', () {
    test('the ratio helper matches WCAG', () {
      expect(
        contrastRatio(const Color(0xFF000000), const Color(0xFFFFFFFF)),
        closeTo(21, 1e-6),
      );
      expect(
        contrastRatio(const Color(0xFF777777), const Color(0xFF777777)),
        closeTo(1, 1e-9),
      );
    });

    for (final entry in _themes.entries) {
      test('${entry.key}: every style is at least 4.5 to 1', () {
        final palette = _palette(entry.value());
        final s = ReaderTextStyles.resolve(const ReaderAppearance(), palette);
        for (final style in s.all.entries) {
          expect(
            contrastRatio(style.value.color!, s.background),
            greaterThanOrEqualTo(readerMinContrast),
            reason: '${style.key} on the page',
          );
        }
        // Selected text: the body and the link stay readable on the highlight.
        for (final style in [s.body, s.link, s.blockQuote]) {
          expect(
            contrastRatio(style.color!, s.selectionBackground),
            greaterThanOrEqualTo(readerMinContrast),
          );
        }
      });
    }

    testWidgets('Theme follows the app: colours switch and stay readable', (
      tester,
    ) async {
      ReaderTextStyles? seen;
      Future<void> pumpWith(ThemeData theme) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Builder(
              builder: (context) {
                seen = ReaderTextStyles.of(context, const ReaderAppearance());
                return ColoredBox(
                  color: seen!.background,
                  child: Text(_sample, style: seen!.body),
                );
              },
            ),
          ),
        );
      }

      await pumpWith(GolpoTheme.dark());
      final dark = seen!;
      await pumpWith(GolpoTheme.light());
      await tester.pumpAndSettle();
      final light = seen!;
      expect(light.background, isNot(dark.background));
      expect(light.body.color, isNot(dark.body.color));
      expect(light.background, GolpoPalette.light.ground);
      for (final s in [dark, light]) {
        expect(
          contrastRatio(s.body.color!, s.background),
          greaterThanOrEqualTo(4.5),
        );
      }
    });
  });

  group('controls', () {
    testWidgets('size stepper, choices and reset change and save settings', (
      tester,
    ) async {
      final store = await _pumpSheet(tester);
      expect(find.text('100%'), findsOneWidget);
      await tester.tap(find.byKey(readerFontIncreaseKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(readerFontIncreaseKey));
      await tester.pumpAndSettle();
      expect(find.text('125%'), findsOneWidget);
      await tester.tap(find.byKey(readerTypefaceKey(ReaderTypeface.sans)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(readerSpacingKey(ReaderLineSpacing.relaxed)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(readerMarginKey(ReaderMargin.wide)));
      await tester.pumpAndSettle();
      expect(store.values, {
        readerFontStepSettingKey: '4',
        readerTypefaceSettingKey: 'sans',
        readerLineSpacingSettingKey: 'relaxed',
        readerMarginSettingKey: 'wide',
      });
      await tester.tap(find.byKey(readerAppearanceResetKey));
      await tester.pumpAndSettle();
      expect(store.values, isEmpty);
      expect(find.text('100%'), findsOneWidget);
    });

    testWidgets('the stepper stops at both ends', (tester) async {
      final store = _MemorySettings()..values[readerFontStepSettingKey] = '9';
      await _pumpSheet(tester, store: store);
      expect(find.text('250%'), findsOneWidget);
      final increase = tester.widget<IconButton>(
        find.byKey(readerFontIncreaseKey),
      );
      expect(increase.onPressed, isNull);
      store.values[readerFontStepSettingKey] = '0';
      await tester.pumpWidget(const SizedBox());
      await _pumpSheet(tester, store: store);
      expect(find.text('80%'), findsOneWidget);
      expect(
        tester.widget<IconButton>(find.byKey(readerFontDecreaseKey)).onPressed,
        isNull,
      );
    });

    for (final entry in _themes.entries) {
      testWidgets('${entry.key}: targets are 44 pt and labelled', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _pumpSheet(tester, theme: entry.value());
        final keys = <Key>[
          readerFontDecreaseKey,
          readerFontIncreaseKey,
          readerAppearanceResetKey,
          for (final v in ReaderTypeface.values) readerTypefaceKey(v),
          for (final v in ReaderLineSpacing.values) readerSpacingKey(v),
          for (final v in ReaderMargin.values) readerMarginKey(v),
        ];
        for (final key in keys) {
          final size = tester.getSize(find.byKey(key));
          expect(size.width, greaterThanOrEqualTo(44), reason: '$key');
          expect(size.height, greaterThanOrEqualTo(44), reason: '$key');
        }
        expect(find.bySemanticsLabel('Font size, 100 percent'), findsOneWidget);
        expect(find.bySemanticsLabel('Typeface, Serif'), findsOneWidget);
        expect(find.bySemanticsLabel('Line spacing, Normal'), findsOneWidget);
        expect(find.bySemanticsLabel('Margins, Medium'), findsOneWidget);
        expect(
          tester.getSemantics(find.byKey(readerFontDecreaseKey)).tooltip,
          'Smaller text',
        );
        expect(
          tester.getSemantics(find.byKey(readerFontIncreaseKey)).tooltip,
          'Larger text',
        );
        final serif = tester.getSemantics(
          find.byKey(readerTypefaceKey(ReaderTypeface.serif)),
        );
        expect(serif.label, 'Serif');
        expect(serif.flagsCollection.isSelected.name, 'isTrue');
        handle.dispose();
      });
    }

    testWidgets('each change is announced once with the new value', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final heard = _captureAnnouncements(tester);
      await _pumpSheet(tester);
      await tester.tap(find.byKey(readerFontIncreaseKey));
      await tester.pumpAndSettle();
      expect(heard, ['Font size 110 percent']);
      await tester.tap(find.byKey(readerTypefaceKey(ReaderTypeface.sans)));
      await tester.pumpAndSettle();
      expect(heard.last, 'Typeface Sans');
      expect(heard, hasLength(2));
      handle.dispose();
    });

    testWidgets('fits 320 pt wide at 200% system text', (tester) async {
      final store = _MemorySettings()
        ..values[readerFontStepSettingKey] = '9'
        ..values[readerMarginSettingKey] = 'wide';
      await _pumpSheet(
        tester,
        size: const Size(320, 640),
        textScale: 2,
        store: store,
      );
      expect(tester.takeException(), isNull);
      final width = tester.view.physicalSize.width;
      for (final key in [
        readerFontDecreaseKey,
        readerFontIncreaseKey,
        readerAppearanceResetKey,
        for (final v in ReaderTypeface.values) readerTypefaceKey(v),
        for (final v in ReaderLineSpacing.values) readerSpacingKey(v),
        for (final v in ReaderMargin.values) readerMarginKey(v),
      ]) {
        await tester.ensureVisible(find.byKey(key));
        final rect = tester.getRect(find.byKey(key));
        expect(rect.left, greaterThanOrEqualTo(0), reason: '$key');
        expect(rect.right, lessThanOrEqualTo(width), reason: '$key');
        expect(rect.height, greaterThanOrEqualTo(44), reason: '$key');
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('large text layout', () {
    testWidgets('largest step at 200% system text does not clip at 320 pt', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final entry in _themes.entries) {
        for (final margin in ReaderMargin.values) {
          final s = ReaderTextStyles.resolve(
            ReaderAppearance(
              fontStep: ReaderAppearance.maxFontStep,
              margin: margin,
              lineSpacing: ReaderLineSpacing.relaxed,
            ),
            _palette(entry.value()),
          );
          final available = 320 - 2 * s.horizontalMargin;
          await tester.pumpWidget(
            MaterialApp(
              theme: entry.value(),
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 640),
                  textScaler: TextScaler.linear(2),
                ),
                child: Scaffold(
                  body: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: s.horizontalMargin,
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_sample, key: const Key('body'), style: s.body),
                          Text(
                            'Chapter Thirty-Seven',
                            key: const Key('h1'),
                            style: s.heading(1),
                          ),
                          Text(
                            'a  preformatted   line',
                            key: const Key('pre'),
                            style: s.preformatted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          for (final key in const ['body', 'h1', 'pre']) {
            final size = tester.getSize(find.byKey(Key(key)));
            expect(
              size.width,
              lessThanOrEqualTo(available + 0.01),
              reason: '$key at ${margin.name} in ${entry.key}',
            );
          }
          // Measure the paragraph itself: it wraps inside the available width
          // (no line is wider) and every line carries the full line height.
          final painter = TextPainter(
            text: TextSpan(text: _sample, style: s.body),
            textDirection: TextDirection.ltr,
            textScaler: const TextScaler.linear(2),
          )..layout(maxWidth: available);
          addTearDown(painter.dispose);
          expect(painter.width, lessThanOrEqualTo(available + 0.01));
          expect(painter.didExceedMaxLines, isFalse);
          final lines = painter.computeLineMetrics();
          expect(lines.length, greaterThan(3));
          for (final line in lines) {
            expect(line.width, lessThanOrEqualTo(available + 0.01));
            expect(
              line.height,
              greaterThanOrEqualTo(s.body.fontSize! * 2 * s.body.height! - 0.5),
            );
          }
        }
      }
    });
  });

  group('goldens', () {
    for (final entry in _themes.entries) {
      testWidgets('appearance sheet, ${entry.key}', tags: ['golden'], (
        tester,
      ) async {
        final store = _MemorySettings()..values[readerFontStepSettingKey] = '4';
        await _pumpSheet(
          tester,
          theme: entry.value(),
          size: const Size(360, 760),
          store: store,
        );
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/appearance_sheet_${entry.key}.png'),
        );
      });
    }

    testWidgets('appearance sheet at 200% text on 320 pt', tags: ['golden'], (
      tester,
    ) async {
      await _pumpSheet(tester, size: const Size(320, 700), textScale: 2);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/appearance_sheet_text_200.png'),
      );
    });
  });
}

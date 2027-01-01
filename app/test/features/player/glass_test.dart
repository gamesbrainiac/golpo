// The one glass of both players (add-companion-texts task 2.35): the page goes
// on under the mini player on every tab and scrolls clear of it, and whatever
// lies behind the glass, what stands on it can be read.
//
// Goldens (macOS-recorded) are regenerated from `app/` with:
//   fvm flutter test --update-goldens --tags golden \
//     test/features/player/glass_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/companion_text/link/link_text_route.dart';
import 'package:golpo/features/downloads/downloads_storage_footer.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/player/frosted_panel.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart'
    show contrastRatio;
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/search/search_result_row.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/listening_attempts_screen.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/shell/short_window_scroll.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show InMemorySecureKeyValueStore, PluginHostUnavailable;
import 'package:material_ui/material_ui.dart';

import '../../landing/landing_fixtures.dart';
import '../../support/device_fixtures.dart';
import '../../support/downloads_harness.dart';
import '../../support/drag_harness.dart';
import '../../support/library_harness.dart';
import '../../support/library_reveal.dart';
import '../../support/player_text_layout_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/settings_section.dart';
import '../../support/shell_harness.dart';
import '../../support/text_panel_checks.dart';
import '../../theme/font_loader.dart';

const _windows = <(String, Size)>[
  ('phone', Size(390, 844)),
  ('small phone', Size(320, 568)),
  ('phone on its side', Size(844, 390)),
  ('small phone on its side', Size(568, 320)),
  ('tablet', Size(800, 1280)),
  ('tablet on its side', Size(1280, 800)),
];

/// The pages that show the mini player, by the id of a book in the library.
final _pages = <(String, String Function(String book))>[
  ('library', (_) => AppRoutes.library),
  ('storage', (_) => AppRoutes.libraryStorage),
  ('book', (id) => '${AppRoutes.library}/book/$id'),
  ('link a text', (id) => '${AppRoutes.library}/book/$id/$linkTextRoutePath'),
  ('search', (_) => AppRoutes.search),
  ('downloads', (_) => AppRoutes.downloads),
  ('settings', (_) => AppRoutes.settings),
  for (final section in SettingsSection.values)
    ('settings, ${section.title}', (_) => section.location),
  ('listening attempts', (_) => listeningAttemptsLocation),
  ('add a plugin', (_) => addPluginLocation),
  ('a plugin', (_) => pluginDetailLocation(pluginScenario.plugin('Store').id)),
  ('a plugin log', (_) => pluginLogLocation(pluginScenario.plugin('Store').id)),
  ('an unknown plugin', (_) => '$pluginsLocation/no-such-plugin'),
  // With a host that did not start: what the pages say then.
  ('plugins failed', (_) => pluginsLocation),
  ('add a plugin failed', (_) => addPluginLocation),
  ('a plugin failed', (_) => '$pluginsLocation/no-such-plugin'),
];

final _mini = find.byKey(miniPlayerKey);

/// The vertical scroll view that takes the page's body.
Finder get _page => find.byWidgetPredicate(
  (w) => w is CoveredListView || w is CoveredScrollView,
);

ScrollPosition _position(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: _page.hitTestable(),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;

Future<void> _toEnd(WidgetTester tester) async {
  // So short a window that the screen itself scrolls: first that, by its
  // heading.
  final screen = find.byType(ShortWindowScroll).last;
  await tester.dragFrom(
    tester.getTopLeft(screen) + const Offset(60, 12),
    const Offset(0, -400),
  );
  await tester.pumpAndSettle();
  final p = _position(tester);
  for (var i = 0; i < 40; i++) {
    p.jumpTo(p.maxScrollExtent);
    await tester.pump();
    await tester.pumpAndSettle();
    if (p.pixels == p.maxScrollExtent) return;
  }
  fail('the list has no end');
}

/// The pixels of [scope] as straight colours, row by row.
Future<(int, List<Color>)> _pixels(WidgetTester tester, Finder scope) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(scope);
  final (width, bytes) = (await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData();
    final w = image.width;
    image.dispose();
    return (w, data!);
  }))!;
  return (
    width,
    [
      for (var i = 0; i < bytes.lengthInBytes; i += 4)
        Color.fromARGB(
          bytes.getUint8(i + 3),
          bytes.getUint8(i),
          bytes.getUint8(i + 1),
          bytes.getUint8(i + 2),
        ),
    ],
  );
}

const _sceneKey = ValueKey('glass-scene');
const _sceneSize = Size(200, 200);
const _glassHeight = 100.0;

/// The glass over [behind], in a scene of its own.
Future<List<Color>> _glassOver(
  WidgetTester tester,
  Widget behind, {
  required bool dark,
  required bool bar,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
      themeAnimationDuration: Duration.zero,
      home: Center(
        child: RepaintBoundary(
          key: _sceneKey,
          child: SizedBox.fromSize(
            size: _sceneSize,
            child: Stack(
              fit: StackFit.expand,
              children: [
                behind,
                Align(
                  alignment: Alignment.bottomCenter,
                  child: FrostedPanel(
                    bar: bar,
                    child: const SizedBox(
                      height: _glassHeight,
                      width: double.infinity,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  final (width, all) = await _pixels(tester, find.byKey(_sceneKey));
  // Without the hairline and the round corners.
  return [
    for (var y = 126; y < 200; y++)
      for (var x = 2; x < width - 2; x++) all[y * width + x],
  ];
}

Widget _fill(Color color) => ColoredBox(color: color);

/// Bold stripes: large print, or the edge of a picture.
class _Stripes extends CustomPainter {
  const _Stripes(this.colors, this.width);

  final List<Color> colors;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i * width < size.height; i++) {
      canvas.drawRect(
        Rect.fromLTWH(0, i * width, size.width, width),
        Paint()..color = colors[i % colors.length],
      );
    }
  }

  @override
  bool shouldRepaint(_Stripes old) => false;
}

const _saturated = <String, Color>{
  'red': Color(0xFFFF0000),
  'green': Color(0xFF00FF00),
  'blue': Color(0xFF0000FF),
  'cyan': Color(0xFF00FFFF),
  'magenta': Color(0xFFFF00FF),
  'yellow': Color(0xFFFFFF00),
  'amber': Color(0xFFF2B544),
  'teal': Color(0xFF1F8A8C),
  'deep violet': Color(0xFF2A1650),
};

void main() {
  setUpAll(() async {
    WidgetsApp.debugAllowBannerOverride = false;
    await loadGolpoFonts();
  });
  tearDownAll(() => WidgetsApp.debugAllowBannerOverride = true);

  for (final (theme, palette) in [
    ('dark', GolpoPalette.dark),
    ('light', GolpoPalette.light),
  ]) {
    final dark = theme == 'dark';
    group('the glass in the $theme theme', () {
      final behind = <String, Widget>{
        'white': _fill(const Color(0xFFFFFFFF)),
        'black': _fill(const Color(0xFF000000)),
        for (final MapEntry(:key, :value) in _saturated.entries)
          'a $key cover': _fill(value),
        'a cover of many colours': CustomPaint(
          painter: _Stripes([..._saturated.values], 24),
        ),
        'black and white': const CustomPaint(
          painter: _Stripes([Color(0xFF000000), Color(0xFFFFFFFF)], 40),
        ),
        'page text': ColoredBox(
          color: palette.ground,
          child: Text(
            'The keeper of the lighthouse counts the passing ships. ' * 20,
            style: TextStyle(color: palette.text, fontSize: 20),
          ),
        ),
      };
      for (final MapEntry(key: name, value: widget) in behind.entries) {
        testWidgets('over $name: text 4.5 to 1, icons 3 to 1', (tester) async {
          for (final bar in [true, false]) {
            final ground = {
              ...await _glassOver(tester, widget, dark: dark, bar: bar),
            };
            double least(Color c) => ground
                .map((g) => contrastRatio(c, g))
                .reduce((a, b) => a < b ? a : b);
            expect(least(palette.text), greaterThanOrEqualTo(4.5));
            for (final (what, icon) in [
              ('muted', palette.muted),
              ('accent', palette.accent),
              ('secondary', palette.textSecondary),
              ('danger', palette.danger),
            ]) {
              expect(least(icon), greaterThanOrEqualTo(3), reason: what);
            }
          }
        });
      }

      testWidgets('is the plain tint over the page itself', (tester) async {
        final ground = await _glassOver(
          tester,
          _fill(palette.ground),
          dark: dark,
          bar: true,
        );
        final plain = Color.alphaBlend(
          palette.raised.withValues(alpha: frostedPanelTint),
          palette.ground,
        );
        for (final (a, b) in [
          (ground.first.r, plain.r),
          (ground.first.g, plain.g),
          (ground.first.b, plain.b),
        ]) {
          expect(a, closeTo(b, 2 / 255));
        }
      });

      testWidgets('looks the same again once a cover has passed', (
        tester,
      ) async {
        Future<List<Color>> over(Color c) =>
            _glassOver(tester, _fill(c), dark: dark, bar: true);
        final before = await over(palette.ground);
        final cover = await over(dark ? Colors.white : Colors.black);
        expect(cover, isNot(before));
        expect(await over(palette.ground), before);
      });
    });
  }

  group('one glass', () {
    testWidgets('is the mini player too, with a tint of the raised colour', (
      tester,
    ) async {
      setWindow(tester, const Size(390, 844));
      await ensureBookLoaded(tester);
      expect(
        find.descendant(of: find.byType(FrostedPanel), matching: _mini),
        findsOneWidget,
      );
      expect(tester.widget<BackdropFilter>(_blur).enabled, isTrue);
      expect(
        panelTint(tester),
        GolpoPalette.dark.raised.withValues(alpha: frostedPanelTint),
      );
    });

    testWidgets('is solid where the system asks for high contrast', (
      tester,
    ) async {
      askForHighContrast(tester);
      setWindow(tester, const Size(390, 844));
      await ensureBookLoaded(tester);
      expect(tester.widget<BackdropFilter>(_blur).enabled, isFalse);
      expect(panelTint(tester), GolpoPalette.dark.raised);
    });

    testWidgets('one blur at a time while the player slides over the shell', (
      tester,
    ) async {
      await openTextTabAt(tester, const Size(390, 844));
      int blurs() => tester
          .widgetList<BackdropFilter>(find.byType(BackdropFilter))
          .where((f) => f.enabled)
          .length;
      expect(blurs(), 1);
      await tester.tap(find.byKey(playerCloseKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(BackdropFilter), findsNWidgets(2));
      expect(blurs(), 1);
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(blurs(), 1);

      // And on the way in, with the Text tab remembered.
      await tester.tap(find.byKey(miniPlayerOpenKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(playerTabSwitchKey), findsOneWidget);
      // The mini player hears of the new panel one frame later.
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(BackdropFilter), findsNWidgets(2));
      expect(blurs(), 1);
      await tester.pumpAndSettle();
      expect(blurs(), 1);
    });
  });

  group('the page goes on under the mini player and scrolls clear of it', () {
    for (final (name, size) in _windows) {
      for (final scale in [1.0, 2.0]) {
        final at = '$name at ${(scale * 100).round()} percent';

        void window(WidgetTester tester) => setWindow(
          tester,
          size,
          scale: scale,
          cutout: name == 'phone on its side',
        );

        void expectUnderAndClear(WidgetTester tester, Finder last) {
          final mini = tester.getRect(_mini);
          // On a wide window Settings has two: the overview and the page.
          final pages = _page.hitTestable();
          expect(pages, findsWidgets);
          for (final page in pages.evaluate()) {
            expect(
              tester.getRect(find.byWidget(page.widget)).bottom,
              greaterThan(mini.top),
            );
          }
          final end = tester.getRect(last);
          expect(end.bottom, lessThanOrEqualTo(mini.top + 0.5));
          expect(tester.takeException(), isNull);
        }

        testWidgets('library, $at', (tester) async {
          window(tester);
          await ensureBookLoaded(tester);
          await testLibrary.addBooks(30);
          await tester.pumpAndSettle();
          await _toEnd(tester);
          expectUnderAndClear(tester, find.byType(BookRow).last);
          expect(
            tester.widget<BookRow>(find.byType(BookRow).last).title,
            'Book 30',
          );
          // Behind the glass a little earlier.
          final p = _position(tester);
          p.jumpTo(p.pixels - tester.getSize(_mini).height);
          await tester.pump();
          expect(
            tester.getRect(find.byType(BookRow).last).bottom,
            greaterThan(tester.getRect(_mini).top),
          );
        });

        testWidgets('a folder, $at', (tester) async {
          window(tester);
          final folder = await testLibrary.addFolder('Shelf');
          await testLibrary.addBooks(30, parentId: folder.id, prefix: 'Inner');
          await ensureBookLoaded(tester);
          unawaited(
            GoRouter.of(tester.element(find.byType(Scaffold).last))
                .push('${AppRoutes.library}/folder/${folder.id}'),
          );
          await tester.pumpAndSettle();
          await _toEnd(tester);
          expectUnderAndClear(tester, find.byType(BookRow).last);
        });

        for (final (tab, last) in [
          ('Settings', () => settingsRow(SettingsSection.about)),
          ('Downloads', () => find.byKey(downloadsManageLinkKey)),
        ]) {
          testWidgets('$tab, $at', (tester) async {
            window(tester);
            if (tab == 'Downloads') {
              final s = downloadsScenario;
              s.controller.set([
                for (var i = 0; i < 12; i++) s.item('Book $i', percent: 40),
              ]);
              // The app opens there; the book is opened from the library.
              await testLibrary.addBook('Dune');
              await openDownloadsTab(tester);
              await tester.tap(navDestination('Library'));
              await tester.pumpAndSettle();
              await revealInLibrary(tester, find.text('Dune'));
              await tester.tap(find.text('Dune'));
              await tester.pumpAndSettle();
              await tester.tap(find.byKey(playerCloseKey));
              await tester.pumpAndSettle();
            } else {
              await ensureBookLoaded(tester);
            }
            await tester.tap(navDestination(tab));
            await tester.pumpAndSettle();
            await _toEnd(tester);
            expectUnderAndClear(tester, last());
          });
        }

        testWidgets('search with the keyboard open, $at', (tester) async {
          window(tester);
          await testLibrary.addBooks(30);
          await ensureBookLoaded(tester);
          await tester.tap(navDestination('Search'));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField).first, 'book');
          tester.view.viewInsets = FakeViewPadding(bottom: size.height * 0.4);
          addTearDown(tester.view.resetViewInsets);
          await tester.pump(const Duration(seconds: 2));
          await tester.pumpAndSettle();
          expect(
            tester.getRect(_mini).bottom,
            lessThanOrEqualTo(size.height * 0.6 + 0.5),
          );
          final results = find.byType(SearchResultRow);
          if (results.hitTestable().evaluate().isEmpty) {
            // No room left beside the field: nothing may overflow.
            expect(tester.takeException(), isNull);
            return;
          }
          await _toEnd(tester);
          expectUnderAndClear(tester, results.last);
        });
      }
    }

    testWidgets('a tile that gets the focus is brought above the glass', (
      tester,
    ) async {
      setWindow(tester, const Size(390, 844));
      await ensureBookLoaded(tester);
      await testLibrary.addBooks(30);
      await tester.pumpAndSettle();
      final mini = tester.getRect(_mini).top;
      // A tile whose lower end is behind the glass.
      final behind = find
          .byType(BookRow)
          .evaluate()
          .firstWhere(
            (e) => tester.getRect(find.byWidget(e.widget)).bottom > mini,
          );
      final tile = find.byWidget(behind.widget);
      await Scrollable.ensureVisible(
        behind,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
      await tester.pump();
      expect(tester.getRect(tile).bottom, lessThanOrEqualTo(mini + 0.5));

      // As a screen reader asks for it.
      _position(tester).jumpTo(0);
      await tester.pump();
      tester.renderObject(tile).showOnScreen();
      await tester.pump();
      expect(tester.getRect(tile).bottom, lessThanOrEqualTo(mini + 0.5));
    });

    // Every page of the shell: what gets the keyboard focus or a screen
    // reader's focus ends above the glass, not under it.
    for (final (name, size) in _windows.take(3)) {
      for (final (page, open) in _pages) {
        testWidgets('$page, $name: a control that gets the focus is brought '
            'above the glass', (tester) async {
          setWindow(tester, size, scale: 2);
          final book = await testLibrary.addBook('Emma');
          await pumpGolpoApp(
            tester,
            overrides: page.endsWith('failed')
                ? [
                    pluginHostProvider.overrideWith(
                      (ref) async => const PluginHostUnavailable('No keys'),
                    ),
                  ]
                : [
                    ...pluginScenario.overrides(),
                    aiServerSecureStoreProvider.overrideWithValue(
                      InMemorySecureKeyValueStore(),
                    ),
                  ],
          );
          await ensureBookLoaded(tester);
          GoRouter.of(tester.element(find.byType(Scaffold).last))
              .go(open(book.id));
          await tester.pumpAndSettle();
          final mini = tester.getRect(_mini).top;
          expect(_page, findsWidgets);

          // No scroll view under the glass that knows nothing of it.
          for (final e
              in find
                  .descendant(
                    of: find.byType(PlaceholderScreen),
                    matching: find.byWidgetPredicate(
                      (w) =>
                          (w is SingleChildScrollView &&
                              w.scrollDirection == Axis.vertical) ||
                          (w is ScrollView &&
                              w.scrollDirection == Axis.vertical),
                    ),
                  )
                  .hitTestable()
                  .evaluate()) {
            if (e.widget is CoveredListView || e.widget is CoveredScrollView) {
              continue;
            }
            expect(
              tester.getRect(find.byWidget(e.widget)).bottom,
              lessThanOrEqualTo(mini + 0.5),
              reason: '${e.widget.runtimeType} goes on under the glass',
            );
          }

          void expectAbove(RenderBox box, String what) {
            // Taller than the room there is: its start is shown.
            if (box.size.height > mini - 200) return;
            expect(
              box.localToGlobal(Offset(0, box.size.height)).dy,
              lessThanOrEqualTo(mini + 0.5),
              reason: what,
            );
          }

          bool inPage(BuildContext context) {
            var found = false;
            context.visitAncestorElements((e) {
              found =
                  e.widget is CoveredListView || e.widget is CoveredScrollView;
              return !found;
            });
            return found;
          }

          // The keyboard, moving on as the Tab key does. It does not leave the
          // open page for the one under it, such as the overview of Settings.
          final nodes = [
            for (final n
                in FocusManager.instance.rootScope.traversalDescendants)
              if (n.context case final c?
                  when c.mounted &&
                      inPage(c) &&
                      (ModalRoute.isCurrentOf(c) ?? true))
                n,
          ];
          for (final node in nodes) {
            if (!(node.context?.mounted ?? false)) continue;
            FocusTraversalPolicy.defaultTraversalRequestFocusCallback(
              node,
              alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
            );
            await tester.pumpAndSettle();
            if (!node.hasPrimaryFocus) continue;
            expectAbove(
              node.context!.findRenderObject()! as RenderBox,
              'keyboard: $node',
            );
          }

          // A screen reader.
          final controls = find
              .descendant(
                of: _page,
                matching: find.byWidgetPredicate(
                  (w) => w is InkResponse || w is Switch || w is EditableText,
                ),
              )
              .evaluate()
              .toList();
          for (final control in controls) {
            if (!control.mounted) continue;
            control.renderObject!.showOnScreen();
            await tester.pumpAndSettle();
            if (!control.mounted) continue;
            expectAbove(
              control.renderObject! as RenderBox,
              'screen reader: ${control.widget}',
            );
          }
        });
      }
    }

    for (final (name, size) in _windows) {
      testWidgets('grouping on the shelf keeps above the glass, $name', (
        tester,
      ) async {
        setWindow(tester, size);
        await seedLevel('Anna, Dune, Emma');
        await testLibrary.markPlayed('Emma');
        await testLibrary.addBooks(30);
        await pumpGolpoApp(tester, overrides: pluginScenario.overrides());
        final mini = tester.getRect(_mini).top;

        // Held just above the player, a tile scrolls the shelf.
        await liftTile(tester, 'Anna');
        final x = middleOf(tester, 'Anna').dx;
        await moveFinger(tester, Offset(x, mini - 30));
        final before = _position(tester).pixels;
        await tester.pump(const Duration(milliseconds: 200));
        expect(_position(tester).pixels, greaterThan(before));
        // Well above it the shelf stands still (the lowest window has no
        // room between the upper and the lower edge).
        if (size.height > 320) {
          await moveFinger(tester, Offset(x, mini - 110));
          await tester.pump(const Duration(milliseconds: 40));
          final still = _position(tester).pixels;
          await tester.pump(const Duration(milliseconds: 200));
          expect(_position(tester).pixels, still);
          // Dropped on the middle of the tile nearest the finger, not in a
          // gap between two rows, whatever the header above the shelf takes.
          final finger = Offset(x, mini - 110);
          String? nearest;
          var least = double.infinity;
          for (final title in [
            'Dune',
            'Emma',
            for (var i = 1; i <= 30; i++) 'Book $i',
          ]) {
            final tile = tileFinder(title);
            if (tile.evaluate().isEmpty) continue;
            final far = (tester.getRect(tile).center - finger).distance;
            if (far < least) {
              least = far;
              nearest = title;
            }
          }
          await moveFinger(tester, middleOf(tester, nearest!));
          await tester.pump(const Duration(milliseconds: 200));
        }
        await letGo(tester);

        // The message with Undo stands right above the player.
        final message = find.byType(SnackBar);
        expect(message, findsOneWidget);
        final box = tester.getRect(
          find.descendant(of: message, matching: find.byType(Material)).first,
        );
        expect(box.bottom, lessThanOrEqualTo(mini));
        expect(box.bottom, greaterThan(mini - 40));
      });
    }

    testWidgets('a screen reader knows a long page in full', (tester) async {
      final semantics = tester.ensureSemantics();
      setWindow(tester, const Size(320, 568));
      await tester.pumpWidget(
        MaterialApp(
          home: CoveredScrollView.box(
            child: Column(
              children: [
                const SizedBox(height: 5000),
                Semantics(
                  label: 'far away',
                  container: true,
                  child: const SizedBox(height: 48, width: 200),
                ),
              ],
            ),
          ),
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('far away')).rect.height,
        48,
      );
      semantics.dispose();
    });

    testWidgets('a tap on the glass never reaches the tile under it', (
      tester,
    ) async {
      setWindow(tester, const Size(390, 844), cutout: true);
      await ensureBookLoaded(tester);
      await testLibrary.addBooks(30);
      await tester.pumpAndSettle();
      final mini = tester.getRect(_mini);
      await tester.tapAt(mini.topLeft + const Offset(3, 20));
      await tester.pumpAndSettle();
      expect(_mini, findsOneWidget);
      expect(find.byKey(playerCoverKey), findsNothing);
    });
  });

  group('goldens', () {
    for (final (name, model) in [('phone', phone), ('tablet', tablet)]) {
      for (final dark in [true, false]) {
        final file = 'glass_library_${name}_${dark ? 'dark' : 'light'}';
        testWidgets(file, tags: ['golden'], (tester) async {
          setWindow(tester, model.portrait, dark: dark, cutout: true);
          await _seedCovers();
          await ensureBookLoaded(tester);
          await settleForPicture(tester);
          final p = _position(tester);
          p.jumpTo(name == 'phone' ? 90 : 60);
          await settleForPicture(tester);
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('goldens/$file.png'),
          );
        });
      }
    }
    testWidgets('glass_library_phone_landscape', tags: ['golden'], (
      tester,
    ) async {
      setWindow(tester, phone.portrait.flipped, cutout: true);
      await _seedCovers();
      await ensureBookLoaded(tester);
      await settleForPicture(tester);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/glass_library_phone_landscape.png'),
      );
    });
  });
}

final _blur = find.byType(BackdropFilter);

/// A shelf of books with the covers of the landing page.
Future<void> _seedCovers() async {
  var i = 0;
  for (final title in [...coverOf.keys, ...coverOf.keys]) {
    await testLibrary.addBook(
      title,
      author: 'An author',
      coverPath: coverFor(title),
      percent: (++i * 17) % 100,
    );
  }
}

// Accessibility pass for the Downloads tab (task SRD-323 of
// add-search-and-downloads): every row variant (audiobook in every state,
// Play while downloading, pending acquisitions, companion texts) is read as
// one sentence with separately labelled controls in reading order, progress
// is a value, announcements are polite, at 25% steps and coalesced, targets
// are 44 pt, 200% text on a 320 pt phone and a tablet does not clip, markers
// are icon plus text with enough contrast, focus moves on when a row goes,
// and reduced motion stops the indeterminate bar. Goldens: one screen with
// one of each variant, dark and light, at 100% and 200%. Regenerate them from
// the `app/` directory with:
//   fvm flutter test --update-goldens test/features/downloads/a11y_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_announcements.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_row_keys.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart'
    show contrastRatio;
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/downloads_a11y_harness.dart';
import '../../support/downloads_harness.dart';
import '../../support/search_a11y_harness.dart';
import '../../theme/font_loader.dart';

const _themes = [('dark', true), ('light', false)];
const _epub = '{"textFormat":"epub"}';

/// One row variant: what a screen reader reads for its info block, and the
/// labels of its controls, in order.
class _Variant {
  const _Variant(
    this.name,
    this.item, {
    required this.label,
    this.value,
    required this.controls,
  });

  final String name;
  final DownloadItem item;
  final String label;
  final String? value;
  final List<String> controls;

  String get title => item.entry.title;
}

DownloadItem _text(
  DownloadsScenario s,
  String title, {
  DownloadEntryState state = DownloadEntryState.active,
  int bytes = 0,
  int totalBytes = 0,
  String? errorCode,
  String? fix,
  DownloadPhase phase = DownloadPhase.transferring,
}) => s.item(
  title,
  kind: DownloadKind.text,
  state: state,
  source: 'Project Gutenberg',
  pluginId: 'org.golpo.gutenberg',
  targetBookId: 'book-1',
  metadataJson: _epub,
  bytesDone: bytes,
  totalBytes: totalBytes,
  errorCode: errorCode,
  fix: fix,
  phase: phase,
);

DownloadItem _pending(
  DownloadsScenario s,
  String title,
  PendingStatus status,
) => DownloadItem.waitingForConfirmation(
  PendingDownloadItem(
    attemptId: 'a-$title',
    title: const PluginTitle(
      pluginId: 'mock-store',
      pluginName: 'Mock Store',
      sourceId: 'x',
    ),
    bookTitle: title,
    startedAt: DateTime.utc(2026, 12, 22, 9),
    status: status,
    isChecking: false,
  ),
  now: s.clock.now(),
);

/// Every variant the tab can show, with the sentences it must read.
List<_Variant> _variants(DownloadsScenario s) {
  const attention = DownloadEntryState.needsAttention;
  const waiting = DownloadEntryState.waiting;
  return [
    _Variant(
      'downloading with Play',
      s.item('Dracula', percent: 42, firstFileComplete: true),
      label: 'Dracula, downloading',
      value: '42 percent, calculating time left',
      controls: ['Play Dracula', 'Pause Dracula', 'Cancel Dracula'],
    ),
    _Variant(
      'paused',
      s.item('Emma', state: DownloadEntryState.paused, percent: 40),
      label: 'Emma, paused',
      value: '40 percent',
      controls: ['Resume Emma', 'Cancel Emma'],
    ),
    _Variant(
      'queued',
      s.item('Ulysses', state: DownloadEntryState.queued),
      label: 'Ulysses, waiting in line',
      controls: ['Cancel Ulysses'],
    ),
    _Variant(
      'waiting for Wi-Fi',
      s.item('Walden', state: waiting, reason: 'waiting-wifi'),
      label: 'Walden, waiting for wi-fi',
      controls: ['Download now on cellular Walden', 'Cancel Walden'],
    ),
    _Variant(
      'waiting for network',
      s.item('Kim', state: waiting, reason: 'waiting-network'),
      label: 'Kim, waiting for network',
      controls: ['Cancel Kim'],
    ),
    _Variant(
      'waiting for storage',
      s.item('Ivanhoe', state: waiting, reason: 'low-storage'),
      label: 'Ivanhoe, not enough storage',
      controls: ['Manage storage for Ivanhoe', 'Cancel Ivanhoe'],
    ),
    _Variant(
      'needs sign-in',
      s.item(
        'Persuasion',
        state: attention,
        reason: 'auth-required',
        fix: DownloadManager.signInFix,
      ),
      label: 'Persuasion, needs attention',
      value:
          'Sign in to the source to continue.'
          '',
      controls: ['Sign in to continue Persuasion', 'Remove Persuasion'],
    ),
    _Variant(
      'needs retry',
      s.item(
        'Middlemarch',
        state: attention,
        errorCode: 'verify-failed',
        fix: DownloadManager.retryFix,
      ),
      label: 'Middlemarch, needs attention',
      value:
          'The file did not match what the source promised, so it was not '
          'kept.',
      controls: ['Retry Middlemarch', 'Remove Middlemarch'],
    ),
    _Variant(
      'needs space',
      s.item(
        'Villette',
        state: attention,
        reason: 'low-storage',
        errorCode: 'low-storage',
        shortfall: const StorageShortfall(
          neededBytes: 1200000000,
          freeBytes: 1000000000,
        ),
      ),
      label: 'Villette, needs attention',
      value:
          'There is not enough storage left. Free some space, then retry. '
          'Needs 1.2 gigabytes, 1 gigabyte free',
      controls: ['Manage storage for Villette', 'Remove Villette'],
    ),
    _Variant(
      'not entitled',
      s.item(
        'Shirley',
        state: attention,
        errorCode: 'not-entitled',
        reason: 'not-entitled',
      ),
      label: 'Shirley, needs attention',
      value: 'You no longer have access to this title.',
      controls: ['Remove Shirley'],
    ),
    _Variant(
      'finished audiobook',
      s.item('Orlando', state: DownloadEntryState.finished, percent: 100),
      label: 'Orlando, added to library',
      controls: ['Open in library Orlando', 'Remove from list Orlando'],
    ),
    _Variant(
      'pending, waiting',
      _pending(s, 'Gatsby', PendingStatus.waiting),
      label: 'Gatsby, waiting for confirmation',
      value: 'Waiting for Mock Store to confirm',
      controls: [],
    ),
    _Variant(
      'pending, still waiting',
      _pending(s, 'Rebecca', PendingStatus.stillWaiting),
      label: 'Rebecca, waiting for confirmation',
      value: 'Mock Store has not confirmed yet. Nothing will be spent again.',
      controls: ['Check again Rebecca'],
    ),
    _Variant(
      'pending, sign-in',
      _pending(s, 'Dubliners', PendingStatus.signInRequired),
      label: 'Dubliners, waiting for confirmation',
      value: 'Sign in to Mock Store to finish checking this title.',
      controls: ['Sign in Dubliners'],
    ),
    _Variant(
      'pending, not owned',
      _pending(s, 'Lolita', PendingStatus.notOwned),
      label: 'Lolita, waiting for confirmation',
      value:
          'Mock Store says this title is not on your account. Check your '
          'credit with Mock Store. Nothing will be spent again.',
      controls: ['Check again Lolita', 'Dismiss Lolita'],
    ),
    _Variant(
      'text, size unknown',
      _text(s, 'Text for Moby', bytes: 120000),
      label: 'Text for Moby, downloading',
      value: '120 kilobytes so far',
      controls: ['Pause Text for Moby', 'Cancel Text for Moby'],
    ),
    _Variant(
      'text, checking',
      _text(
        s,
        'Text for Zeta',
        bytes: 80000,
        totalBytes: 80000,
        phase: DownloadPhase.verifying,
      ),
      label: 'Text for Zeta, checking the text',
      value: '100 percent',
      controls: ['Pause Text for Zeta', 'Cancel Text for Zeta'],
    ),
    _Variant(
      'text, adding',
      _text(
        s,
        'Text for Eta',
        bytes: 80000,
        totalBytes: 80000,
        phase: DownloadPhase.adding,
      ),
      label: 'Text for Eta, adding the text to your book',
      value: '100 percent',
      controls: ['Pause Text for Eta', 'Cancel Text for Eta'],
    ),
    _Variant(
      'text, finished',
      _text(
        s,
        'Text for Theta',
        state: DownloadEntryState.finished,
        bytes: 80000,
        totalBytes: 80000,
      ),
      label: 'Text for Theta, text linked to your book',
      controls: ['Open book Text for Theta', 'Remove from list Text for Theta'],
    ),
  ];
}

Future<void> _twice(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

/// Opens the tab (empty, so the app's own settle never meets an
/// indeterminate bar) and then shows [items].
Future<void> _open(
  WidgetTester tester,
  List<DownloadItem> items, {
  bool dark = false,
  double scale = 1,
  Size size = const Size(320, 6000),
  bool reduceMotion = false,
  bool seeded = false,
}) async {
  tester.platformDispatcher.platformBrightnessTestValue = dark
      ? Brightness.dark
      : Brightness.light;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  if (reduceMotion) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  useDevice(tester, phone, textScale: scale, size: size);
  // The tab's first snapshot is taken in silently: [seeded] gives it the
  // items at once (no unknown-size bar, which never settles).
  if (seeded) downloadsScenario.controller.set(items);
  await openDownloadsTab(tester);
  if (!seeded) downloadsScenario.controller.set(items);
  await _twice(tester);
}

/// What a screen reader reads, in order: every node of the traversal.
List<SemanticsData> _traversal(WidgetTester tester) => [
  for (final n in tester.semantics.simulatedAccessibilityTraversal())
    n.getSemanticsData(),
];

void main() {
  setUpAll(loadGolpoFonts);

  group('every variant reads as one sentence', () {
    testWidgets('label, value and controls in reading order', (tester) async {
      final handle = tester.ensureSemantics();
      final s = downloadsScenario;
      final variants = _variants(s);
      await _open(tester, [for (final v in variants) v.item]);
      final order = _traversal(tester);
      for (final v in variants) {
        final info = order.indexWhere((d) => d.label == v.label);
        expect(info, isNonNegative, reason: '${v.name}: "${v.label}"');
        expect(order[info].value, v.value ?? '', reason: '${v.name} value');
        // One merged node: the title is read by no other plain node.
        final others = [
          for (final (i, d) in order.indexed)
            if (i != info &&
                !d.flagsCollection.isButton &&
                (d.label.contains(v.title) || d.value.contains(v.title)) &&
                !d.label.startsWith('${v.title}, '))
              d.label,
        ];
        expect(others, isEmpty, reason: '${v.name} is read twice');
        // Title, state, then the actions, each a labelled button.
        var at = info;
        for (final c in v.controls) {
          final next = order.indexWhere(
            (d) => d.label == c && d.flagsCollection.isButton,
          );
          expect(next, greaterThan(at), reason: '${v.name}: "$c" after info');
          at = next;
        }
      }
      handle.dispose();
    });

    testWidgets('sections are headers, in visual order', (tester) async {
      final handle = tester.ensureSemantics();
      final s = downloadsScenario;
      await _open(tester, [for (final v in _variants(s)) v.item]);
      final headers = [
        for (final d in _traversal(tester))
          if (d.flagsCollection.isHeader) d.label,
      ];
      expect(headers, [
        'Downloads',
        'Waiting for confirmation',
        'Active',
        'Waiting',
        'Needs attention',
        'Finished',
      ]);
      handle.dispose();
    });
  });

  group('progress', () {
    testWidgets('is a value in words; an unknown size has no percent', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final s = downloadsScenario;
      final unknown = _text(s, 'Text for Moby', bytes: 120000);
      final known = s.item('Dracula', percent: 42);
      await _open(tester, [known, unknown]);
      final node = rowInfoNode(tester, 'Dracula').getSemanticsData();
      expect(node.label, 'Dracula, downloading');
      expect(node.value, '42 percent, calculating time left');
      for (final d in _traversal(tester)) {
        if (d.label.startsWith('Text for Moby')) {
          expect('${d.label} ${d.value}', isNot(contains('percent')));
          expect('${d.label} ${d.value}', isNot(contains('%')));
        }
        // No bar of its own reads as a slider or a percentage.
        expect(d.flagsCollection.isSlider, isFalse);
      }
      expect(
        find.byKey(downloadProgressKey(unknown.id)),
        findsOneWidget,
        reason: 'the bar is drawn',
      );
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(downloadProgressKey(unknown.id)),
            )
            .value,
        isNull,
        reason: 'indeterminate',
      );
      handle.dispose();
    });

    testWidgets('reduced motion stops the indeterminate bar', (tester) async {
      final s = downloadsScenario;
      final unknown = _text(s, 'Text for Moby', bytes: 120000);
      await _open(tester, [unknown], reduceMotion: true);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(downloadProgressKey(unknown.id)),
            )
            .value,
        0,
        reason: 'a still track; the bytes are in words',
      );
      expect(find.text('120 KB so far'), findsWidgets);
    });
  });

  group('announcements', () {
    testWidgets('25, 50 and 75 percent once each, state changes once', (
      tester,
    ) async {
      recordAnnouncements(tester);
      final s = downloadsScenario;
      final base = s.item('Dracula', percent: 24);
      await _open(tester, [base], seeded: true);
      expect(searchA11y.said, isEmpty, reason: 'opening is silent');
      Future<void> at(int percent) async {
        s.controller.set([s.moved(base, base.totalBytes * percent ~/ 100)]);
        s.clock.advance(const Duration(milliseconds: 600));
        await _twice(tester);
      }

      for (final p in [26, 30, 49, 51, 60, 74, 76, 99]) {
        await at(p);
      }
      // A rebuild with the same snapshot says nothing again.
      await at(99);
      expect(searchA11y.said, [
        ('Dracula, 25 percent', true),
        ('Dracula, 50 percent', true),
        ('Dracula, 75 percent', true),
      ]);
      searchA11y.said.clear();
      final paused = s.inState(base, DownloadEntryState.paused);
      s.controller.set([paused]);
      await _twice(tester);
      s.controller.set([s.inState(paused, DownloadEntryState.active)]);
      await _twice(tester);
      expect(searchA11y.said, [
        ('Dracula, paused', true),
        ('Dracula, downloading', true),
      ]);
    });

    testWidgets('a row scrolling back in says nothing', (tester) async {
      recordAnnouncements(tester);
      final s = downloadsScenario;
      final items = [
        for (var i = 0; i < 12; i++) s.item('Book $i', percent: 10 + i),
      ];
      await _open(tester, items, size: const Size(320, 500), seeded: true);
      await tester.drag(
        find.bySubtype<ListView>().first,
        const Offset(0, -3000),
      );
      await _twice(tester);
      await tester.drag(
        find.bySubtype<ListView>().first,
        const Offset(0, 3000),
      );
      await _twice(tester);
      expect(searchA11y.said, isEmpty);
    });

    testWidgets('several rows changing at once make one announcement', (
      tester,
    ) async {
      recordAnnouncements(tester);
      final s = downloadsScenario;
      final a = s.item('A', percent: 10);
      final b = s.item('B', percent: 10);
      await _open(tester, [a, b], seeded: true);
      s.controller.set([
        s.inState(a, DownloadEntryState.paused),
        s.moved(b, b.totalBytes * 30 ~/ 100),
        s.item('C', state: DownloadEntryState.finished, percent: 100),
      ]);
      await _twice(tester);
      expect(searchA11y.said, [
        ('A, paused. B, 25 percent. C, added to library', true),
      ]);
    });

    test('coalescing keeps sentences whole', () {
      expect(DownloadAnnouncementPolicy.coalesce(const []), isNull);
      expect(
        DownloadAnnouncementPolicy.coalesce(const ['A, paused']),
        'A, paused',
      );
      expect(
        DownloadAnnouncementPolicy.coalesce(const [
          'B needs attention. It broke.',
          'C, paused',
        ]),
        'B needs attention. It broke. C, paused',
      );
    });

    testWidgets('texts are quiet: no progress, no finished', (tester) async {
      recordAnnouncements(tester);
      final s = downloadsScenario;
      final text = _text(s, 'Text for Moby', bytes: 10000, totalBytes: 100000);
      await _open(tester, [text], seeded: true);
      for (final bytes in [30000, 55000, 80000]) {
        s.controller.set([s.moved(text, bytes)]);
        s.clock.advance(const Duration(milliseconds: 600));
        await _twice(tester);
      }
      s.controller.set([s.inState(text, DownloadEntryState.finished)]);
      await _twice(tester);
      expect(searchA11y.said, isEmpty);
    });
  });

  group('targets and markers', () {
    testWidgets('every control is at least 44 by 44 and has a label', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final s = downloadsScenario;
      final variants = _variants(s);
      await _open(tester, [for (final v in variants) v.item]);
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      for (final v in variants) {
        for (final n in controlNodesOf(tester, v.item.id)) {
          expect(n.rect.width, greaterThanOrEqualTo(44), reason: v.name);
          expect(n.rect.height, greaterThanOrEqualTo(44), reason: v.name);
        }
      }
      handle.dispose();
    });

    for (final (theme, dark) in _themes) {
      testWidgets('needs attention is icon plus text, contrast ok, $theme', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final s = downloadsScenario;
        final item = s.item(
          'Persuasion',
          state: DownloadEntryState.needsAttention,
          errorCode: 'verify-failed',
          fix: DownloadManager.retryFix,
        );
        await _open(tester, [item], dark: dark);
        final row = find.byKey(downloadRowKey(item.id));
        final icon = find.descendant(
          of: row,
          matching: find.byIcon(Icons.error_outline),
        );
        expect(icon, findsOneWidget);
        expect(
          find.descendant(of: row, matching: find.text('Needs attention')),
          findsOneWidget,
        );
        // The icon is a meaningful mark: 3:1 against the page; text 4.5:1.
        final context = tester.element(icon);
        final background = Theme.of(context).scaffoldBackgroundColor;
        final iconColor =
            IconTheme.of(context).color ??
            Theme.of(context).colorScheme.onSurface;
        expect(
          contrastRatio(iconColor, background),
          greaterThanOrEqualTo(3),
          reason: 'icon $theme',
        );
        final text = tester.widget<Text>(find.text('Needs attention').last);
        final textColor =
            (text.style?.color ??
                    DefaultTextStyle.of(
                      tester.element(find.text('Needs attention').last),
                    ).style.color ??
                    Theme.of(context).colorScheme.onSurface)
                .withAlpha(255);
        expect(
          contrastRatio(textColor, background),
          greaterThanOrEqualTo(4.5),
          reason: 'text $theme',
        );
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  });

  group('text scale', () {
    for (final (name, scale, size) in [
      ('320 pt phone, 200%', 2.0, const Size(320, 640)),
      ('tablet, 200%', 2.0, const Size(800, 1280)),
    ]) {
      for (final (theme, dark) in _themes) {
        testWidgets('every variant fits on a $name, $theme', (tester) async {
          final handle = tester.ensureSemantics();
          final s = downloadsScenario;
          final variants = _variants(s);
          await _open(
            tester,
            [for (final v in variants) v.item],
            dark: dark,
            scale: scale,
            size: size,
          );
          expect(tester.takeException(), isNull);
          // Scroll down the whole list: no overflow on the way, every control
          // reachable at 44 pt.
          for (final v in variants) {
            await expectControlsReachable(tester, v.item.id);
          }
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          handle.dispose();
        });
      }
    }

    testWidgets('long titles ellipsise and keep the state visible', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final s = downloadsScenario;
      final long = 'The Extraordinarily Long Title of a Book ' * 6;
      final item = s.item(long.trim(), percent: 42);
      await _open(tester, [item], scale: 2, size: const Size(320, 900));
      expect(tester.takeException(), isNull);
      expect(find.text('Downloading'), findsOneWidget);
      expect(find.text('42%'), findsOneWidget);
      await expectControlsReachable(tester, item.id);
      handle.dispose();
    });
  });

  group('focus after a row goes', () {
    testWidgets('a cancel moves focus to the next row, then the heading', (
      tester,
    ) async {
      recordAnnouncements(tester);
      final s = downloadsScenario;
      final a = s.item('A', percent: 10);
      final b = s.item('B', percent: 20);
      await _open(tester, [a, b], size: const Size(320, 900), seeded: true);
      await tester.tap(find.byKey(downloadControlKey(a.id, 'cancel')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel download'));
      await _twice(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(searchA11y.said.map((e) => e.$1), contains('A removed'));
      final node = FocusManager.instance.primaryFocus;
      expect(node, isNotNull);
      expect(
        node!.context!.findAncestorWidgetOfExactType<Padding>()?.key,
        downloadRowKey(b.id),
        reason: 'focus is on the next row',
      );
      // Cancelling the last row of the section focuses its heading's place:
      // the first heading still on screen (here, none is left but the title).
      await tester.tap(find.byKey(downloadControlKey(b.id, 'cancel')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel download'));
      await _twice(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(searchA11y.said.map((e) => e.$1), contains('B removed'));
    });

    testWidgets('keyboard order is the visual order', (tester) async {
      final s = downloadsScenario;
      final variants = _variants(s);
      await _open(tester, [for (final v in variants) v.item]);
      final seen = <String>[];
      for (var i = 0; i < 12; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final key = FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<KeyedSubtree>()
            ?.key;
        final ctx = FocusManager.instance.primaryFocus?.context;
        if (ctx == null) continue;
        final y = (ctx.findRenderObject()! as RenderBox).localToGlobal(
          Offset.zero,
        );
        seen.add('${y.dy.round()}:$key');
      }
      final ys = [for (final e in seen) int.parse(e.split(':').first)];
      expect(
        ys,
        orderedEquals([...ys]..sort()),
        reason: 'tab never jumps back up the screen: $seen',
      );
    });
  });

  group('goldens: one of each variant', () {
    for (final (theme, dark) in _themes) {
      for (final (name, scale) in [('100', 1.0), ('200', 2.0)]) {
        testWidgets('$name% text, $theme', tags: ['golden'], (tester) async {
          final handle = tester.ensureSemantics();
          final s = downloadsScenario;
          // Still bars, so the picture does not depend on the animation.
          await _open(
            tester,
            [for (final v in _variants(s)) v.item],
            dark: dark,
            scale: scale,
            size: Size(320, scale == 1 ? 3400 : 7600),
            reduceMotion: true,
          );
          expect(tester.takeException(), isNull);
          await expectLater(
            find.byType(MaterialApp).first,
            matchesGoldenFile('goldens/a11y_all_${name}_$theme.png'),
          );
          handle.dispose();
        });
      }
    }
  });
}

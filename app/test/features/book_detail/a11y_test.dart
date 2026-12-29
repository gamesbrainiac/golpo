// Accessibility and layout pass for the plugin book detail screen (task
// SRD-213 of add-search-and-downloads; spec "Detail screen accessibility and
// layout"; openspec config: screen reader labels, 44 pt targets, text
// scaling). Every state is opened on a 320 pt wide phone at 200% text in the
// dark and the light theme and checked for: a label on every tap target,
// targets of at least 44 by 44 pt, text contrast, no overflow, no live region
// (announcements are sent once) and a reachable primary action. Each state
// also has a golden. Regenerate them from the `app/` directory with:
//   fvm flutter test --update-goldens test/features/book_detail/a11y_test.dart

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_announcements.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';
import 'package:golpo/features/book_detail/plugin_sample_control.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/book_detail_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/search_a11y_harness.dart';
import '../../support/search_harness.dart';
import '../../theme/font_loader.dart';

/// What the detail screen said (the Search tab's own section line is not).
List<(String, bool)> _said() => [
  for (final s in searchA11y.said)
    if (!s.$1.endsWith(' result') && !s.$1.endsWith(' results')) s,
];

const _themes = [('dark', true), ('light', false)];

const _longTitle =
    'The Complete Annotated Collected Works of an Extraordinarily Prolific '
    'Author, Volume One';

final _longDescription = List.filled(
  40,
  'A tale of a count in Transylvania and the people who hunt him.',
).join(' ');

PluginBookDetails _full({
  String title = 'Dracula',
  PluginAvailability availability = const CreditAvailability(1),
  List<AcquireMethod> methods = const [AcquireMethod.credit],
  Uri? sampleUrl,
}) => draculaDetails(
  title: title,
  availability: availability,
  methods: methods,
  narrators: const ['Alex Clarke', 'Another Narrator'],
  durationSeconds: 12 * 3600 + 1800,
  description: _longDescription,
  sizeBytes: 120 * 1024 * 1024,
  chapters: scenarioChapters(24, first: 'A very long first chapter title'),
  sampleUrl: sampleUrl,
);

/// Runs every check on what is on screen, then compares the golden.
Future<void> _audit(
  WidgetTester tester,
  String name,
  bool dark, {
  bool golden = true,
}) async {
  final handle = tester.ensureSemantics();
  try {
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '$name overflows');
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    // The project's rule is 44 by 44 pt (not Android's 48 dp).
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    for (final node in tester.semantics.simulatedAccessibilityTraversal()) {
      expect(
        node.getSemanticsData().flagsCollection.isLiveRegion,
        isFalse,
        reason: 'announcements are sent once, not through live regions',
      );
    }
    // The primary action is on screen (pinned) without scrolling to the end.
    final primary = find.byKey(pluginBookPrimaryKey);
    final retry = find.byKey(pluginBookRetryKey);
    final action = primary.evaluate().isNotEmpty ? primary : retry;
    if (action.evaluate().isNotEmpty) {
      final view = tester.view.physicalSize / tester.view.devicePixelRatio;
      final r = tester.getRect(action);
      expect(r.top, greaterThanOrEqualTo(0), reason: '$name action visible');
      expect(r.bottom, lessThanOrEqualTo(view.height));
    }
    if (golden) {
      await expectLater(
        find.byType(MaterialApp).first,
        matchesGoldenFile(
          'goldens/a11y_${name}_${dark ? 'dark' : 'light'}.png',
        ),
      );
    }
  } finally {
    handle.dispose();
  }
}

Future<void> _open(WidgetTester tester, {required bool dark}) async {
  tester.platformDispatcher.platformBrightnessTestValue = dark
      ? Brightness.dark
      : Brightness.light;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  // The Search tab's first row sits behind the navigation bar on a short
  // narrow phone: open tall, then shrink to the phone.
  useNarrowPhone(tester, height: 1100);
  await openBookFromSearch(tester);
  useNarrowPhone(tester);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadGolpoFonts);

  for (final (theme, dark) in _themes) {
    group('book detail at 200% text on 320 pt, $theme theme', () {
      testWidgets('loading', tags: ['golden'], (tester) async {
        bookScenario
          ..details = _full(title: _longTitle)
          ..holdDetails();
        await _open(tester, dark: dark);
        await _audit(tester, 'loading', dark);
        bookScenario.releaseDetails();
        await tester.pumpAndSettle();
      });

      testWidgets('loaded, top and end', tags: ['golden'], (tester) async {
        bookScenario.details = _full(title: _longTitle);
        await _open(tester, dark: dark);
        await _audit(tester, 'loaded', dark);
        await tester.drag(
          find.bySubtype<CustomScrollView>(),
          const Offset(0, -30000),
        );
        await _audit(tester, 'loaded_end', dark);
      });

      testWidgets('with a sample', tags: ['golden'], (tester) async {
        final pluginId = pluginScenario.plugin('Mock Store').id;
        bookScenario.allowlists[pluginId] = DomainAllowlist.parse([
          ...pluginScenario.plugin('Mock Store').network,
          'samples.example.org',
        ]);
        bookScenario.details = _full(
          sampleUrl: Uri.parse('https://samples.example.org/dracula.mp3'),
        );
        await _open(tester, dark: dark);
        await tester.scrollUntilVisible(
          find.byKey(pluginSampleButtonKey),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(pluginSampleButtonKey));
        await tester.pumpAndSettle();
        await _audit(tester, 'sample', dark);
      });

      testWidgets('free and ready to download', tags: ['golden'], (
        tester,
      ) async {
        bookScenario
          ..details = _full(
            availability: const FreeAvailability(),
            methods: const [AcquireMethod.free],
          )
          ..account = const AcquisitionAccount.none();
        await _open(tester, dark: dark);
        await _audit(tester, 'free', dark);
      });

      testWidgets('sign-in required', tags: ['golden'], (tester) async {
        bookScenario
          ..details = _full()
          ..account = const AcquisitionAccount.signedOut();
        await _open(tester, dark: dark);
        await _audit(tester, 'signed_out', dark);
      });

      testWidgets('error', tags: ['golden'], (tester) async {
        bookScenario
          ..details = _full(title: _longTitle)
          ..detailsError = const AcquisitionCallError('network');
        await _open(tester, dark: dark);
        await _audit(tester, 'error', dark);
      });

      testWidgets('rate limited', tags: ['golden'], (tester) async {
        bookScenario
          ..details = _full()
          ..detailsError = const AcquisitionCallError(
            'rate-limited',
            retryAfterSeconds: 30,
          );
        await _open(tester, dark: dark);
        await _audit(tester, 'rate_limited', dark);
      });

      testWidgets('offline', tags: ['golden'], (tester) async {
        bookScenario.details = _full();
        searchScenario.connectivity.isOnline = true;
        bookScenario.connectivity.isOnline = false;
        await _open(tester, dark: dark);
        await _audit(tester, 'offline', dark);
      });
    });
  }

  group('announcements', () {
    testWidgets('details loaded: polite, once, nothing on rebuild', (
      tester,
    ) async {
      recordAnnouncements(tester);
      bookScenario.details = _full();
      await openBookFromSearch(tester);
      expect(_said(), [('Details loaded', true)]);
      useNarrowPhone(tester);
      await tester.pumpAndSettle();
      await tester.drag(
        find.bySubtype<CustomScrollView>(),
        const Offset(0, -500),
      );
      await tester.pumpAndSettle();
      expect(_said(), hasLength(1));
    });

    testWidgets('a failure is said once and again after Try again', (
      tester,
    ) async {
      recordAnnouncements(tester);
      bookScenario
        ..details = _full()
        ..detailsError = const AcquisitionCallError('network');
      await openBookFromSearch(tester);
      expect(_said(), hasLength(1));
      expect(_said().single.$1, startsWith('Mock Store: '));
      await tester.tap(find.byKey(pluginBookRetryKey));
      await tester.pumpAndSettle();
      expect(_said(), hasLength(2));
      expect(_said().every((s) => s.$2), isTrue);
    });

    testWidgets('an unplayable sample is said once', (tester) async {
      recordAnnouncements(tester);
      await openBookDetailWithSample(
        tester,
        title: 'Dracula',
        source: 'Mock Store',
        sample: brokenSampleUrl,
        broken: true,
      );
      searchA11y.said.clear();
      await tester.tap(find.byKey(pluginSampleButtonKey));
      await tester.pumpAndSettle();
      expect(searchA11y.said, [('Sample unavailable', true)]);
    });

    testWidgets('"Added to downloads" is polite and focus stays', (
      tester,
    ) async {
      recordAnnouncements(tester);
      bookScenario.details = _full();
      await openBookFromSearch(tester);
      searchA11y.said.clear();
      final focus = FocusManager.instance.primaryFocus;
      announceDownloadAdded(tester.element(find.byKey(pluginBookPrimaryKey)));
      await tester.pump();
      expect(searchA11y.said, [('Added to downloads', true)]);
      expect(FocusManager.instance.primaryFocus, same(focus));
    });
  });

  group('semantics', () {
    testWidgets('reads in the spec order with headings', (tester) async {
      bookScenario.details = _full();
      await openBookFromSearch(tester);
      final handle = tester.ensureSemantics();
      // Texts of a column merge into one node: compare where each starts.
      final spoken = [
        for (final n in tester.semantics.simulatedAccessibilityTraversal())
          n.label,
      ].join('\n');
      int at(String start) {
        final i = spoken.indexOf(start);
        expect(i, isNonNegative, reason: '$start in $spoken');
        return i;
      }

      final order = [
        at('Cover of Dracula'),
        at('\nDracula'),
        at('Bram Stoker'),
        at('Narrated by'),
        at('12 hours'),
        at('Size'),
        at('5 credits'),
        at('Use 1 credit'),
        at('Description'),
      ];
      expect(order, [...order]..sort());
      expect(find.bySemanticsLabel('Cover of Dracula'), findsOneWidget);
      expect(headingLabels(tester).map((l) => l.trim()), [
        'Dracula',
        'Description',
      ]);
      await tester.scrollUntilVisible(
        find.byKey(pluginBookChaptersToggleKey),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(headingLabels(tester), contains(startsWith('Chapters (24)')));
      handle.dispose();
    });

    testWidgets('chapters and Show all chapters are reachable and labelled', (
      tester,
    ) async {
      bookScenario.details = _full();
      await openBookFromSearch(tester);
      final handle = tester.ensureSemantics();
      await tester.scrollUntilVisible(
        find.byKey(pluginBookChaptersToggleKey),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      final node = tester.getSemantics(find.text('Show all chapters'));
      expect(node.label, 'Show all chapters');
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(node.rect.height, greaterThanOrEqualTo(44));
      handle.dispose();
    });

    testWidgets('the sample reads its title, and Stop says what it stops', (
      tester,
    ) async {
      await openBookDetailWithSample(
        tester,
        title: 'Dracula',
        source: 'Mock Store',
        sample: 'https://samples.example.org/dracula.mp3',
      );
      final handle = tester.ensureSemantics();
      expect(
        tester.getSemantics(find.byKey(pluginSampleButtonKey)).label,
        'Play sample of Dracula',
      );
      await tester.tap(find.byKey(pluginSampleButtonKey));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.byKey(pluginSampleStopKey)).label,
        'Stop sample',
      );
      handle.dispose();
    });
  });
}

// Accessibility and offline pass for the linking flows (task TXT-123 of
// add-companion-texts): the Companion text card in every state, the
// confirmations, the Link a text screen, the Choose an audiobook sheet and
// Unlinked texts. Each state is read as one sentence with labelled actions in
// reading order; every outcome is announced politely exactly once (exact
// lists below); targets are 44 pt; 200% text fits on a 320 pt phone and a
// tablet; focus goes where the user needs it; progress is a value; and the
// airplane-mode cases (file link with no network use, Find a text offline and
// its recovery, a text download waiting for the network, Download again
// offline, a search that gives up) behave. The review screens are task 3.13's.
// Goldens of the card states, the Link screen and the dialogs are in
// card_test.dart, text_download_ui_test.dart, link_screen_test.dart,
// replace_unlink_test.dart and unlinked_list_test.dart; the Choose sheet's are
// here. Regenerate them from `app/` with:
//   fvm flutter test --update-goldens test/features/companion_text/a11y_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/add_file/add_text_file.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_port.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_sheet.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/features/companion_text/link/link_text_port.dart';
import 'package:golpo/features/companion_text/link/link_text_row.dart';
import 'package:golpo/features/companion_text/link/link_text_screen.dart';
import 'package:golpo/features/companion_text/link/link_text_strings.dart';
import 'package:golpo/features/companion_text/unlinked/unlinked_texts_port.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart'
    show contrastRatio;
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/settings/unlinked_texts_screen.dart';
import 'package:golpo/platform/connectivity/connectivity_providers.dart';
import 'package:golpo/platform/connectivity/platform_connectivity.dart';
import 'package:golpo/platform/text_picker/fake_text_file_picker.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/choose_audiobook_harness.dart';
import '../../support/downloads_harness.dart';
import '../../support/link_text_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/search_a11y_harness.dart';
import '../../support/search_harness.dart';
import '../../theme/font_loader.dart';
import 'add_file_card_port.dart';
import 'fake_card_port.dart';
import 'fake_link_text_port.dart';
import 'fake_text_link_gateway.dart';
import 'fake_unlinked_texts_port.dart';

const _themes = [('dark', true), ('light', false)];

/// A connectivity that counts every read, so a test can prove that a flow
/// never looked at the network.
final class _RecordingConnectivity implements AppConnectivity {
  _RecordingConnectivity({this.online = true});

  bool online;
  var reads = 0;

  @override
  bool get isOnline {
    reads++;
    return online;
  }

  @override
  NetworkKind get kind {
    reads++;
    return NetworkKind.wifi;
  }

  @override
  Stream<bool> get changes {
    reads++;
    return const Stream.empty();
  }

  @override
  Stream<NetworkKind> get kindChanges {
    reads++;
    return const Stream.empty();
  }
}

DownloadItem _text(
  DownloadsScenario s, {
  DownloadEntryState state = DownloadEntryState.active,
  int bytes = 0,
  int total = 0,
  String? reason,
  String? errorCode,
  String? fix,
  DownloadPhase phase = DownloadPhase.transferring,
}) => s.item(
  'Text for Dracula',
  kind: DownloadKind.text,
  state: state,
  source: 'Project Gutenberg',
  targetBookId: 'b1',
  metadataJson: '{"textFormat":"epub"}',
  bytesDone: bytes,
  totalBytes: total,
  reason: reason,
  errorCode: errorCode,
  fix: fix,
  phase: phase,
);

class _Rig {
  _Rig(this.port, this.connectivity) : s = downloadsScenario;
  final FakeCardPort port;
  final _RecordingConnectivity connectivity;
  final DownloadsScenario s;
}

Future<_Rig> _pump(
  WidgetTester tester, {
  CompanionTextCardPort? cardPort,
  CompanionCardState service = const CardUnlinked(),
  List<DownloadItem> items = const [],
  bool dark = true,
  double textScale = 1,
  Size size = const Size(390, 900),
  bool reduceMotion = false,
  bool online = true,
  Widget Function(Widget card)? wrap,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  if (reduceMotion) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  final port = cardPort is FakeCardPort ? cardPort : FakeCardPort(service);
  final connectivity = _RecordingConnectivity(online: online);
  final rig = _Rig(port, connectivity);
  rig.s.controller.set(items);
  const card = CompanionTextCard(bookId: 'b1');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        companionTextCardPortProvider.overrideWithValue(cardPort ?? port),
        downloadsControllerProvider.overrideWithValue(rig.s.controller),
        companionTextReadProvider.overrideWithValue(null),
        companionCardBookTitleProvider.overrideWith(
          (ref, id) async => 'Dracula',
        ),
        platformConnectivityProvider.overrideWithValue(connectivity),
      ],
      child: MaterialApp(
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
            child: wrap == null ? card : wrap(card),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return rig;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// What a screen reader visits, in order.
List<SemanticsData> _traversal(WidgetTester tester) => [
  for (final n in tester.semantics.simulatedAccessibilityTraversal())
    n.getSemanticsData(),
];

/// The labels (and values, when there is one) of the traversal.
List<String> _spoken(WidgetTester tester) => [
  for (final d in _traversal(tester))
    if (d.label.isNotEmpty || d.value.isNotEmpty)
      d.value.isEmpty ? d.label : '${d.label} | ${d.value}',
];

void _expectInOrder(List<String> spoken, List<String> expected, String why) {
  var at = -1;
  for (final e in expected) {
    final next = spoken.indexWhere((s) => s == e || s.startsWith(e), at + 1);
    expect(next, greaterThan(at), reason: '$why: "$e" after $at in $spoken');
    at = next;
  }
}

const _failures = <String, CardFailure>{
  'DRM': CardFailure(CardFailureKind.drm),
  'unsupported': CardFailure(CardFailureKind.unsupported),
  'too large': CardFailure(CardFailureKind.tooLarge),
  'no space': CardFailure(
    CardFailureKind.noSpace,
    neededBytes: 3200000,
    availableBytes: 1100000,
  ),
};

void main() {
  setUpAll(loadGolpoFonts);

  group('reading order: the state sentence first, then the actions', () {
    testWidgets('none', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester);
      final heading = _traversal(tester)
          .firstWhere((d) => d.label == 'Companion text');
      expect(heading.flagsCollection.isHeader, isTrue);
      _expectInOrder(_spoken(tester), [
        'Companion text',
        CompanionCardText.unlinkedExplanation,
        'Find a text',
        'Add a file',
      ], 'unlinked');
      handle.dispose();
    });

    testWidgets('converting: a value, never an invented percentage', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, service: const CardConverting(fraction: 0.4));
      _expectInOrder(_spoken(tester), [
        'Preparing the text | 40 percent',
        'Cancel preparing the text',
      ], 'converting');
      handle.dispose();
    });

    testWidgets('converting with an unknown fraction has no value', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, service: const CardConverting());
      final spoken = _spoken(tester);
      expect(spoken, contains('Preparing the text'));
      expect(spoken.where((s) => s.contains('percent')), isEmpty);
      handle.dispose();
    });

    testWidgets('linked: details and match line, then the actions', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, service: const CardLinked(dracula));
      _expectInOrder(_spoken(tester), [
        'Companion text',
        'Dracula, Project Gutenberg, 1.1 MB, 24 of 24 audio chapters matched',
        'Read Dracula',
        'Change the text Dracula',
        'Unlink Dracula',
      ], 'linked');
      // Read once: the title is in no other plain node.
      final others = _spoken(tester).where(
        (s) =>
            s.contains('Dracula') &&
            !s.startsWith('Dracula, ') &&
            !s.startsWith('Read ') &&
            !s.startsWith('Change ') &&
            !s.startsWith('Unlink '),
      );
      expect(others, isEmpty, reason: 'read twice: $others');
      handle.dispose();
    });

    testWidgets('linked with matches to check names the count', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        service: const CardLinked(
          LinkedTextView(
            title: 'Dracula',
            formatLabel: 'EPUB',
            sourceLabel: 'Project Gutenberg',
            sizeLabel: '1.1 MB',
            matchSummary: '20 of 24 audio chapters matched, 3 to check',
            matchToCheck: 3,
            matchNeedsReview: true,
          ),
        ),
      );
      _expectInOrder(_spoken(tester), [
        'Dracula, Project Gutenberg, 1.1 MB, 20 of 24 audio chapters '
            'matched, 3 to check',
        'Read Dracula',
        'Review chapter matches, 3 to check',
        'Change the text Dracula',
        'Unlink Dracula',
      ], 'linked with review');
      handle.dispose();
    });

    testWidgets('file missing, for both sources', (tester) async {
      final handle = tester.ensureSemantics();
      for (final action in ['Download again', 'Add the file again']) {
        await _pump(tester, service: CardFileMissing(dracula, action));
        _expectInOrder(_spoken(tester), [
          'Companion text',
          'Dracula, Text file missing',
          '$action, Dracula',
          'Unlink Dracula',
        ], action);
      }
      handle.dispose();
    });

    for (final MapEntry(:key, :value) in _failures.entries) {
      testWidgets('refusal: $key is one sentence with a way back', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _pump(tester, service: CardError(value));
        _expectInOrder(_spoken(tester), [
          value.message,
          'Dismiss the message about the text',
        ], key);
        expect(value.message, isNot(contains('Exception')));
        handle.dispose();
      });
    }

    testWidgets('downloading: unknown size, no percentage', (tester) async {
      final handle = tester.ensureSemantics();
      final s = downloadsScenario;
      await _pump(tester, items: [_text(s, bytes: 120000)]);
      final spoken = _spoken(tester);
      _expectInOrder(spoken, [
        'Downloading the text',
        'Cancel the text download',
      ], 'unknown size');
      expect(spoken.where((e) => e.contains('percent')), isEmpty);
      handle.dispose();
    });

    testWidgets('downloading: known size is a value', (tester) async {
      final handle = tester.ensureSemantics();
      final s = downloadsScenario;
      await _pump(tester, items: [_text(s, bytes: 500, total: 1000)]);
      _expectInOrder(_spoken(tester), [
        'Downloading the text | 50 percent',
        'Cancel the text download',
      ], 'known size');
      handle.dispose();
    });

    testWidgets('waiting for Wi-Fi offers cellular; checking; adding', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final s = downloadsScenario;
      await _pump(
        tester,
        items: [
          _text(s, state: DownloadEntryState.waiting, reason: 'waiting-wifi'),
        ],
      );
      _expectInOrder(_spoken(tester), [
        'Waiting for Wi-Fi',
        'Download now on cellular, the text download',
        'Cancel the text download',
      ], 'wifi');
      for (final (phase, words) in [
        (DownloadPhase.verifying, 'Checking the text'),
        (DownloadPhase.adding, 'Adding the text to your book'),
      ]) {
        s.controller.set([_text(s, bytes: 80000, total: 80000, phase: phase)]);
        await _settle(tester);
        expect(_spoken(tester), contains(words));
      }
      handle.dispose();
    });

    testWidgets('download failed: sentence, then Retry and Cancel', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final s = downloadsScenario;
      await _pump(
        tester,
        items: [
          _text(
            s,
            state: DownloadEntryState.needsAttention,
            errorCode: 'verify-failed',
            fix: DownloadManager.retryFix,
          ),
        ],
      );
      _expectInOrder(_spoken(tester), [
        'The file did not match',
        'Retry the text download',
        'Cancel the text download',
      ], 'failed');
      handle.dispose();
    });
  });

  group('outcomes are announced politely, exactly once', () {
    testWidgets('a link that converts then links', (tester) async {
      recordAnnouncements(tester);
      final rig = await _pump(tester);
      expect(searchA11y.said, isEmpty, reason: 'opening is silent');
      rig.port.emit(const CardConverting(fraction: 0.1));
      await _settle(tester);
      rig.port.emit(const CardConverting(fraction: 0.6));
      await _settle(tester);
      rig.port.emit(const CardLinked(dracula));
      await _settle(tester);
      // The same snapshot again, a rebuild: nothing.
      rig.port.emit(const CardLinked(dracula));
      await _settle(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(searchA11y.said, [
        ('Preparing the text', true),
        ('Text linked to Dracula', true),
      ]);
    });

    testWidgets('a refusal says why, once, and dismissing is quiet', (
      tester,
    ) async {
      recordAnnouncements(tester);
      final rig = await _pump(tester);
      rig.port.emit(const CardConverting());
      await _settle(tester);
      searchA11y.said.clear();
      rig.port.emit(const CardError(CardFailure(CardFailureKind.drm)));
      await _settle(tester);
      await tester.tap(find.byKey(companionDismissKey));
      await _settle(tester);
      expect(searchA11y.said, [
        (
          'Could not link: This book is protected by DRM and cannot be used '
              'in Golpo.',
          true,
        ),
      ]);
    });

    testWidgets('a failed download is said once; Retry says it restarts', (
      tester,
    ) async {
      recordAnnouncements(tester);
      final s = downloadsScenario;
      final active = _text(s, bytes: 100, total: 1000);
      await _pump(tester, items: [active]);
      s.controller.set([
        _text(
          s,
          state: DownloadEntryState.needsAttention,
          errorCode: 'verify-failed',
          fix: DownloadManager.retryFix,
        ),
      ]);
      await _settle(tester);
      expect(searchA11y.said.map((e) => e.$1), [
        'Could not link: The file did not match what the source promised, '
            'so it was not kept.',
      ]);
      searchA11y.said.clear();
      await tester.tap(find.byKey(companionRetryKey));
      s.controller.set([active]);
      await _settle(tester);
      expect(searchA11y.said, [('Downloading the text', true)]);
    });

    testWidgets('a download going linked says it once, with the book', (
      tester,
    ) async {
      recordAnnouncements(tester);
      final s = downloadsScenario;
      final rig = await _pump(tester, items: [_text(s, bytes: 5, total: 10)]);
      expect(searchA11y.said, isEmpty);
      rig.port.emit(const CardLinked(dracula));
      s.controller.set(const []);
      await _settle(tester);
      expect(searchA11y.said, [('Text linked to Dracula', true)]);
    });

    testWidgets('a covered card stays quiet; the screen on top speaks', (
      tester,
    ) async {
      recordAnnouncements(tester);
      late BuildContext inner;
      final rig = await _pump(
        tester,
        wrap: (card) => Builder(
          builder: (context) {
            inner = context;
            return card;
          },
        ),
      );
      unawaited(
        Navigator.of(inner).push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Link a text')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      rig.port.emit(const CardLinked(dracula));
      await _settle(tester);
      expect(searchA11y.said, isEmpty, reason: 'covered');
      Navigator.of(inner).pop();
      await tester.pumpAndSettle();
      expect(searchA11y.said, isEmpty, reason: 'returning says nothing');
    });

    testWidgets('unlink: Keep file says so once and focus moves on', (
      tester,
    ) async {
      recordAnnouncements(tester);
      final handle = tester.ensureSemantics();
      final rig = await _pump(tester, service: const CardLinked(dracula));
      rig.port.hold = Completer<void>();
      await tester.tap(find.byKey(companionUnlinkKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(companionUnlinkKeepKey));
      await tester.pumpAndSettle();
      rig.port.emit(const CardUnlinked());
      rig.port.hold!.complete();
      await tester.pumpAndSettle();
      expect(searchA11y.said, [
        ('Text unlinked. The file is kept on this device.', true),
      ]);
      final focus = FocusManager.instance.primaryFocus;
      expect(focus?.debugLabel, 'companion-find');
      handle.dispose();
    });

    testWidgets('unlink: Cancel returns focus to Unlink and says nothing', (
      tester,
    ) async {
      recordAnnouncements(tester);
      await _pump(tester, service: const CardLinked(dracula));
      await tester.tap(find.byKey(companionUnlinkKey));
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.context?.widget.key,
        isNot(companionUnlinkKey),
      );
      await tester.tap(find.byKey(companionUnlinkCancelKey));
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'companion-unlink',
      );
      expect(searchA11y.said, isEmpty);
    });

    testWidgets('an action that failed says so once, not by colour', (
      tester,
    ) async {
      recordAnnouncements(tester);
      final port = FakeCardPort(
        const CardFileMissing(dracula, 'Add the file again'),
      )..result = CardActionResult.failed;
      await _pump(tester, cardPort: port);
      await tester.tap(find.byKey(companionFixKey));
      await _settle(tester);
      expect(searchA11y.said, [('That did not work. Try again.', true)]);
      expect(find.text('That did not work. Try again.'), findsOneWidget);
    });
  });

  group('targets, contrast and reduced motion', () {
    final states = <String, CompanionCardState>{
      'unlinked': const CardUnlinked(),
      'converting': const CardConverting(fraction: 0.4),
      'linked': const CardLinked(dracula),
      'missing': const CardFileMissing(dracula, 'Download again'),
      'error': const CardError(CardFailure(CardFailureKind.drm)),
    };
    for (final MapEntry(:key, :value) in states.entries) {
      for (final (theme, dark) in _themes) {
        testWidgets('$key: 44 pt targets, labels, contrast, $theme', (
          tester,
        ) async {
          final handle = tester.ensureSemantics();
          await _pump(tester, service: value, dark: dark);
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          for (final d in _traversal(tester)) {
            if (d.flagsCollection.isButton) {
              expect(d.label, isNotEmpty);
            }
          }
          handle.dispose();
        });
      }
    }

    for (final (theme, dark) in _themes) {
      testWidgets('the unlinked sentence has 4.5:1 text, $theme', (
        tester,
      ) async {
        await _pump(tester, dark: dark);
        final context = tester.element(
          find.text(CompanionCardText.unlinkedExplanation),
        );
        final text = DefaultTextStyle.of(context).style.color!;
        final surface = Theme.of(context).cardColor;
        expect(
          contrastRatio(text.withAlpha(255), surface),
          greaterThanOrEqualTo(4.5),
        );
      });
    }

    testWidgets('reduced motion stills the indeterminate bars', (tester) async {
      final s = downloadsScenario;
      await _pump(tester, items: [_text(s, bytes: 1000)], reduceMotion: true);
      expect(
        tester
            .widget<LinearProgressIndicator>(find.byKey(companionProgressKey))
            .value,
        0,
      );
      expect(find.text('Downloading the text'), findsOneWidget);
    });

    testWidgets('without the setting the bar moves', (tester) async {
      final s = downloadsScenario;
      await _pump(tester, items: [_text(s, bytes: 1000)]);
      expect(
        tester
            .widget<LinearProgressIndicator>(find.byKey(companionProgressKey))
            .value,
        isNull,
      );
    });
  });

  group('200% text fits a 320 pt phone and a tablet', () {
    final states = <String, CompanionCardState>{
      'unlinked': const CardUnlinked(),
      'converting': const CardConverting(fraction: 0.4),
      'linked': const CardLinked(
        LinkedTextView(
          title:
              'Dracula; or, The Un-Dead: the complete annotated edition with '
              'a very long subtitle',
          formatLabel: 'EPUB',
          sourceLabel: 'Project Gutenberg',
          sizeLabel: '1.1 MB',
          matchSummary: '20 of 24 audio chapters matched, 3 to check',
          matchToCheck: 3,
          matchNeedsReview: true,
          matchNotes: ['1 manual match was dropped'],
        ),
      ),
      'missing': const CardFileMissing(dracula, 'Add the file again'),
      'error': const CardError(
        CardFailure(
          CardFailureKind.noSpace,
          neededBytes: 3200000,
          availableBytes: 1100000,
        ),
      ),
    };
    for (final (device, size) in [
      ('320 pt phone', const Size(320, 1400)),
      ('tablet', const Size(800, 1280)),
    ]) {
      for (final MapEntry(:key, :value) in states.entries) {
        testWidgets('$key on a $device', (tester) async {
          final handle = tester.ensureSemantics();
          await _pump(tester, service: value, textScale: 2, size: size);
          expect(tester.takeException(), isNull);
          for (final k in [
            companionFindKey,
            companionAddFileKey,
            companionReadKey,
            companionReviewKey,
            companionChangeKey,
            companionUnlinkKey,
            companionFixKey,
            companionDismissKey,
            companionCancelKey,
          ]) {
            final f = find.byKey(k);
            if (f.evaluate().isEmpty) continue;
            await tester.ensureVisible(f);
            expect(f.hitTestable(), findsOneWidget, reason: '$k');
            final box = tester.getSize(f);
            expect(box.width, greaterThanOrEqualTo(44));
            expect(box.height, greaterThanOrEqualTo(44));
            expect(
              tester.getRect(f).right,
              lessThanOrEqualTo(size.width),
              reason: '$k is not cut off',
            );
          }
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          handle.dispose();
        });
      }
    }
  });

  group('airplane mode', () {
    testWidgets('linking a file uses no network at all', (tester) async {
      final handle = tester.ensureSemantics();
      final picker = FakeTextFilePicker(
        const PickedTextFile(
          name: 'Dracula.epub',
          sizeBytes: 2000000,
          path: '',
        ),
      );
      final gateway = FakeTextLinkGateway()
        ..autoResult = TextLinked(
          LinkedTextView.fromLink(_link('Dracula', TextFormat.epub, 2000000)),
        );
      final flow = AddTextFileUseCase(picker: picker, gateway: gateway);
      final rig = await _pump(
        tester,
        cardPort: AddFileCardPort(flow),
        online: false,
      );
      recordAnnouncements(tester);
      await tester.tap(find.byKey(companionAddFileKey));
      await _settle(tester);
      await _settle(tester);
      expect(find.byKey(companionUnlinkKey), findsOneWidget);
      expect(rig.connectivity.reads, 0, reason: 'no network was consulted');
      expect(
        searchA11y.said.map((e) => e.$1),
        contains('Text linked to Dracula'),
      );
      handle.dispose();
    });

    testWidgets('a download that loses the network waits, then resumes', (
      tester,
    ) async {
      recordAnnouncements(tester);
      final s = downloadsScenario;
      await _pump(tester, items: [_text(s, bytes: 100, total: 1000)]);
      s.controller.set([
        _text(
          s,
          state: DownloadEntryState.waiting,
          reason: 'waiting-network',
          bytes: 100,
          total: 1000,
        ),
      ]);
      await _settle(tester);
      expect(find.text('Waiting for network'), findsOneWidget);
      expect(find.byKey(companionCellularKey), findsNothing);
      expect(find.byKey(companionCancelKey), findsOneWidget);
      s.controller.set([_text(s, bytes: 400, total: 1000)]);
      await _settle(tester);
      expect(find.text('Downloading the text'), findsOneWidget);
      expect(searchA11y.said, isEmpty, reason: 'the card says nothing');
    });

    testWidgets('Download again offline says so in one sentence', (
      tester,
    ) async {
      recordAnnouncements(tester);
      final port = FakeCardPort(
        const CardFileMissing(dracula, 'Download again'),
      )..result = CardActionResult.failed;
      await _pump(tester, cardPort: port, online: false);
      await tester.tap(find.byKey(companionFixKey));
      await _settle(tester);
      expect(searchA11y.said, [
        ('You are offline. Try again when you are back online.', true),
      ]);
    });

    testWidgets('a linked text stays on the card offline', (tester) async {
      await _pump(tester, service: const CardLinked(dracula), online: false);
      expect(find.byKey(companionReadKey), findsOneWidget);
      expect(find.byKey(companionUnlinkKey), findsOneWidget);
    });
  });

  group('Link a text screen', () {
    const gutenberg = 'Project Gutenberg';
    String gid() => pluginScenario.plugin(gutenberg).id;

    void answer(List<TextItem> items) {
      searchScenario.textPort.handlers[gid()] = (_) async => textPageOf(items);
    }

    TextItem item(String id, {String title = 'Dracula'}) => TextItem(
      id: id,
      title: title,
      authors: const ['Bram Stoker'],
      language: 'en',
      formats: const [
        TextFormatOffer(format: TextFormat.epub, sizeBytes: 1100000),
        TextFormatOffer(format: TextFormat.txt, sizeBytes: 800000),
      ],
    );

    testWidgets('reading order and headers', (tester) async {
      final handle = tester.ensureSemantics();
      addTextsPlugin(gutenberg);
      answer([item('g1')]);
      await openLinkScreen(
        tester,
        device: LinkTextDevice(unlinked: [storedText('f1', title: 'Emma')]),
      );
      _expectInOrder(_spoken(tester), [
        'Link a text',
        'Search for a text',
        'Choose a file',
        'Format filter | All selected',
        'Already on this device',
        'Emma, Bram Stoker, EPUB, 1.2 MB, Added from this device',
        '$gutenberg, 1 result',
        'Dracula, Bram Stoker, English, EPUB 1.1 MB and TXT 800 KB, Free text',
      ], 'link screen');
      final headers = [
        for (final d in _traversal(tester))
          if (d.flagsCollection.isHeader) d.label,
      ];
      expect(
        headers,
        containsAll(['Already on this device', '$gutenberg, 1 result']),
      );
      handle.dispose();
    });

    testWidgets('results found are said once per search', (tester) async {
      recordAnnouncements(tester);
      addTextsPlugin(gutenberg);
      answer([item('g1')]);
      await openLinkScreen(tester);
      await tester.pumpAndSettle();
      expect(searchA11y.said, [('1 text found', true)]);
    });

    testWidgets('a link done is said once, a failure once with its reason', (
      tester,
    ) async {
      recordAnnouncements(tester);
      final port = await openLinkScreen(
        tester,
        device: LinkTextDevice(unlinked: [storedText('f1', title: 'Emma')]),
      );
      port.linkResult = const LinkTextFailed('Nothing changed.');
      await tester.tap(find.byKey(linkTextDeviceKey('f1')));
      await tester.pumpAndSettle();
      expect(searchA11y.said, [('Could not link: Nothing changed.', true)]);
      expect(find.text('Could not link: Nothing changed.'), findsOneWidget);
      searchA11y.said.clear();
      port.linkResult = const LinkTextDone('Text linked to Dracula');
      await tester.tap(find.byKey(linkTextDeviceKey('f1')));
      await tester.pumpAndSettle();
      expect(searchA11y.said, [('Text linked to Dracula', true)]);
    });

    testWidgets('offline: the sentence, then back online without retyping', (
      tester,
    ) async {
      recordAnnouncements(tester);
      searchScenario.connectivity.isOnline = false;
      addTextsPlugin(gutenberg);
      answer([item('g1')]);
      await openLinkScreen(
        tester,
        device: LinkTextDevice(unlinked: [storedText('f1', title: 'Emma')]),
      );
      await tester.pumpAndSettle();
      expect(find.text('Offline'), findsWidgets);
      expect(find.byKey(linkTextOfflineKey), findsOneWidget);
      expect(searchA11y.said, [(LinkTextStrings.offlineNote, true)]);
      expect(searchScenario.textPort.calls, isEmpty);
      expect(find.byKey(linkTextChooseFileKey).hitTestable(), findsOneWidget);
      expect(find.byKey(linkTextDeviceKey('f1')).hitTestable(), findsOneWidget);
      final typed = tester
          .widget<TextField>(find.byKey(linkTextFieldKey))
          .controller!
          .text;
      searchA11y.said.clear();
      searchScenario.connectivity.isOnline = true;
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byKey(linkTextFieldKey)).controller!.text,
        typed,
        reason: 'nothing was retyped',
      );
      expect(find.byKey(linkTextOfflineKey), findsNothing);
      expect(
        find.byKey(linkTextResultKey(gid(), 'g1')),
        findsOneWidget,
        reason: 'the search ran by itself',
      );
      expect(searchA11y.said, [('1 text found', true)]);
    });

    testWidgets('a search that never answers gives up, no raw error', (
      tester,
    ) async {
      addTextsPlugin(gutenberg);
      searchScenario.textPort.handlers[gid()] = (_) =>
          Completer<TextSearchAnswer>().future;
      await openLinkScreen(tester);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      searchScenario.clock.advance(const Duration(minutes: 2));
      await tester.pumpAndSettle();
      expect(find.text(SearchStrings.takingTooLong), findsWidgets);
      for (final raw in ['Exception', 'Error', 'null', 'Instance of']) {
        expect(find.textContaining(raw), findsNothing, reason: raw);
      }
    });
  });

  group('Choose an audiobook sheet', () {
    for (final (theme, dark) in _themes) {
      testWidgets('200% on 320 pt, labels and a golden, $theme', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await openChooseSearch(
          tester,
          dark: dark,
          narrow: true,
          height: 900,
          data: ChooseAudiobookData(
            books: [
              chooseBook('b1', 'Dracula', author: 'Bram Stoker'),
              chooseBook(
                'b2',
                'The Adventures of Sherlock Holmes with a long title',
                author: 'Arthur Conan Doyle',
                state: ChooseBookTextState.hasText,
              ),
            ],
            texts: const [],
          ),
        );
        await tester.tap(
          find.byKey(
            searchResultKey(
              pluginScenario.plugin('Project Gutenberg').id,
              'g345',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final sheet = find.byKey(chooseAudiobookSheetKey);
        expect(sheet, findsOneWidget);
        final spoken = _spoken(tester);
        expect(spoken, contains('Choose an audiobook'));
        expect(
          spoken.any((s) => s.startsWith('Dracula, by Bram Stoker')),
          isTrue,
          reason: '$spoken',
        );
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(
          find.byType(MaterialApp).first,
          matchesGoldenFile('goldens/choose_sheet_$theme.png'),
        );
        handle.dispose();
      });
    }

    testWidgets('a failure is announced once and shown in words', (
      tester,
    ) async {
      recordAnnouncements(tester);
      await openChooseSearch(
        tester,
        data: ChooseAudiobookData(
          books: [chooseBook('b1', 'Dracula', author: 'Bram Stoker')],
          texts: const [],
        ),
      );
      chooseScenario.link.downloadResult = const LinkTextFailed('Offline.');
      await tester.tap(
        find.byKey(
          searchResultKey(
            pluginScenario.plugin('Project Gutenberg').id,
            'g345',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(chooseAudiobookRowKey('b1')));
      await tester.pumpAndSettle();
      expect(
        searchA11y.said.where((e) => e.$1.startsWith('Could not')).toList(),
        [('Could not link: Offline.', true)],
      );
      expect(find.text('Could not link: Offline.'), findsOneWidget);
    });
  });

  group('Unlinked texts', () {
    testWidgets('delete says it once and focus goes to the total', (
      tester,
    ) async {
      recordAnnouncements(tester);
      final port = FakeUnlinkedTextsPort(const [
        UnlinkedText(
          id: 'd',
          title: 'Dracula',
          format: 'EPUB',
          sizeBytes: 1200000,
        ),
        UnlinkedText(id: 'e', title: 'Emma', format: 'TXT', sizeBytes: 800000),
      ]);
      addTearDown(port.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [unlinkedTextsPortProvider.overrideWithValue(port)],
          child: MaterialApp(
            theme: GolpoTheme.dark(),
            home: const UnlinkedTextsScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('unlinked-delete-d')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(unlinkedTextsDeleteConfirmKey));
      await tester.pumpAndSettle();
      expect(searchA11y.said, [('Deleted "Dracula".', true)]);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'unlinked-texts-anchor',
      );
    });
  });
}

CompanionTextLink _link(String title, TextFormat format, int size) =>
    CompanionTextLink(
      id: 't1',
      bookId: 'b1',
      format: format,
      title: title,
      authors: 'Bram Stoker',
      language: null,
      sourceKind: TextSourceKind.device,
      pluginId: null,
      pluginItemId: null,
      size: size,
      sha256: 'x',
      convertedVersion: 1,
      wholeBookEstimate: false,
      importedAt: DateTime.utc(2026, 12, 22),
    );

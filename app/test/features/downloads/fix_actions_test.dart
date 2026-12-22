// The Needs attention fix actions (task 3.20 of add-search-and-downloads):
// every code to its fix, sign-in resuming all of a plugin's entries, retry
// in flight, remove confirm and cancel, plain-text plugin messages, an
// unknown code, and goldens in the dark and the light theme. Regenerate the
// goldens from the `app/` directory with:
//   fvm flutter test --update-goldens test/features/downloads/fix_actions_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_policy.dart';
import 'package:golpo/features/downloads/downloads_row_keys.dart';
import 'package:golpo/features/downloads/downloads_storage_footer.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/downloads_harness.dart';
import '../../support/search_a11y_harness.dart';
import '../../theme/font_loader.dart';

const _attention = DownloadEntryState.needsAttention;
const _themes = [('dark', true), ('light', false)];

Future<void> twice(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

void main() {
  setUpAll(loadGolpoFonts);

  Future<void> open(WidgetTester tester, {bool dark = false}) async {
    tester.platformDispatcher.platformBrightnessTestValue = dark
        ? Brightness.dark
        : Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await openDownloadsTab(tester);
  }

  void seed(List<DownloadItemSpec> specs) {
    final s = downloadsScenario;
    s.controller.set([for (final spec in specs) spec(s)]);
  }

  DownloadItem item0() => downloadsScenario.controller.current.first;

  group('code to fix', () {
    // code, fix id of the entry, buttons expected (texts).
    const cases = <(String, String?, List<String>)>[
      ('auth-required', DownloadManager.signInFix, ['Sign in', 'Remove']),
      ('verify-failed', DownloadManager.retryFix, ['Retry', 'Remove']),
      ('verify-mismatch:2', DownloadManager.retryFix, ['Retry', 'Remove']),
      ('verify-io-error', DownloadManager.retryFix, ['Retry', 'Remove']),
      ('decrypt-failed', DownloadManager.retryFix, ['Retry', 'Remove']),
      ('decrypt-io-error', DownloadManager.retryFix, ['Retry', 'Remove']),
      ('server-error', DownloadManager.retryFix, ['Retry', 'Remove']),
      ('not-found', DownloadManager.retryFix, ['Retry', 'Remove']),
      ('transfer-failed', DownloadManager.retryFix, ['Retry', 'Remove']),
      ('refresh-failed', DownloadManager.retryFix, ['Retry', 'Remove']),
      ('descriptor-changed', DownloadManager.retryFix, ['Retry', 'Remove']),
      ('handoff-failed', DownloadManager.retryFix, ['Retry', 'Remove']),
      ('low-storage', DownloadManager.retryFix, ['Manage storage', 'Remove']),
      ('storage-full', DownloadManager.retryFix, ['Manage storage', 'Remove']),
      ('not-entitled', DownloadManager.retryFix, ['Remove']),
      // No fix identifier from the core: the sentence and Remove only.
      ('verify-failed', null, ['Remove']),
      ('verify-failed', 'something-new', ['Remove']),
    ];
    for (final (code, fix, buttons) in cases) {
      testWidgets('$code with fix ${fix ?? 'none'} offers $buttons', (
        tester,
      ) async {
        useDevice(tester, phone, size: const Size(400, 1200));
        seed([
          (s) => s.item('Dracula', state: _attention, reason: code, fix: fix),
        ]);
        await open(tester);
        final shown = [
          for (final w in tester.widgetList<TextButton>(
            find.byType(TextButton),
          ))
            // The footer's storage link is not a row control.
            if (w.key != downloadsManageLinkKey) ((w.child! as Text).data!),
        ];
        expect(shown, buttons);
        // No raw code on screen.
        expect(find.textContaining(code), findsNothing);
        expect(find.textContaining('verify-'), findsNothing);
      });
    }
  });

  group('sign in', () {
    testWidgets('success resumes all of the plugin entries, not another', (
      tester,
    ) async {
      final s = downloadsScenario;
      seed([
        (s) => s.item(
          'Dracula',
          state: _attention,
          reason: 'auth-required',
          fix: 'sign-in',
        ),
        (s) => s.item(
          'Emma',
          state: _attention,
          reason: 'auth-required',
          fix: 'sign-in',
        ),
        (s) => s.item(
          'Walden',
          state: _attention,
          reason: 'auth-required',
          fix: 'sign-in',
        ),
        (s) => s.item(
          'Other',
          state: _attention,
          reason: 'auth-required',
          fix: 'sign-in',
          pluginId: 'gutenberg',
        ),
      ]);
      recordAnnouncements(tester);
      await open(tester);
      s.signInResult = true;
      await tester.tap(find.byKey(downloadControlKey(item0().id, 'sign-in')));
      await twice(tester);
      expect(s.signIns, ['librivox']);
      expect(s.controller.calls, ['resume-after-sign-in:librivox']);
      // The three entries left Needs attention; the other plugin's stays.
      expect(find.text('Dracula'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Other'), findsOneWidget);
      final entries = s.controller.current;
      expect(
        [
          for (final i in entries)
            if (i.entry.state == _attention) i.entry.title,
        ],
        ['Other'],
      );
      expect(
        searchA11y.said.map((e) => e.$1).where((l) => l.contains('resumed')),
        ['3 downloads resumed'],
      );
    });

    testWidgets('a cancelled sign-in changes nothing', (tester) async {
      final s = downloadsScenario;
      seed([
        (s) => s.item(
          'Dracula',
          state: _attention,
          reason: 'auth-required',
          fix: 'sign-in',
        ),
      ]);
      await open(tester);
      s.signInResult = false;
      await tester.tap(find.text('Sign in'));
      await twice(tester);
      expect(s.signIns, ['librivox']);
      expect(s.controller.calls, isEmpty);
      expect(s.controller.current.single.entry.state, _attention);
      expect(find.text('Sign in'), findsOneWidget);
    });

    testWidgets('a double tap starts one sign-in', (tester) async {
      final s = downloadsScenario;
      seed([
        (s) => s.item(
          'Dracula',
          state: _attention,
          reason: 'auth-required',
          fix: 'sign-in',
        ),
      ]);
      await open(tester);
      final gate = Completer<bool>();
      s.signInGate = gate;
      await tester.tap(find.text('Sign in'));
      await tester.pump();
      await tester.tap(find.text('Sign in'), warnIfMissed: false);
      await tester.pump();
      expect(s.signIns, ['librivox']);
      gate.complete(false);
      await twice(tester);
    });
  });

  group('retry', () {
    testWidgets('is disabled while in flight and acts once', (tester) async {
      final s = downloadsScenario;
      seed([
        (s) => s.item(
          'Dracula',
          state: _attention,
          reason: 'verify-failed',
          fix: 'retry',
        ),
      ]);
      await open(tester);
      s.controller.hold = Completer<void>();
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.tap(find.text('Retry'), warnIfMissed: false);
      await tester.pump();
      expect(s.controller.calls, hasLength(1));
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Retry'))
            .onPressed,
        isNull,
      );
      s.controller.hold!.complete();
      await twice(tester);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Retry'))
            .onPressed,
        isNotNull,
      );
    });
  });

  group('remove', () {
    testWidgets('asks first, names the title, and removes when confirmed', (
      tester,
    ) async {
      final s = downloadsScenario;
      seed([
        (s) => s.item('Dracula', state: _attention, reason: 'not-entitled'),
        (s) => s.item('Emma', state: _attention, reason: 'not-entitled'),
      ]);
      recordAnnouncements(tester);
      await open(tester);
      final removedId = s.controller.current.first.id;
      await tester.tap(find.text('Remove').first);
      await tester.pumpAndSettle();
      expect(find.text('Remove Dracula?'), findsOneWidget);
      final keep = tester.widget<TextButton>(
        find.widgetWithText(TextButton, 'Keep'),
      );
      expect(keep.autofocus, isTrue);
      await tester.tap(find.text('Remove').last);
      await tester.pumpAndSettle();
      expect(s.controller.calls, ['cancel:$removedId']);
      expect(find.text('Dracula'), findsNothing);
      expect(find.text('Emma'), findsOneWidget);
      expect(searchA11y.said.map((e) => e.$1), contains('Dracula removed'));
      // Focus went to the section heading, not into the void.
      final primary = FocusManager.instance.primaryFocus;
      expect(primary, isNotNull);
      expect(primary!.context, isNotNull);
    });

    testWidgets('keeping the entry changes nothing', (tester) async {
      final s = downloadsScenario;
      seed([
        (s) => s.item('Dracula', state: _attention, reason: 'not-entitled'),
      ]);
      await open(tester);
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(s.controller.calls, isEmpty);
      expect(find.text('Dracula'), findsOneWidget);
    });
  });

  group('manage storage', () {
    testWidgets('shows the shortfall and goes to the storage fallback', (
      tester,
    ) async {
      final s = downloadsScenario;
      seed([
        (s) => s.item(
          'Dracula',
          state: _attention,
          reason: 'low-storage',
          fix: 'retry',
          shortfall: const StorageShortfall(
            neededBytes: 2200000000,
            freeBytes: 1000000000,
          ),
        ),
      ]);
      await open(tester);
      expect(find.text('Needs 2.2 GB, 1 GB free'), findsOneWidget);
      await tester.tap(find.text('Manage storage'));
      await tester.pumpAndSettle();
      expect(s.manageStorageOpened, 1);
    });

    testWidgets('a title waiting for space offers it too', (tester) async {
      final s = downloadsScenario;
      seed([
        (s) => s.item(
          'Carmilla',
          state: DownloadEntryState.waiting,
          reason: WaitingReason.storage.code,
        ),
      ]);
      await open(tester);
      expect(find.text('Not enough storage'), findsOneWidget);
      await tester.tap(find.text('Manage storage'));
      await tester.pumpAndSettle();
      expect(s.manageStorageOpened, 1);
    });

    testWidgets('the library being full offers it with Remove', (tester) async {
      seed([
        (s) => s.item(
          'Camilla',
          state: _attention,
          reason: handoffStorageFullCode,
          fix: handoffStorageFullFix,
        ),
      ]);
      await open(tester);
      expect(find.text('Manage storage'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });
  });

  group('plugin messages', () {
    String shown(WidgetTester tester) => [
      for (final w in tester.widgetList<Text>(find.byType(Text)))
        if (w.data != null && w.data!.contains(' says: ')) w.data!,
    ].single;

    testWidgets('markup and a link are shown literally, attributed', (
      tester,
    ) async {
      const raw =
          '<b>Bold</b> <a href="https://evil.example">click</a> '
          'https://evil.example/pay';
      seed([
        (s) => s.item(
          'Dracula',
          state: _attention,
          reason: 'verify-failed',
          fix: 'retry',
          message: raw,
        ),
      ]);
      await open(tester);
      expect(shown(tester), 'LibriVox says: $raw');
      // The app's own sentence comes first.
      final sentence = tester.getTopLeft(
        find.text(
          'The file did not match what the source promised, so it was not '
          'kept.',
        ),
      );
      final message = tester.getTopLeft(find.text('LibriVox says: $raw'));
      expect(sentence.dy, lessThan(message.dy));
      // Plain Text only: no rich spans, so no link can be tapped.
      final text = tester.widget<Text>(find.text('LibriVox says: $raw'));
      expect(text.textSpan, isNull);
    });

    testWidgets('bidi overrides and control characters are removed', (
      tester,
    ) async {
      seed([
        (s) => s.item(
          'Dracula',
          state: _attention,
          reason: 'verify-failed',
          fix: 'retry',
          message: 'a\u202Eb\u2066c\u2069\u200F\u0000d\ne\t f\u009Fg',
        ),
      ]);
      await open(tester);
      expect(shown(tester), 'LibriVox says: abcd e fg');
    });

    testWidgets('10,000 characters are cut to 200', (tester) async {
      seed([
        (s) => s.item(
          'Dracula',
          state: _attention,
          reason: 'verify-failed',
          fix: 'retry',
          message: 'x' * 10000,
        ),
      ]);
      await open(tester);
      final text = shown(tester);
      final message = text.substring('LibriVox says: '.length);
      expect(message.runes.length, DownloadsPolicy.maxPluginMessageChars);
      expect(message.endsWith('…'), isTrue);
    });

    testWidgets('an empty message after cleaning is not shown', (tester) async {
      seed([
        (s) => s.item(
          'Dracula',
          state: _attention,
          reason: 'verify-failed',
          fix: 'retry',
          message: '\u202E \u0000',
        ),
      ]);
      await open(tester);
      expect(find.textContaining(' says: '), findsNothing);
    });
  });

  group('unknown code', () {
    testWidgets('gets the generic sentence and Remove, never the code', (
      tester,
    ) async {
      seed([
        (s) => s.item('Dracula', state: _attention, reason: 'xyz-unknown-9'),
      ]);
      await open(tester);
      expect(
        find.text('Something went wrong with this download. Try again.'),
        findsOneWidget,
      );
      expect(find.textContaining('xyz-unknown-9'), findsNothing);
      expect(find.text('Remove'), findsOneWidget);
    });
  });

  group('accessibility and goldens', () {
    for (final (theme, dark) in _themes) {
      testWidgets('each fix at 200% text on 320 pt, $theme', tags: ['golden'], (
        tester,
      ) async {
        useDevice(tester, phone, textScale: 2, size: const Size(320, 2600));
        final s = downloadsScenario;
        s.controller.set([
          s.item(
            'Dracula',
            state: _attention,
            reason: 'auth-required',
            fix: 'sign-in',
            message: 'Your session ended <b>today</b>',
          ),
          s.item(
            'Persuasion',
            state: _attention,
            reason: 'verify-failed',
            fix: 'retry',
          ),
          s.item(
            'Frankenstein; or, The Modern Prometheus',
            state: _attention,
            reason: 'low-storage',
            fix: 'retry',
            shortfall: const StorageShortfall(
              neededBytes: 2200000000,
              freeBytes: 1000000000,
            ),
          ),
          s.item('Emma', state: _attention, reason: 'not-entitled'),
        ]);
        await open(tester, dark: dark);
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          expect(
            find.bySemanticsLabel('Sign in to continue Dracula'),
            findsOneWidget,
          );
          expect(find.bySemanticsLabel('Retry Persuasion'), findsOneWidget);
          expect(
            find.bySemanticsLabel(
              'Manage storage for Frankenstein; or, The Modern Prometheus',
            ),
            findsOneWidget,
          );
          expect(find.bySemanticsLabel('Remove Emma'), findsOneWidget);
          for (final c in ['sign-in', 'retry', 'storage', 'remove']) {
            for (final i in s.controller.current) {
              final f = find.byKey(downloadControlKey(i.id, c));
              if (f.evaluate().isEmpty) continue;
              final size = tester.getSize(
                find.descendant(of: f, matching: find.byType(TextButton)),
              );
              expect(size.width, greaterThanOrEqualTo(44));
              expect(size.height, greaterThanOrEqualTo(44));
            }
          }
          await expectLater(
            find.byType(MaterialApp).first,
            matchesGoldenFile('goldens/fix_actions_$theme.png'),
          );
        } finally {
          handle.dispose();
        }
      });
    }
  });
}

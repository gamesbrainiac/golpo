// "Add a file" (task TXT-115 of add-companion-texts): the picker, the
// cancellable copy with progress, and the plain sentences of every refusal,
// against a fake picker and a fake link gateway. The core pipeline's own
// sniffing, DRM, size and space checks are proved in golpo_core; here the
// outcomes they produce are mapped and shown.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/add_file/add_text_file.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/platform/text_picker/fake_text_file_picker.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import 'add_file_card_port.dart';
import 'fake_text_link_gateway.dart';

const _book = 'b1';

PickedTextFile _file(String name, {int size = 2000000}) =>
    PickedTextFile(name: name, sizeBytes: size, path: '/cache/$name');

CompanionTextLink _link(String title, TextFormat format, int size) =>
    CompanionTextLink(
      id: 't1',
      bookId: _book,
      format: format,
      title: title,
      authors: '',
      language: null,
      sourceKind: TextSourceKind.device,
      pluginId: null,
      pluginItemId: null,
      size: size,
      sha256: 'abc',
      convertedVersion: 1,
      wholeBookEstimate: false,
      importedAt: DateTime.utc(2026, 12, 22),
    );

({AddTextFileUseCase flow, FakeTextFilePicker picker, FakeTextLinkGateway gw})
_world([PickedTextFile? pick]) {
  final picker = FakeTextFilePicker(pick);
  final gw = FakeTextLinkGateway();
  return (
    flow: AddTextFileUseCase(picker: picker, gateway: gw),
    picker: picker,
    gw: gw,
  );
}

Future<List<CompanionCardState>> _states(
  AddTextFileUseCase flow,
  Future<void> Function() act,
) async {
  final seen = <CompanionCardState>[];
  final sub = flow.watch(_book).listen(seen.add);
  await Future<void>.delayed(Duration.zero);
  await act();
  await Future<void>.delayed(Duration.zero);
  await sub.cancel();
  return seen;
}

void main() {
  group('a valid file', () {
    for (final (name, format) in [
      ('Dracula.epub', TextFormat.epub),
      ('Dracula.mobi', TextFormat.mobi),
      ('Dracula.txt', TextFormat.txt),
    ]) {
      test('$name is copied, linked and shown with title and size', () async {
        final w = _world(_file(name));
        w.gw.autoResult = TextLinked(
          LinkedTextView.fromLink(_link('Dracula', format, 2000000)),
        );
        late CardActionResult result;
        final seen = await _states(w.flow, () async {
          result = await w.flow.run(_book);
        });
        expect(result, CardActionResult.done);
        expect(seen.map((s) => s.runtimeType), [
          CardUnlinked,
          CardConverting,
          CardLinked,
        ]);
        final linked = seen.last as CardLinked;
        expect(linked.text.title, 'Dracula');
        expect(linked.text.sizeLabel, '2 MB');
        expect(linked.text.formatLabel, format.wireName.toUpperCase());
        expect(w.gw.last.file.path, '/cache/$name');
        expect(w.gw.last.bookId, _book);
        expect(w.picker.discarded.single.name, name);
        expect(w.flow.isBusy(_book), isFalse);
      });
    }
  });

  test('a dismissed picker changes nothing and says nothing', () async {
    final w = _world();
    late CardActionResult result;
    final seen = await _states(w.flow, () async {
      result = await w.flow.run(_book);
    });
    expect(result, CardActionResult.cancelled);
    expect(seen.single, isA<CardUnlinked>());
    expect(w.gw.runs, isEmpty);
    expect(w.picker.discarded, isEmpty);
    expect(w.flow.isBusy(_book), isFalse);
  });

  group('refusals show one plain sentence and link nothing', () {
    TextLinkResult refused(TextIngestOutcome outcome) =>
        linkResultOf(CompanionLinkNotStored(outcome));

    Future<String> shown(TextLinkResult result, String name) async {
      final w = _world(_file(name));
      w.gw.autoResult = result;
      final seen = await _states(w.flow, () => w.flow.run(_book));
      expect(seen.last, isA<CardError>());
      expect(seen.whereType<CardLinked>(), isEmpty);
      expect(w.picker.discarded, hasLength(1));
      return (seen.last as CardError).failure.message;
    }

    test('a PDF, whatever it is called', () async {
      final result = refused(
        const TextIngestRefused(TextIngestStage.sniffing, TextRefusal.unknown),
      );
      expect(
        await shown(result, 'Dracula.pdf'),
        'Golpo can link EPUB, MOBI and TXT files',
      );
      // A PDF renamed .epub is refused the same way: the name is a hint.
      expect(
        await shown(result, 'Dracula.epub'),
        'Golpo can link EPUB, MOBI and TXT files',
      );
    });

    test('DRM', () async {
      final result = refused(
        const TextIngestRefused(
          TextIngestStage.validating,
          TextRefusal.drmProtected,
        ),
      );
      expect(
        await shown(result, 'Locked.epub'),
        'This book is protected by DRM and cannot be used in Golpo.',
      );
    });

    test('too large', () async {
      final result = refused(
        const TextIngestRefused(
          TextIngestStage.checkingSpace,
          TextRefusal.tooLarge,
        ),
      );
      expect(
        await shown(result, 'Huge.txt'),
        'This file is too large to link (limit 104.9 MB).',
      );
    });

    test('no space', () async {
      final result = refused(
        const TextIngestNoSpace(
          stage: TextIngestStage.checkingSpace,
          requiredBytes: 40000000,
          freeBytes: 1000000,
        ),
      );
      expect(
        await shown(result, 'Big.epub'),
        'There is not enough space: 40 MB is needed and 1 MB is available.',
      );
    });

    test('an unsupported MOBI', () async {
      final result = refused(
        const TextIngestRefused(
          TextIngestStage.converting,
          TextRefusal.mobiUnsupported,
        ),
      );
      expect(
        await shown(result, 'Old.mobi'),
        'This MOBI file uses an unsupported format',
      );
    });

    test('a failed ingest', () async {
      final result = refused(
        const TextIngestFailed(TextIngestStage.copying, 'disk error'),
      );
      expect(await shown(result, 'A.txt'), 'This book could not be read.');
    });

    test('dismissing the error returns the card to unlinked', () async {
      final w = _world(_file('A.pdf'));
      w.gw.autoResult = refused(
        const TextIngestRefused(TextIngestStage.sniffing, TextRefusal.unknown),
      );
      await w.flow.run(_book);
      w.flow.dismissError(_book);
      expect(await w.flow.watch(_book).first, isA<CardUnlinked>());
    });
  });

  group('cancel', () {
    test(
      'mid-copy returns the card to unlinked and discards the copy',
      () async {
        final w = _world(_file('Dracula.epub'));
        final done = w.flow.run(_book);
        await Future<void>.delayed(Duration.zero);
        w.gw.last.progress(0.3);
        await Future<void>.delayed(Duration.zero);
        expect(await w.flow.watch(_book).first, isA<CardConverting>());
        await w.flow.cancel(_book);
        expect(await done, CardActionResult.cancelled);
        expect(w.gw.last.cancelled, isTrue);
        expect(await w.flow.watch(_book).first, isA<CardUnlinked>());
        expect(w.picker.discarded, hasLength(1));
        expect(w.flow.isBusy(_book), isFalse);
      },
    );

    test('a cancelled ingest outcome is a cancel, not a failure', () {
      expect(
        linkResultOf(
          const CompanionLinkNotStored(
            TextIngestCancelled(TextIngestStage.copying),
          ),
        ),
        isA<TextLinkCancelled>(),
      );
    });

    test('with nothing running does nothing', () async {
      final w = _world();
      await w.flow.cancel(_book);
      expect(w.gw.runs, isEmpty);
    });
  });

  test('a second tap while the picker is open opens one picker', () async {
    final w = _world(_file('A.txt'));
    w.picker.hold = Completer<void>();
    w.gw.autoResult = const TextLinkCancelled();
    final first = w.flow.run(_book);
    final second = await w.flow.run(_book);
    expect(second, CardActionResult.cancelled);
    expect(w.picker.opened, 1);
    w.picker.hold!.complete();
    await first;
    expect(w.gw.runs, hasLength(1));
  });

  test('progress updates about once per percent, never per tick', () async {
    final w = _world(_file('A.epub'));
    final done = w.flow.run(_book);
    await Future<void>.delayed(Duration.zero);
    final seen = <CompanionCardState>[];
    final sub = w.flow.watch(_book).listen(seen.add);
    for (var i = 1; i <= 1000; i++) {
      w.gw.last.progress(i / 1000);
    }
    await Future<void>.delayed(Duration.zero);
    w.gw.last.progress(null);
    await Future<void>.delayed(Duration.zero);
    w.gw.last.finish(const TextLinkCancelled());
    await done;
    await sub.cancel();
    final fractions = seen
        .whereType<CardConverting>()
        .map((s) => s.fraction)
        .toList();
    // The current state first, then at most one update per percent.
    expect(fractions.length, lessThanOrEqualTo(103));
    expect(fractions, contains(1.0));
    expect(fractions.last, isNull);
  });

  group('progress fractions', () {
    test('bytes copied while copying, the converter later', () {
      expect(
        progressFraction(
          const TextIngestProgress(
            TextIngestStage.copying,
            bytesDone: 50,
            bytesTotal: 200,
          ),
        ),
        0.25,
      );
      expect(
        progressFraction(
          const TextIngestProgress(TextIngestStage.converting, fraction: 0.6),
        ),
        0.6,
      );
      expect(
        progressFraction(const TextIngestProgress(TextIngestStage.sniffing)),
        isNull,
      );
    });
  });

  group('on the card', () {
    Future<
      ({
        AddTextFileUseCase flow,
        FakeTextFilePicker picker,
        FakeTextLinkGateway gw,
        List<String> said,
      })
    >
    pump(WidgetTester tester, {PickedTextFile? pick}) async {
      final w = _world(pick);
      final said = <String>[];
      tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (
            message,
          ) async {
            if (message is Map && message['type'] == 'announce') {
              said.add((message['data'] as Map)['message'] as String);
            }
            return null;
          });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler<dynamic>(
              SystemChannels.accessibility,
              null,
            ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            companionTextCardPortProvider.overrideWithValue(
              AddFileCardPort(w.flow),
            ),
            companionCardBookTitleProvider.overrideWith(
              (ref, id) async => 'Dracula',
            ),
          ],
          child: MaterialApp(
            theme: GolpoTheme.dark(),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: CompanionTextCard(bookId: _book),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return (flow: w.flow, picker: w.picker, gw: w.gw, said: said);
    }

    testWidgets('a valid pick shows progress, then the linked text', (
      tester,
    ) async {
      final w = await pump(tester, pick: _file('Dracula.epub'));
      await tester.tap(find.byKey(companionAddFileKey));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(companionProgressKey), findsOneWidget);
      for (var i = 1; i <= 100; i++) {
        w.gw.last.progress(i / 100);
        await tester.pump();
      }
      w.gw.last.finish(
        TextLinked(
          LinkedTextView.fromLink(_link('Dracula', TextFormat.epub, 2000000)),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Dracula'), findsOneWidget);
      expect(find.textContaining('2 MB'), findsOneWidget);
      // Announced once per kind of change, never per progress tick.
      expect(w.said, ['Preparing the text', 'Text linked to Dracula']);
    });

    testWidgets('Cancel mid-copy shows the unlinked card again', (
      tester,
    ) async {
      final w = await pump(tester, pick: _file('Dracula.epub'));
      await tester.tap(find.byKey(companionAddFileKey));
      await tester.pump();
      await tester.pump();
      w.gw.last.progress(0.4);
      await tester.pump();
      await tester.tap(find.byKey(companionCancelKey));
      await tester.pump();
      await tester.pump();
      expect(w.gw.last.cancelled, isTrue);
      expect(find.byKey(companionAddFileKey), findsOneWidget);
      expect(find.byKey(companionProgressKey), findsNothing);
      expect(w.picker.discarded, hasLength(1));
    });

    testWidgets('a dismissed picker leaves the card and says nothing', (
      tester,
    ) async {
      final w = await pump(tester);
      await tester.tap(find.byKey(companionAddFileKey));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(companionAddFileKey), findsOneWidget);
      expect(w.said, isEmpty);
      expect(w.picker.opened, 1);
    });

    testWidgets('a PDF shows the sentence and links nothing', (tester) async {
      final w = await pump(tester, pick: _file('Dracula.pdf'));
      w.gw.autoResult = linkResultOf(
        const CompanionLinkNotStored(
          TextIngestRefused(TextIngestStage.sniffing, TextRefusal.unknown),
        ),
      );
      await tester.tap(find.byKey(companionAddFileKey));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(
        find.text('Golpo can link EPUB, MOBI and TXT files'),
        findsOneWidget,
      );
      expect(find.byKey(companionReadKey), findsNothing);
    });
  });
}

// Task 1.20 of add-companion-texts: choosing a text result of the Search tab
// opens the "Choose an audiobook" sheet. Over fakes (search plugin, library
// port, Link a text port, confirmations) for the sheet; one case on the real
// compositions (library, companion texts, download manager). Regenerate the
// goldens from `app/` with:
//   fvm flutter test --update-goldens test/features/search/text_results_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'dart:io' show HttpOverrides;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_port.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_sheet.dart';
import 'package:golpo/features/companion_text/link/link_text_port.dart';
import 'package:golpo/features/companion_text/link/link_text_strings.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/choose_audiobook_harness.dart';
import '../../support/companion_text_wiring_rig.dart' show wiringEpub;
import '../../support/downloads_wiring_rig.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/range_file_server.dart';
import '../../support/search_harness.dart';
import '../../theme/font_loader.dart';
import '../companion_text/fake_link_text_port.dart';

String get _gid => pluginScenario.plugin('Project Gutenberg').id;

FakeChoosePort get _choose => chooseScenario.port;
FakeLinkTextPort get _link => chooseScenario.link;
FakeConfirmations get _confirm => chooseScenario.confirm;
const _book = chooseBook;

Future<void> _open(
  WidgetTester tester, {
  required ChooseAudiobookData data,
  List<TextItem>? items,
  bool dark = true,
  bool narrow = false,
  double height = 640,
}) => openChooseSearch(
  tester,
  data: data,
  items: items,
  dark: dark,
  narrow: narrow,
  height: height,
);

Future<void> _tapResult(WidgetTester tester) async {
  await tester.tap(shownSearchRow);
  await tester.pumpAndSettle();
}

Finder _row(String id) => find.byKey(chooseAudiobookRowKey(id));

double _y(WidgetTester tester, String id) => tester.getTopLeft(_row(id)).dy;

Finder get _sheet => find.byKey(chooseAudiobookSheetKey);

ChooseAudiobookData _library() => ChooseAudiobookData(
  books: [
    _book('dune', 'Dune', author: 'Frank Herbert'),
    _book('dn', 'Dracula: A Novel', author: 'Bram Stoker'),
    _book('d', 'Dracula', author: 'Bram Stoker'),
  ],
);

void main() {
  setUpAll(loadGolpoFonts);

  group('opening and ranking', () {
    testWidgets('tapping a text result opens the sheet with the text on top', (
      tester,
    ) async {
      await _open(tester, data: _library());
      expect(_sheet, findsNothing);
      await _tapResult(tester);
      expect(_sheet, findsOneWidget);
      expect(find.text('Choose an audiobook'), findsOneWidget);
      final top = find.descendant(
        of: _sheet,
        matching: find.text('Bram Stoker · EPUB and TXT'),
      );
      expect(top, findsOneWidget);
    });

    testWidgets('the exact title is first, then contained, then the rest', (
      tester,
    ) async {
      await _open(tester, data: _library());
      await _tapResult(tester);
      expect(_y(tester, 'd'), lessThan(_y(tester, 'dn')));
      expect(_y(tester, 'dn'), lessThan(_y(tester, 'dune')));
      expect(find.text('Best matches'), findsOneWidget);
      expect(find.text('Other audiobooks'), findsOneWidget);
      expect(find.text('Link to this book'), findsNWidgets(3));
    });

    testWidgets('the author breaks a tie between equal titles', (tester) async {
      await _open(
        tester,
        data: ChooseAudiobookData(
          books: [
            _book('x', 'Dracula', author: 'Someone Else'),
            _book('y', 'Dracula', author: 'Stoker, Bram'),
          ],
        ),
      );
      await _tapResult(tester);
      expect(_y(tester, 'y'), lessThan(_y(tester, 'x')));
    });

    testWidgets('with no similar book the list is just "Your audiobooks"', (
      tester,
    ) async {
      await _open(
        tester,
        data: ChooseAudiobookData(
          books: [_book('b', 'Zebra'), _book('a', 'Apple')],
        ),
      );
      await _tapResult(tester);
      expect(find.text('Your audiobooks'), findsOneWidget);
      expect(find.text('Other audiobooks'), findsNothing);
      expect(_y(tester, 'a'), lessThan(_y(tester, 'b')));
    });
  });

  group('the state of each book', () {
    testWidgets('no text, has a text, text downloading', (tester) async {
      await _open(
        tester,
        data: ChooseAudiobookData(
          books: [
            _book('n', 'Dracula'),
            _book('h', 'Dracula', state: ChooseBookTextState.hasText),
            _book('t', 'Dracula', state: ChooseBookTextState.downloading),
          ],
        ),
      );
      final handle = tester.ensureSemantics();
      await _tapResult(tester);
      expect(find.text('No text'), findsOneWidget);
      expect(find.text('Has a text'), findsOneWidget);
      expect(find.text('Text downloading'), findsOneWidget);
      expect(tester.getSemantics(_row('h')).label, 'Dracula, has a text');
      handle.dispose();
    });

    testWidgets('a row reads as one sentence with the author', (tester) async {
      await _open(tester, data: _library());
      final handle = tester.ensureSemantics();
      await _tapResult(tester);
      expect(
        tester.getSemantics(_row('d')).label,
        'Dracula, by Bram Stoker, no text',
      );
      handle.dispose();
    });
  });

  group('choosing a book', () {
    testWidgets('starts the download for that book and closes the sheet', (
      tester,
    ) async {
      await _open(tester, data: _library());
      await _tapResult(tester);
      await tester.tap(_row('d'));
      await tester.pumpAndSettle();
      final choice = _link.downloads.single;
      expect(choice.bookId, 'd');
      expect(choice.bookTitle, 'Dracula');
      expect(choice.pluginId, _gid);
      expect(choice.itemId, 'g345');
      expect(choice.format, TextFormat.epub);
      expect(_sheet, findsNothing);
      expect(find.text('Downloading the text.'), findsOneWidget);
      expect(_confirm.asked, isEmpty);
    });

    testWidgets('a refusal shows the port sentence and keeps the sheet', (
      tester,
    ) async {
      await _open(tester, data: _library());
      _link.downloadResult = const LinkTextFailed(
        LinkTextStrings.anotherDownloading,
      );
      await _tapResult(tester);
      await tester.tap(_row('d'));
      await tester.pumpAndSettle();
      expect(_sheet, findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(chooseAudiobookMessageKey),
          matching: find.text(
            'Another text is already downloading for this audiobook. Cancel '
            'it in Downloads first.',
          ),
        ),
        findsNothing,
      );
      expect(
        tester.widget<Text>(find.byKey(chooseAudiobookMessageKey)).data,
        'Could not link: Another text is already downloading for this '
        'audiobook. Cancel it in Downloads first.',
      );
      // The user can try another book.
      _link.downloadResult = const LinkTextDone('ok');
      await tester.tap(_row('dn'));
      await tester.pumpAndSettle();
      expect(_sheet, findsNothing);
      expect(_link.downloads.map((c) => c.bookId), ['d', 'dn']);
    });

    testWidgets('a book that has a text asks the replace confirmation first', (
      tester,
    ) async {
      final old = storedText('t1', title: 'Old Dracula', bookId: 'd');
      await _open(
        tester,
        data: ChooseAudiobookData(
          books: [_book('d', 'Dracula', state: ChooseBookTextState.hasText)],
          texts: [old],
        ),
      );
      _confirm.answer = false;
      await _tapResult(tester);
      await tester.tap(_row('d'));
      await tester.pumpAndSettle();
      expect(_confirm.asked, ['Old Dracula -> Dracula']);
      expect(_link.downloads, isEmpty);
      expect(_sheet, findsOneWidget);
      _confirm.answer = true;
      await tester.tap(_row('d'));
      await tester.pumpAndSettle();
      expect(_link.downloads.single.bookId, 'd');
      expect(_sheet, findsNothing);
    });

    testWidgets('an unlinked copy on the device is linked with no download', (
      tester,
    ) async {
      final stored = storedText(
        'u1',
        title: 'Dracula',
        pluginId: _gid,
        itemId: 'g345',
      );
      await _open(
        tester,
        data: ChooseAudiobookData(
          books: [_book('d', 'Dracula')],
          texts: [stored],
        ),
      );
      await _tapResult(tester);
      await tester.tap(_row('d'));
      await tester.pumpAndSettle();
      expect(_link.linked, ['u1:false']);
      expect(_link.downloads, isEmpty);
    });

    testWidgets('the book this text is already linked to does nothing', (
      tester,
    ) async {
      final stored = storedText(
        'l1',
        title: 'Dracula',
        bookId: 'd',
        pluginId: _gid,
        itemId: 'g345',
      );
      await _open(
        tester,
        data: ChooseAudiobookData(
          books: [_book('d', 'Dracula', state: ChooseBookTextState.hasText)],
          texts: [stored],
        ),
      );
      await _tapResult(tester);
      expect(
        find.text('This text is already linked to this audiobook'),
        findsOneWidget,
      );
      expect(find.text('Link to this book'), findsNothing);
      await tester.tap(_row('d'));
      await tester.pumpAndSettle();
      expect(_link.downloads, isEmpty);
      expect(_link.linked, isEmpty);
      expect(_confirm.asked, isEmpty);
      expect(_sheet, findsOneWidget);
    });
  });

  group('empty library and failures', () {
    testWidgets('explains that a text needs an audiobook, offers no link', (
      tester,
    ) async {
      await _open(tester, data: const ChooseAudiobookData());
      await _tapResult(tester);
      expect(find.byKey(chooseAudiobookEmptyKey), findsOneWidget);
      expect(
        find.text(
          'A text needs an audiobook to link to. Add an audiobook to your '
          'library first.',
        ),
        findsOneWidget,
      );
      expect(find.text('Link to this book'), findsNothing);
      await tester.tap(find.byKey(chooseAudiobookEmptyActionKey));
      await tester.pumpAndSettle();
      expect(_sheet, findsNothing);
      expect(find.byKey(searchFieldKey), findsNothing);
      expect(_link.downloads, isEmpty);
    });

    testWidgets('a library that cannot be read offers Try again', (
      tester,
    ) async {
      await _open(tester, data: _library());
      _choose.error = StateError('x');
      await _tapResult(tester);
      expect(find.text('The library could not be read. Try again.'), findsOne);
      _choose.error = null;
      await tester.tap(find.byKey(chooseAudiobookRetryKey));
      await tester.pumpAndSettle();
      expect(_row('d'), findsOneWidget);
    });
  });

  group('a large library', () {
    testWidgets('builds only the rows on screen and ranks once', (
      tester,
    ) async {
      final books = [
        for (var i = 0; i < 5000; i++)
          _book('b$i', 'Book number $i', author: 'Author ${i % 50}'),
        _book('d', 'Dracula', author: 'Bram Stoker'),
      ];
      await _open(tester, data: ChooseAudiobookData(books: books));
      await _tapResult(tester);
      expect(_choose.loads, 1);
      expect(find.byType(ChooseBookRow).evaluate().length, lessThan(30));
      expect(_y(tester, 'd'), lessThan(300));
      await tester.drag(
        find.bySubtype<ListView>().last,
        const Offset(0, -2000),
      );
      await tester.pump();
      expect(find.byType(ChooseBookRow).evaluate().length, lessThan(30));
      expect(_choose.loads, 1);
    });
  });

  group('accessibility', () {
    testWidgets('title is a header; rows are 44 pt controls', (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester, data: _library());
      await _tapResult(tester);
      final header = tester.getSemantics(find.text('Choose an audiobook'));
      expect(header.getSemanticsData().flagsCollection.isHeader, isTrue);
      expect(tester.getSize(_row('d')).height, greaterThanOrEqualTo(44));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('at 200% text on 320 pt nothing overflows', (tester) async {
      await _open(
        tester,
        data: ChooseAudiobookData(
          books: [
            _book(
              'd',
              'Dracula; or, The Un-Dead: the complete annotated edition',
              author: 'Bram Stoker and Another Very Long Editor Name',
            ),
            _book('e', 'Emma', state: ChooseBookTextState.hasText),
          ],
        ),
        narrow: true,
        height: 900,
      );
      await _tapResult(tester);
      expect(tester.takeException(), isNull);
      expect(_row('d'), findsOneWidget);
    });

    testWidgets('focus returns to the tapped result when the sheet closes', (
      tester,
    ) async {
      await _open(tester, data: _library());
      final ink = find.descendant(
        of: shownSearchRow,
        matching: find.byType(InkWell),
      );
      final inkFinder = ink.evaluate().isEmpty ? shownSearchRow : ink;
      final element = tester.element(
        find
            .descendant(of: inkFinder.first, matching: find.byType(Padding))
            .first,
      );
      Focus.of(element).requestFocus();
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus;
      expect(focused, isNotNull);
      await tester.tap(shownSearchRow);
      await tester.pumpAndSettle();
      expect(_sheet, findsOneWidget);
      Navigator.of(tester.element(_sheet)).pop();
      await tester.pumpAndSettle();
      expect(_sheet, findsNothing);
      expect(FocusManager.instance.primaryFocus, same(focused));
    });
  });

  group('goldens', () {
    for (final dark in [true, false]) {
      final theme = dark ? 'dark' : 'light';
      testWidgets('the sheet, $theme', tags: ['golden'], (tester) async {
        await _open(
          tester,
          dark: dark,
          narrow: true,
          height: 900,
          data: ChooseAudiobookData(
            books: [
              _book('d', 'Dracula', author: 'Bram Stoker'),
              _book(
                'dn',
                'Dracula: A Novel',
                author: 'Bram Stoker',
                state: ChooseBookTextState.hasText,
              ),
              _book(
                'c',
                'Carmilla',
                author: 'Sheridan Le Fanu',
                state: ChooseBookTextState.downloading,
              ),
              _book('dune', 'Dune', author: 'Frank Herbert'),
            ],
          ),
        );
        await _tapResult(tester);
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp).first,
          matchesGoldenFile('goldens/text_results_sheet_$theme.png'),
        );
      });
    }
  });

  group('on the real compositions', () {
    late WiringRig rig;

    setUp(() async {
      // The widget binding blocks real HTTP; this group serves a file from
      // a loopback server.
      HttpOverrides.global = null;
      rig = await WiringRig.start();
      addTearDown(() => rig.close());
    });

    test(
      'rank the real library, choose a book, a download entry exists',
      () async {
        await rig.launch();
        final repository = await rig.container.read(
          libraryRepositoryProvider.future,
        );
        await repository.createBook(
          const NewBook(title: 'Dune', author: 'Frank Herbert'),
        );
        final dracula = await repository.createBook(
          const NewBook(title: 'Dracula', author: 'Bram Stoker'),
        );
        final bytes = wiringEpub();
        rig.server.files['dracula.epub'] = ServedFile(bytes);
        rig.plugins.textAnswers['g345'] = StartDescriptorFetched(
          textDescriptorToDownload(
            TextDownloadDescriptor(
              file: TextDownloadFile(url: rig.server.url('dracula.epub')),
              format: TextFormat.epub,
            ),
          ),
        );
        final result = SearchResultVm.fromTextItem(
          const SearchSource.text(id: wiringPluginId, displayName: 'Mock'),
          textItem('g345', formats: const [TextFormat.epub]),
        );

        final data = await rig.container
            .read(chooseAudiobookPortProvider)
            .load();
        final entries = chooseEntriesFor(result, data);
        final rows = entries.whereType<ChooseRow>().toList();
        expect(rows.first.book.id, dracula.id);
        expect(rows.first.book.state, ChooseBookTextState.none);

        final done = await rig.container
            .read(linkTextPortProvider)
            .download(
              TextDownloadChoice(
                pluginId: wiringPluginId,
                itemId: 'g345',
                format: TextFormat.epub,
                bookId: rows.first.book.id,
                bookTitle: rows.first.book.title,
              ),
            );
        expect(done, isA<LinkTextDone>());
        await rig.entryIn('Text for Dracula', DownloadEntryState.finished);

        final after = await rig.container
            .read(chooseAudiobookPortProvider)
            .load();
        final state = {for (final b in after.books) b.id: b.state};
        expect(state[dracula.id], ChooseBookTextState.hasText);
        expect(
          chooseEntriesFor(
            result,
            after,
          ).whereType<ChooseRow>().first.alreadyHere,
          isTrue,
        );
      },
    );
  });
}

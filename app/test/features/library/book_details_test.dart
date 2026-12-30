// The details of a library book (complete-book-details task 3.3): what the
// screen shows, where it says the values came from, editing them, and the
// look at 200% text, in a tablet width, in light and dark and right to left.
// Regenerate the goldens from `app/` with:
//   fvm flutter test --update-goldens test/features/library/book_details_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/book_details_section.dart';
import 'package:golpo/features/book_detail/library_book_detail_screen.dart';
import 'package:golpo/features/library/edit/edit_item_screen.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/library_harness.dart';
import '../../support/search_a11y_harness.dart';
import '../../theme/font_loader.dart';
import '../book_detail/library_book_harness.dart';

const _plugin = 'org.example.lookup';
const _description =
    'A made-up story of a lighthouse keeper and the letters that never came. '
    '<b>Not bold</b> & <script>nothing</script>. ' // text, never markup
    'The keeper writes back each night, and every morning the sea answers in '
    'its own way. Over many winters the village learns to read the tide as '
    'one reads a face, and the keeper learns to be read. This sentence only '
    'makes the text long enough to need "Show more" on a narrow screen.';

Future<LibraryBook> _seed({
  bool plugin = true,
  String description = _description,
}) async {
  final book = await seedChapteredBook(title: 'The Lighthouse Letters');
  final repo = testLibrary.repository;
  await repo.fillMissingDetails(
    book.id,
    details: const BookDetailValues(
      narrators: ['Ana Reis', 'Tomas Wren'],
      series: BookSeries('Tide Tales', '2'),
    ),
    source: const DetailSource.file(),
  );
  if (plugin) {
    await repo.fillMissingDetails(
      book.id,
      details: BookDetailValues(
        description: description,
        publisher: 'Made Up Audio',
        releaseDate: '2021-03',
        isbn: '9780306406157',
      ),
      source: const DetailSource.plugin(_plugin),
    );
  }
  return book;
}

InstalledPluginView _view(String name) => InstalledPluginView(
  pluginId: _plugin,
  name: name,
  version: '1.0.0',
  trust: PluginTrust.firstParty,
  publisher: null,
  capabilities: const {},
  state: const PluginUiEnabled(),
  userEnabled: true,
);

final _installed = installedPluginsProvider.overrideWith(
  (ref) => Stream.value([_view('Lookup Example')]),
);
final _removed = installedPluginsProvider.overrideWith(
  (ref) => Stream.value(const []),
);

Future<void> _scrollTo(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('shows the details that have a value and one line of sources', (
    tester,
  ) async {
    final book = await _seed();
    await openLibraryBook(tester, book, overrides: [_installed]);
    await _scrollTo(tester, find.byKey(bookDetailsKey));

    expect(find.text('Ana Reis, Tomas Wren'), findsOneWidget);
    expect(find.text('Tide Tales, book 2'), findsOneWidget);
    expect(find.text('Made Up Audio'), findsOneWidget);
    expect(find.text('2021-03'), findsOneWidget);
    expect(find.text('9780306406157'), findsOneWidget);
    // No value, no row.
    expect(find.text('Language'), findsNothing);
    final line = tester.widget<Text>(find.byKey(bookDetailsSourceKey)).data!;
    expect(line, contains('From the file: Narrators, Series'));
    expect(line, contains('From Lookup Example'));
  });

  testWidgets('a plugin that is gone still gives a sensible source', (
    tester,
  ) async {
    final book = await _seed();
    await openLibraryBook(tester, book, overrides: [_removed]);
    await _scrollTo(tester, find.byKey(bookDetailsKey));

    final line = tester.widget<Text>(find.byKey(bookDetailsSourceKey)).data!;
    expect(line, contains('From a plugin that is no longer installed'));
  });

  testWidgets('one source for everything is named once', (tester) async {
    final book = await _seed(plugin: false);
    await openLibraryBook(tester, book);
    await _scrollTo(tester, find.byKey(bookDetailsKey));

    expect(
      tester.widget<Text>(find.byKey(bookDetailsSourceKey)).data,
      'From the file',
    );
  });

  testWidgets('a book without details shows no block', (tester) async {
    final book = await seedChapteredBook();
    await openLibraryBook(tester, book);
    expect(find.byKey(bookDetailsKey), findsNothing);
  });

  testWidgets('a description is text, shortened, and opens with Show more', (
    tester,
  ) async {
    final book = await _seed();
    useNarrowPhone(tester);
    await openLibraryBook(tester, book, overrides: [_installed]);
    await _scrollTo(tester, find.byKey(bookDescriptionToggleKey));

    expect(find.textContaining('<b>Not bold</b>'), findsOneWidget);
    expect(find.text('Show more'), findsOneWidget);
    expect(linesOf(tester, find.textContaining('A made-up story')), 5);

    await tester.tap(find.byKey(bookDescriptionToggleKey));
    await tester.pumpAndSettle();
    expect(find.text('Show less'), findsOneWidget);
    expect(
      linesOf(tester, find.textContaining('A made-up story')),
      greaterThan(5),
    );
  });

  Future<void> openEdit(WidgetTester tester) async {
    await _scrollTo(tester, find.byKey(libraryBookEditKey));
    await tester.ensureVisible(find.byKey(libraryBookEditKey));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(libraryBookEditKey),
        matching: find.byType(TextButton),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> typeIn(WidgetTester tester, MissingDetail f, String t) async {
    await _scrollTo(tester, find.byKey(editDetailKey(f)));
    await tester.enterText(find.byKey(editDetailKey(f)), t);
  }

  testWidgets('edited details are saved as yours', (tester) async {
    final book = await _seed();
    await openLibraryBook(tester, book, overrides: [_installed]);
    await openEdit(tester);

    // The form starts with what the book has.
    await _scrollTo(tester, find.byKey(editDetailKey(MissingDetail.narrators)));
    expect(
      tester
          .widget<TextField>(find.byKey(editDetailKey(MissingDetail.narrators)))
          .controller!
          .text,
      'Ana Reis\nTomas Wren',
    );
    await typeIn(tester, MissingDetail.language, 'pt-br');
    await typeIn(tester, MissingDetail.publisher, '');
    await tester.tap(find.byKey(editSaveKey));
    await tester.pumpAndSettle();

    final meta = (await testLibrary.repository.getMetadata(book.id))!;
    expect(meta.language.value, 'pt-BR');
    expect(meta.language.source, const DetailSource.user());
    expect(meta.publisher.isCleared, isTrue);
    expect(meta.narrators.source, const DetailSource.file());
    await _scrollTo(tester, find.byKey(bookDetailsKey));
    expect(find.text('Made Up Audio'), findsNothing);
    // The name of the language, not its code.
    expect(find.text('Portuguese'), findsOneWidget);
    expect(find.text('pt-BR'), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(bookDetailsSourceKey)).data,
      contains('Edited by you: Language'),
    );
  });

  testWidgets('a detail found while the screen is open shows at once', (
    tester,
  ) async {
    final book = await _seed(plugin: false);
    await openLibraryBook(tester, book, overrides: [_installed]);
    await _scrollTo(tester, find.byKey(bookDetailsKey));
    expect(find.text('Made Up Audio'), findsNothing);

    await tester.runAsync(
      () => testLibrary.repository.fillMissingDetails(
        book.id,
        details: const BookDetailValues(publisher: 'Made Up Audio'),
        source: const DetailSource.plugin(_plugin),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Made Up Audio'), findsOneWidget);
  });

  testWidgets('a refused value names its field and keeps what was typed', (
    tester,
  ) async {
    final book = await _seed();
    await openLibraryBook(tester, book, overrides: [_installed]);
    await openEdit(tester);

    await typeIn(tester, MissingDetail.publisher, 'Changed Publisher');
    await typeIn(tester, MissingDetail.isbn, '123');
    await tester.tap(find.byKey(editSaveKey));
    await tester.pumpAndSettle();

    expect(find.byKey(editScreenKey), findsOneWidget);
    await _scrollTo(tester, find.byKey(editDetailKey(MissingDetail.isbn)));
    expect(find.textContaining('Not an ISBN'), findsOneWidget);
    await _scrollTo(tester, find.byKey(editDetailKey(MissingDetail.publisher)));
    expect(
      tester
          .widget<TextField>(find.byKey(editDetailKey(MissingDetail.publisher)))
          .controller!
          .text,
      'Changed Publisher',
    );
    final meta = (await testLibrary.repository.getMetadata(book.id))!;
    expect(meta.publisher.value, 'Made Up Audio');
  });

  testWidgets('a long description is refused in plain words', (tester) async {
    final book = await _seed();
    await openLibraryBook(tester, book, overrides: [_installed]);
    await openEdit(tester);

    await typeIn(
      tester,
      MissingDetail.description,
      'x' * (BookDetailLimits.maxDescriptionLength + 1),
    );
    await tester.tap(find.byKey(editSaveKey));
    await tester.pumpAndSettle();

    await _scrollTo(
      tester,
      find.byKey(editDetailKey(MissingDetail.description)),
    );
    expect(find.textContaining('description is too long'), findsOneWidget);
    expect(find.byKey(editScreenKey), findsOneWidget);
  });

  group('the look', () {
    for (final (theme, dark) in [('light', false), ('dark', true)]) {
      Future<void> shoot(
        WidgetTester tester,
        String name, {
        TextDirection? rtl,
      }) async {
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$name overflows');
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(
            find.byType(MaterialApp).first,
            matchesGoldenFile('goldens/book_details_${name}_$theme.png'),
          );
        } finally {
          handle.dispose();
        }
      }

      void brightness(WidgetTester tester) {
        tester.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      }

      Future<void> showDetails(WidgetTester tester, LibraryBook book) async {
        await openLibraryBook(tester, book, overrides: [_installed]);
        await _scrollTo(tester, find.byKey(bookDetailsKey));
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -150));
        await tester.pumpAndSettle();
      }

      testWidgets(
        'narrow phone, 200% text, long names, $theme',
        tags: ['golden'],
        (tester) async {
          final book = await _seed(
            description:
                '$_description Narrated by a person with a very long name '
                'indeed.',
          );
          await testLibrary.repository.updateBookDetails(
            book.id,
            narrators: const FieldChange([
              'Bartholomew Featherstonehaugh-Cholmondeley the Third',
              'Ana Reis',
            ]),
          );
          brightness(tester);
          useNarrowPhone(tester);
          await showDetails(tester, book);
          await shoot(tester, 'phone');
          await tester.tap(find.byKey(bookDescriptionToggleKey));
          await _scrollTo(tester, find.byKey(bookDetailsSourceKey));
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -250),
          );
          await shoot(tester, 'phone_end');
        },
      );

      testWidgets('tablet, $theme', tags: ['golden'], (tester) async {
        final book = await _seed();
        brightness(tester);
        useDevice(tester, tablet);
        await showDetails(tester, book);
        await shoot(tester, 'tablet');
      });

      testWidgets(
        'the edit form on the narrow phone, $theme',
        tags: ['golden'],
        (tester) async {
          final book = await _seed();
          brightness(tester);
          useNarrowPhone(tester);
          await openLibraryBook(tester, book, overrides: [_installed]);
          await openEdit(tester);
          await tester.dragUntilVisible(
            find.byKey(editDetailKey(MissingDetail.narrators)),
            find.byType(Scrollable).first,
            const Offset(0, -100),
          );
          await shoot(tester, 'edit');
        },
      );
    }

    testWidgets('right to left reads and mirrors', (tester) async {
      final book = await seedChapteredBook(title: 'كتاب');
      await testLibrary.repository.fillMissingDetails(
        book.id,
        details: const BookDetailValues(
          narrators: ['مريم الحسن'],
          publisher: 'دار الاختبار',
        ),
        source: const DetailSource.file(),
      );
      useNarrowPhone(tester, textScale: 1);
      await openLibraryBook(tester, book, overrides: [_installed]);
      await _scrollTo(tester, find.byKey(bookDetailsKey));
      expect(find.text('مريم الحسن'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a screen reader hears label and value together', (
      tester,
    ) async {
      final book = await _seed();
      final handle = tester.ensureSemantics();
      await openLibraryBook(tester, book, overrides: [_installed]);
      await _scrollTo(tester, find.byKey(bookDetailsKey));
      expect(find.bySemanticsLabel('Publisher: Made Up Audio'), findsOneWidget);
      handle.dispose();
    });
  });
}

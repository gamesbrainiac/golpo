import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_result_row.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/library_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/search_harness.dart';

void main() {
  final placeholder = find.byKey(const ValueKey('book-cover-fallback'));

  // The row of the plugin result (a library book may share its title).
  Finder inRow(String title, Finder matching, {String source = 'mock-store'}) =>
      find.descendant(
        of: searchRowFinder(title, sourceId: source),
        matching: matching,
      );

  group('plain text', () {
    const hostile = [
      '<b>Free</b> https://evil.example',
      '<img src=x onerror=alert(1)>',
      '<a href="https://evil.example">click</a>',
      '[click](https://evil.example) **bold** _it_',
      '&lt;script&gt; &amp; &#x41;',
      'tab\there\nnewline \u0007bell \u202Eevil \u0000nul',
    ];
    for (final title in hostile) {
      testWidgets(
        'shows "${title.length > 24 ? title.substring(0, 24) : title}"'
        ' literally',
        (tester) async {
          await showSearchItem(
            tester,
            title: title,
            authors: [title],
            narrators: [title],
          );
          expect(tester.takeException(), isNull);
          final row = searchRowFinder(title);
          expect(row, findsOneWidget);
          // The title, the author line and the narrator line hold the raw text.
          expect(inRow(title, find.text(title)), findsOneWidget);
          expect(inRow(title, find.textContaining(title)), findsWidgets);
          // One plain span each: no markup, no link.
          for (final p in tester.widgetList<RichText>(
            inRow(title, find.byType(RichText)),
          )) {
            expect(p.text.toPlainText(), isNot(contains('\uFFFC')));
            p.text.visitChildren((span) {
              expect(span is TextSpan && span.recognizer != null, isFalse);
              return true;
            });
          }
        },
      );
    }

    testWidgets('a very long title and author truncate and do not overflow', (
      tester,
    ) async {
      final long = 'Dracula ' * 2000;
      await showSearchItem(tester, title: long, authors: [long * 2]);
      expect(tester.takeException(), isNull);
      final title = tester.widget<Text>(
        find.descendant(of: searchRowFinder(long), matching: find.text(long)),
      );
      expect(title.maxLines, 3);
      expect(title.overflow, TextOverflow.ellipsis);
    });

    testWidgets('the row target is at least 44 points tall', (tester) async {
      await showSearchItem(tester, title: 'Dracula');
      expect(
        tester.getSize(searchRowFinder('Dracula')).height,
        greaterThanOrEqualTo(44),
      );
    });
  });

  group('covers', () {
    testWidgets('off the allowlist: placeholder and no request', (
      tester,
    ) async {
      allowCoverDomains('Mock Store', ['covers.example.org']);
      final url = Uri.parse('https://other.example.net/c.jpg');
      await showSearchItem(tester, title: 'Dracula', coverUrl: url);
      expect(inRow('Dracula', placeholder), findsOneWidget);
      expect(inRow('Dracula', find.byType(Image)), findsNothing);
      final covers = searchScenario.covers;
      expect(covers.calls, [('mock-store', url)]);
      expect(covers.reached, isEmpty);
      expect(covers.refused, [url]);
    });

    testWidgets('a plugin that declared nothing reaches nothing', (
      tester,
    ) async {
      await showSearchItem(
        tester,
        title: 'Dracula',
        coverUrl: Uri.parse('https://covers.example.org/c.jpg'),
      );
      expect(inRow('Dracula', placeholder), findsOneWidget);
      expect(searchScenario.covers.reached, isEmpty);
    });

    testWidgets('plain http is not an allowlisted address', (tester) async {
      allowCoverDomains('Mock Store', ['covers.example.org']);
      await showSearchItem(
        tester,
        title: 'Dracula',
        coverUrl: Uri.parse('http://covers.example.org/c.jpg'),
      );
      expect(inRow('Dracula', placeholder), findsOneWidget);
      expect(searchScenario.covers.reached, isEmpty);
    });

    testWidgets('over 2 MB: placeholder, row still taps', (tester) async {
      final url = Uri.parse('https://covers.example.org/c.jpg');
      allowCoverDomains('Mock Store', ['covers.example.org']);
      searchScenario.covers.tooLarge.add(url);
      await showSearchItem(tester, title: 'Dracula', coverUrl: url);
      expect(inRow('Dracula', placeholder), findsOneWidget);
      await tester.tap(searchRowFinder('Dracula'));
      expect(searchScenario.opened.single.title, 'Dracula');
    });

    testWidgets('not an image (host answers nothing): placeholder', (
      tester,
    ) async {
      allowCoverDomains('Mock Store', ['covers.example.org']);
      await showSearchItem(
        tester,
        title: 'Dracula',
        coverUrl: Uri.parse('https://covers.example.org/notimage'),
      );
      expect(inRow('Dracula', placeholder), findsOneWidget);
    });

    testWidgets('an allowlisted cover is shown from the host bytes', (
      tester,
    ) async {
      final url = Uri.parse('https://covers.example.org/c.png');
      allowCoverDomains('Mock Store', ['covers.example.org']);
      searchScenario.covers.images[url] = tinyPng;
      await showSearchItem(tester, title: 'Dracula', coverUrl: url);
      expect(inRow('Dracula', placeholder), findsNothing);
      expect(inRow('Dracula', find.byType(Image)), findsOneWidget);
      expect(searchScenario.covers.reached, [url]);
    });

    testWidgets('no cover address: placeholder and no host call', (
      tester,
    ) async {
      await showSearchItem(tester, title: 'Dracula');
      expect(inRow('Dracula', placeholder), findsOneWidget);
      expect(searchScenario.covers.calls, isEmpty);
    });
  });

  group('fields and badges', () {
    testWidgets('narrator, duration and the credit badge are shown', (
      tester,
    ) async {
      await showSearchItem(
        tester,
        title: 'Dracula',
        narrators: ['Alan Smith', 'Jo Lee'],
        durationSeconds: 11 * 3600 + 30 * 60,
        availability: const CreditAvailability(2),
      );
      expect(
        inRow(
          'Dracula',
          find.textContaining('Narrated by Alan Smith and Jo Lee'),
        ),
        findsOneWidget,
      );
      expect(
        inRow('Dracula', find.textContaining('11 h 30 min')),
        findsOneWidget,
      );
      expect(inRow('Dracula', find.text('2 credits')), findsOneWidget);
      expect(
        inRow('Dracula', find.text('Bram Stoker · Mock Store')),
        findsOneWidget,
      );
    });

    testWidgets('narrator and duration are left out without a gap', (
      tester,
    ) async {
      await showSearchItem(tester, title: 'Dracula');
      expect(inRow('Dracula', find.textContaining('Narrated')), findsNothing);
      // initials, title, "author · source": nothing else (a free book has no
      // badge).
      expect(inRow('Dracula', find.byType(Text)), findsNWidgets(3));
    });

    testWidgets('an owned badge carries text and a free book has none', (
      tester,
    ) async {
      await showSearchItems(tester, const [
        PluginBookItem(
          id: 'a',
          title: 'One',
          authors: [],
          availability: OwnedAvailability(),
        ),
        PluginBookItem(
          id: 'b',
          title: 'Two',
          authors: [],
          availability: FreeAvailability(),
        ),
      ]);
      expect(inRow('One', find.text('Owned')), findsOneWidget);
      expect(inRow('Two', find.text('Free')), findsNothing);
      expect(find.byKey(searchResultBadgeKey('mock-store', 'b')), findsNothing);
    });

    testWidgets('tags of the plugin come after the badge and do not look like '
        'one', (tester) async {
      await showSearchItem(
        tester,
        title: 'Dracula',
        availability: const OwnedAvailability(),
        tags: const ['M4B', 'Unabridged'],
      );
      final badge = find.byKey(searchResultBadgeKey('mock-store', 'item-1'));
      final tag = find.byKey(searchResultTagKey('mock-store', 'item-1', 0));
      expect(
        find.descendant(of: tag, matching: find.text('M4B')),
        findsOneWidget,
      );
      expect(inRow('Dracula', find.text('Unabridged')), findsOneWidget);
      expect(
        tester.getTopLeft(tag).dx,
        greaterThan(tester.getTopRight(badge).dx),
      );
      // The badge has an outline; a tag has none, only a filled box.
      Finder outline(Finder of) => find.descendant(
        of: of,
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).border != null,
        ),
      );
      expect(outline(badge), findsOneWidget);
      expect(outline(tag), findsNothing);
      expect(
        find.descendant(of: tag, matching: find.byType(ColoredBox)),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(searchRowFinder('Dracula')).label,
        'Dracula, Bram Stoker, Mock Store, Owned, M4B, Unabridged',
      );
    });

    testWidgets('a library row shows Play', (tester) async {
      await testLibrary.addBook('Dracula', author: 'Bram Stoker');
      pluginScenario.plugin('Mock Store');
      searchScenario.port.handlers['mock-store'] = (_) async =>
          const PluginSearchPageAnswer(PluginSearchPage(items: []));
      await openSearchTab(tester);
      await typeQuery(tester, 'dracula');
      expect(
        find.descendant(
          of: find.byKey(
            searchResultKey('library', testLibrary.bookIds['Dracula']!),
          ),
          matching: find.text('Play'),
        ),
        findsOneWidget,
      );
    });
  });

  group('duplicate hints', () {
    testWidgets('an exact match says "In your library" and opens the book', (
      tester,
    ) async {
      pluginScenario.plugin('Mock Store');
      await testLibrary.repository.createBook(
        NewBook(
          title: 'Dracula',
          author: 'Bram Stoker',
          sourceId: 'mock-store',
          sourceUrl: pluginBookSourceUrl('mock-store', 'item-1'),
          files: const [NewBookFile(relativePath: 'a.mp3', durationMs: 1000)],
        ),
      );
      await showSearchItem(tester, title: 'Dracula Retold', id: 'item-1');
      expect(
        inRow('Dracula Retold', find.text('In your library')),
        findsOneWidget,
      );
      expect(
        inRow('Dracula Retold', find.text('Possibly in your library')),
        findsNothing,
      );
    });

    testWidgets('a title and author match only hints', (tester) async {
      pluginScenario.plugin('Mock Store');
      await testLibrary.addBook('Dracula', author: 'Bram Stoker');
      await showSearchItem(tester, title: 'Dracula', id: 'other');
      expect(
        inRow('Dracula', find.text('Possibly in your library')),
        findsOneWidget,
      );
      expect(inRow('Dracula', find.text('Free')), findsNothing);
    });

    testWidgets('no match, no hint', (tester) async {
      pluginScenario.plugin('Mock Store');
      await testLibrary.addBook('Dracula', author: 'Someone Else');
      await showSearchItem(tester, title: 'Dracula', id: 'other');
      expect(inRow('Dracula', find.textContaining('library')), findsNothing);
    });
  });
}

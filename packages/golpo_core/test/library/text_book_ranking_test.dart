@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

RankableBook _b(String id, String title, [String? author]) =>
    (id: id, title: title, author: author);

List<String> _order(List<RankableBook> books, String title, List<String> a) => [
  for (final r in rankBooksForText(title: title, authors: a, books: books))
    r.id,
];

void main() {
  const stoker = ['Bram Stoker'];

  test('an exact normalised title comes first, whatever the author', () {
    final books = [
      _b('a', 'Dracula A Novel', 'Bram Stoker'),
      _b('b', 'DRACULA!', 'Someone Else'),
      _b('c', 'Dune', 'Frank Herbert'),
    ];
    expect(_order(books, 'Dracula', stoker), ['b', 'a', 'c']);
  });

  test('the same title ties by author match, then title, then id', () {
    final books = [
      _b('z', 'Dracula', 'Other'),
      _b('y', 'Dracula', 'Stoker, Bram'),
      _b('x', 'dracula', 'Other'),
    ];
    expect(_order(books, 'Dracula', stoker), ['y', 'x', 'z']);
  });

  test('partial word overlap ranks below contained, above none', () {
    final books = [
      _b('n', 'Dune'),
      _b('p', 'The Lair of the White Worm Dracula'),
      _b('o', "Dracula's Guest and Other"),
    ];
    final ranked = rankBooksForText(
      title: "Dracula's Guest",
      authors: const [],
      books: books,
    );
    expect(ranked.map((r) => r.id), ['o', 'p', 'n']);
    expect(ranked.first.titleScore, 0.9);
    expect(ranked.last.isSimilar, isFalse);
  });

  test('books without similarity are kept, last, in title order', () {
    final books = [_b('2', 'Zebra'), _b('1', 'Apple')];
    final ranked = rankBooksForText(
      title: 'Dracula',
      authors: stoker,
      books: books,
    );
    expect(ranked.map((r) => r.id), ['1', '2']);
    expect(ranked.any((r) => r.isSimilar), isFalse);
  });

  test('an author-only match is similar and ranks above no match', () {
    final books = [_b('a', 'Zebra'), _b('b', 'Other', 'Bram Stoker')];
    final ranked = rankBooksForText(
      title: 'Dracula',
      authors: stoker,
      books: books,
    );
    expect(ranked.first.id, 'b');
    expect(ranked.first.isSimilar, isTrue);
  });

  test('accents and punctuation do not matter; empty input is safe', () {
    expect(
      rankBooksForText(
        title: 'Café-Noir',
        authors: const [],
        books: [_b('a', 'cafe noir')],
      ).single.isExactTitle,
      isTrue,
    );
    expect(
      rankBooksForText(title: '', authors: const [], books: const []),
      isEmpty,
    );
  });

  test('the order is deterministic for the same input', () {
    final books = [
      for (var i = 0; i < 200; i++) _b('$i', 'Book ${i % 7}', 'A${i % 3}'),
    ];
    expect(
      _order(books, 'Book 3', const ['A1']),
      _order(books.reversed.toList(), 'Book 3', const ['A1']),
    );
  });
}

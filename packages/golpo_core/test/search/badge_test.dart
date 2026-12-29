import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

const _mock = SearchSource.plugin(id: 'mock-store', displayName: 'Mock Store');

final _context = ContractContext(allowlist: DomainAllowlist.none);

Map<String, Object?> _item(Object? availability, {String id = 'b1'}) => {
  'id': id,
  'title': 'Dracula',
  'authors': ['Bram Stoker'],
  'availability': availability,
};

List<SearchResultVm> _rows(List<Object?> availabilities) {
  final page = validateSearchResult({
    'items': [
      for (var i = 0; i < availabilities.length; i++)
        _item(availabilities[i], id: 'b$i'),
    ],
  }, _context);
  return [
    for (final item in (page as ContractAccepted<PluginSearchPage>).value.items)
      SearchResultVm.fromPluginItem(_mock, item),
  ];
}

final _currency = RegExp(
  r'[$€£¥]|\d\s?(usd|eur|gbp|dollars?|euros?|pounds?)',
  caseSensitive: false,
);

void main() {
  group('badge mapping', () {
    test('owned, free (no badge), 1 credit and 2 credits', () {
      final rows = _rows([
        'owned',
        'free',
        {'credits': 1},
        {'credits': 2},
      ]);
      expect(rows.map((r) => r.badge?.label), [
        'Owned',
        null,
        '1 credit',
        '2 credits',
      ]);
    });

    test('credit counts: 1 is singular, many plural, 0 has no badge', () {
      expect(SearchBadge.credit(1)!.label, '1 credit');
      expect(SearchBadge.credit(2)!.label, '2 credits');
      expect(SearchBadge.credit(1000)!.label, '1000 credits');
      expect(SearchBadge.credit(0), isNull);
      expect(SearchBadge.credit(-3), isNull);
    });

    test('a library book reads Play', () {
      final vm = SearchResultVm.fromLibraryBook(
        LibraryBook(
          id: 'l1',
          parentId: null,
          sortOrder: 0,
          title: 'Dracula',
          addedAt: DateTime.utc(2026),
          author: 'Bram Stoker',
        ),
      );
      expect(vm.badge, SearchBadge.play);
      expect(vm.badge!.label, 'Play');
      expect(vm.source, SearchSource.library);
      expect(vm.spokenLabel, 'Dracula, Bram Stoker, In your library, Play');
    });

    test('tags stay beside the library hint and are read last', () {
      final row = SearchResultVm.fromPluginItem(
        _mock,
        const PluginBookItem(
          id: 'b',
          title: 'Dracula',
          authors: ['Bram Stoker'],
          availability: CreditAvailability(1),
          tags: ['M4B', 'Unabridged'],
        ),
      );
      expect(
        row.spokenLabel,
        'Dracula, Bram Stoker, Mock Store, 1 credit, M4B, Unabridged',
      );
      final memory = SearchMemory(clock: const SystemClock());
      const key = (query: 'dracula', sourceId: 'mock-store', revision: '1');
      memory.remember(
        key,
        'mock-store',
        RememberedSection([row]),
        memory.stampOf('mock-store'),
      );
      expect(memory.recall(key)!.rows.single.tags, ['M4B', 'Unabridged']);
    });

    test('a text result reads Free text and is spoken in lower case', () {
      expect(SearchBadge.freeText.label, 'Free text');
      expect(SearchBadge.freeText.spokenLabel, 'free text');
    });

    test('a price availability is dropped before any row exists', () {
      final rows = _rows([
        {
          'price': {'amount': 9.99, 'currency': 'USD'},
        },
        'free',
      ]);
      expect(rows, hasLength(1));
      expect(rows.single.badge, isNull);
    });

    test('an unknown availability value is dropped; null maps to no badge', () {
      expect(_rows(['borrowed', 5, true, <String, Object?>{}]), isEmpty);
      expect(badgeForAvailability(null), isNull);
    });

    test('no field or label of any row holds a currency amount', () {
      final rows = _rows([
        'owned',
        'free',
        {'credits': 12},
        {'price': 4.5},
      ]);
      for (final r in rows) {
        final text = [
          r.title,
          r.authors.join(),
          r.source.displayName,
          r.badge?.label ?? '',
          r.badge?.spokenLabel ?? '',
          r.spokenLabel,
        ].join(' ');
        expect(text, isNot(matches(_currency)));
      }
      expect(SearchStrings.credits(12), '12 credits');
    });
  });

  group('spoken label', () {
    test('title, author, source, then availability', () {
      final vm = _rows([
        {'credits': 1},
      ]).single;
      expect(vm.spokenLabel, 'Dracula, Bram Stoker, Mock Store, 1 credit');
    });

    test('parts that are missing are left out', () {
      const vm = SearchResultVm(source: _mock, itemId: 'x', title: 'Dracula');
      expect(vm.spokenLabel, 'Dracula, Mock Store');
    });

    test('several authors are joined with "and"', () {
      const vm = SearchResultVm(
        source: _mock,
        itemId: 'x',
        title: 'T',
        authors: ['A', 'B'],
        badge: SearchBadge.owned,
      );
      expect(vm.spokenLabel, 'T, A and B, Mock Store, Owned');
    });
  });

  group('SearchResultVm', () {
    test('is built from a plugin item with every field', () {
      final page = validateSearchResult({
        'items': [
          {
            ..._item('free'),
            'narrators': ['N'],
            'durationSeconds': 3600,
            'coverUrl': 'https://librivox.org/c.jpg',
          },
        ],
      }, _context);
      final item =
          (page as ContractAccepted<PluginSearchPage>).value.items.single;
      final vm = SearchResultVm.fromPluginItem(_mock, item);
      expect(vm.narrators, ['N']);
      expect(vm.durationSeconds, 3600);
      expect(vm.coverUrl, Uri.parse('https://librivox.org/c.jpg'));
      expect(vm.itemId, 'b1');
    });

    test('value equality', () {
      final a = _rows(['free']).single;
      final b = _rows(['free']).single;
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(_rows(['owned']).single));
    });
  });

  group('SearchState and SourceState', () {
    test('equal when query, generation and sections are equal', () {
      SearchState make() => SearchState(
        query: 'dracula',
        generation: 2,
        sections: [
          const SearchSection(SearchSource.library, SourceState.searching()),
          SearchSection(_mock, SourceState.done(_rows(['free']))),
        ],
      );
      expect(make(), make());
      expect(make().hashCode, make().hashCode);
      expect(
        make().withSourceState('library', const SourceState.idle()),
        isNot(make()),
      );
    });

    test('withSourceState replaces one section in place', () {
      final s =
          SearchState(
            query: 'q',
            generation: 1,
            sections: const [
              SearchSection(SearchSource.library, SourceState.searching()),
              SearchSection(_mock, SourceState.searching()),
            ],
          ).withSourceState(
            'mock-store',
            const SourceState.rateLimited(retryAfterSeconds: 60),
          );
      expect(s.sections.map((e) => e.source.id), ['library', 'mock-store']);
      expect(s.stateOf('mock-store')!.retryAfterSeconds, 60);
      expect(s.stateOf('mock-store')!.hasProblem, isTrue);
      expect(s.isComplete, isFalse);
      expect(s.stateOf('nope'), isNull);
    });

    test('done with no rows is empty', () {
      expect(SourceState.done(const []).status, SourceStatus.empty);
      expect(SourceState.done(_rows(['free'])).status, SourceStatus.results);
    });

    test('sections are unmodifiable', () {
      final s = SearchState.initial();
      expect(
        () => s.sections.add(
          const SearchSection(SearchSource.library, SourceState.idle()),
        ),
        throwsUnsupportedError,
      );
    });
  });

  group('CancelToken', () {
    test('cancels once and notifies listeners once', () async {
      final token = CancelToken();
      var calls = 0;
      token.onCancel(() => calls++);
      expect(token.isCancelled, isFalse);
      token.cancel();
      token.cancel();
      await token.whenCancelled;
      await Future<void>.delayed(Duration.zero);
      expect(token.isCancelled, isTrue);
      expect(calls, 1);
    });

    test('a listener added after cancellation still runs', () async {
      final token = CancelToken()..cancel();
      var ran = false;
      token.onCancel(() => ran = true);
      await Future<void>.delayed(Duration.zero);
      expect(ran, isTrue);
    });
  });
}

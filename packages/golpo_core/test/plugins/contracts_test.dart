import 'dart:math';

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

final _allowlist = DomainAllowlist.parse(['librivox.org', '*.archive.org']);
final _now = DateTime.utc(2026, 12, 10, 12);
final _context = ContractContext(allowlist: _allowlist, now: _now);

Map<String, Object?> _item([Map<String, Object?> extra = const {}]) => {
  'id': 'B001',
  'title': 'Dracula',
  'authors': ['Bram Stoker'],
  'availability': 'free',
  ...extra,
};

T _accepted<T>(ContractResult<T> r) {
  expect(r, isA<ContractAccepted<T>>(), reason: '$r');
  return (r as ContractAccepted<T>).value;
}

List<ContractIssue> _issues<T>(ContractResult<T> r) =>
    (r as ContractAccepted<T>).issues;

ContractRejection _rejected<T>(ContractResult<T> r) {
  expect(r, isA<ContractRejected<T>>(), reason: '$r');
  return (r as ContractRejected<T>).rejection;
}

ContractResult<PluginSearchPage> _search(Object? items, [Object? next]) =>
    validateSearchResult({'items': items, 'nextPage': ?next}, _context);

ContractResult<PluginBookDetails> _details(Map<String, Object?> extra) =>
    validateDetails(_item(extra), _context);

String _unit(int n) => List.filled(n, 'a').join();

void main() {
  group('search', () {
    test('valid first page keeps every item and the page token', () {
      final items = [
        for (var i = 0; i < 20; i++) _item({'id': 'B$i', 'title': 'T$i'}),
      ];
      final r = _search(items, 'p2');
      final page = _accepted(r);
      expect(page.items, hasLength(20));
      expect(page.nextPage, 'p2');
      expect(_issues(r), isEmpty);
    });

    test('item fields are typed', () {
      final page = _accepted(
        _search([
          _item({
            'narrators': ['Alan Smith'],
            'durationSeconds': 3600,
            'coverUrl': 'https://covers.example.org/a.jpg#frag',
            'availability': {'credits': 2},
          }),
        ]),
      );
      final item = page.items.single;
      expect(item.id, 'B001');
      expect(item.narrators, ['Alan Smith']);
      expect(item.durationSeconds, 3600);
      expect(item.coverUrl, Uri.parse('https://covers.example.org/a.jpg'));
      expect(item.availability, const CreditAvailability(2));
    });

    test('tags are kept in order, and none are read below API 1.4', () {
      final raw = {
        'items': [
          _item({
            'tags': ['M4B', 'm4b', 'Owned', '9.99', 'MP3'],
          }),
        ],
      };
      ContractResult<PluginSearchPage> read({required bool allowed}) =>
          validateSearchResult(
            raw,
            ContractContext(
              allowlist: DomainAllowlist.none,
              itemTagsAllowed: allowed,
            ),
          );
      final kept = read(allowed: true);
      expect(_accepted(kept).items.single.tags, ['M4B', 'MP3']);
      expect(_issues(kept), hasLength(3));
      final old = read(allowed: false);
      expect(_accepted(old).items.single.tags, isEmpty);
      expect(_issues(old), hasLength(1));
      expect(itemTagsAllowedFor(const ApiVersion(1, 3)), isFalse);
      expect(itemTagsAllowedFor(const ApiVersion(1, 4)), isTrue);
    });

    test('an item without a title is dropped and reported', () {
      final items = [
        for (var i = 0; i < 20; i++)
          if (i == 7)
            {'id': 'x', 'authors': <Object?>[], 'availability': 'owned'}
          else
            _item({'id': 'B$i'}),
      ];
      final r = _search(items);
      expect(_accepted(r).items, hasLength(19));
      expect(_issues(r), [
        const ContractIssue(
          kind: ContractIssueKind.itemDropped,
          path: 'items[7].title',
          reason: ContractReason.missingField,
          index: 7,
        ),
      ]);
    });

    test('price availability drops the item, credits and strings do not', () {
      final r = _search([
        _item({
          'id': 'p',
          'availability': {
            'price': {'amount': 9.99, 'currency': 'USD'},
          },
        }),
        _item({
          'id': 'q',
          'availability': {
            'credits': 1,
            'price': {'amount': 1},
          },
        }),
        _item({'id': 'ok1', 'availability': 'owned'}),
        _item({
          'id': 'ok2',
          'availability': {'credits': 1},
        }),
      ]);
      expect([for (final i in _accepted(r).items) i.id], ['ok1', 'ok2']);
      expect(
        _issues(r).map((i) => i.reason),
        everyElement(ContractReason.unsupportedAvailability),
      );
    });

    final badAvailability = <String, (Object?, ContractReason)>{
      'missing': (null, ContractReason.missingField),
      'unknown string': ('rental', ContractReason.unknownValue),
      'owned in caps': ('OWNED', ContractReason.unknownValue),
      'number': (3, ContractReason.wrongType),
      'list': (['free'], ContractReason.wrongType),
      'empty map': (<String, Object?>{}, ContractReason.unknownValue),
      'credits 0': ({'credits': 0}, ContractReason.outOfRange),
      'credits -1': ({'credits': -1}, ContractReason.outOfRange),
      'credits 1001': ({'credits': 1001}, ContractReason.outOfRange),
      'credits 1.5': ({'credits': 1.5}, ContractReason.outOfRange),
      'credits NaN': ({'credits': double.nan}, ContractReason.outOfRange),
      'credits string': ({'credits': '1'}, ContractReason.wrongType),
    };
    badAvailability.forEach((name, c) {
      test('availability $name is dropped', () {
        final item = _item()..['availability'] = c.$1;
        if (c.$1 == null) item.remove('availability');
        final r = _search([item]);
        expect(_accepted(r).items, isEmpty);
        expect(_issues(r).single.reason, c.$2);
      });
    });

    test('availability boundaries: 1 and 1000 credits pass, 3.0 is 3', () {
      final items = _accepted(
        _search([
          _item({
            'id': 'a',
            'availability': {'credits': 1},
          }),
          _item({
            'id': 'b',
            'availability': {'credits': 1000},
          }),
          _item({
            'id': 'c',
            'availability': {'credits': 3.0},
          }),
        ]),
      ).items;
      expect(
        [for (final i in items) i.availability],
        const [
          CreditAvailability(1),
          CreditAvailability(1000),
          CreditAvailability(3),
        ],
      );
    });

    test('duplicate ids: the later item is dropped', () {
      final r = _search([
        _item({'title': 'First'}),
        _item({'title': 'Second'}),
        _item({'id': 'B002'}),
      ]);
      final page = _accepted(r);
      expect([for (final i in page.items) i.title], ['First', 'Dracula']);
      expect(_issues(r).single.reason, ContractReason.duplicateId);
      expect(_issues(r).single.index, 1);
    });

    test('whole result rejected: not an object, items missing or wrong', () {
      for (final bad in <Object?>[
        null,
        'x',
        3,
        <Object?>[],
        true,
        <Object?, Object?>{1: 2},
      ]) {
        expect(
          _rejected(validateSearchResult(bad, _context)).reason,
          ContractReason.notAnObject,
          reason: '$bad',
        );
      }
      final noItems = validateSearchResult({'nextPage': 'p'}, _context);
      expect(_rejected(noItems).reason, ContractReason.missingField);
      expect(_rejected(noItems).path, 'items');
      for (final bad in <Object?>['x', 3, <String, Object?>{}, true]) {
        expect(
          _rejected(validateSearchResult({'items': bad}, _context)).reason,
          ContractReason.notAList,
        );
      }
      expect(_rejected(noItems).faultReason, 'invalid-output');
    });

    test('lists of nulls and wrong element types are dropped item by item', () {
      final r = _search([null, 1, 'x', <Object?>[], _item()]);
      expect(_accepted(r).items, hasLength(1));
      expect(
        _issues(r).map((i) => i.reason),
        everyElement(ContractReason.notAnObject),
      );
      expect(_issues(r), hasLength(4));
    });

    test('empty items list is a valid empty page', () {
      final page = _accepted(_search([]));
      expect(page.items, isEmpty);
      expect(page.nextPage, isNull);
    });

    test('nextPage: absent, null, bad types and lengths', () {
      expect(_accepted(_search([])).nextPage, isNull);
      expect(
        _accepted(
          validateSearchResult({
            'items': <Object?>[],
            'nextPage': null,
          }, _context),
        ).nextPage,
        isNull,
      );
      expect(_accepted(_search([], _unit(512))).nextPage, _unit(512));
      for (final bad in <Object?>[
        _unit(513),
        '',
        5,
        {'a': 1},
        'a\nb',
        ' a',
      ]) {
        final r = _search([], bad);
        expect(_accepted(r).nextPage, isNull, reason: '$bad');
        expect(_issues(r).single.path, 'nextPage');
      }
    });

    test('only maxSearchItems valid items are kept', () {
      const n = ContractLimits.maxSearchItems;
      final r = _search([
        for (var i = 0; i < n + 5; i++) _item({'id': 'B$i'}),
      ]);
      expect(_accepted(r).items, hasLength(n));
      expect(_issues(r).single.reason, ContractReason.tooMany);
      final exact = _search([
        for (var i = 0; i < n; i++) _item({'id': 'B$i'}),
      ]);
      expect(_issues(exact), isEmpty);
    });

    test('issue reports are capped but counted', () {
      final r = _search([for (var i = 0; i < 300; i++) 'bad']);
      final accepted = r as ContractAccepted<PluginSearchPage>;
      expect(accepted.issues, hasLength(ContractLimits.maxReportedIssues));
      expect(accepted.omittedIssues, 200);
      expect(accepted.issueCount, 300);
    });

    test('unknown fields are ignored and never passed through', () {
      final page = _accepted(
        _search([
          _item({
            'future': {
              'a': List.filled(10, {'b': <Object?>[]}),
            },
            'price': 9.99,
            'x' * 5: 'y',
          }),
        ]),
      );
      expect(
        page.items.single,
        const PluginBookItem(
          id: 'B001',
          title: 'Dracula',
          authors: ['Bram Stoker'],
          availability: FreeAvailability(),
        ),
      );
    });

    test('equality is by value', () {
      expect(_accepted(_search([_item()])), _accepted(_search([_item()])));
      expect(
        _accepted(_search([_item()])).hashCode,
        _accepted(_search([_item()])).hashCode,
      );
      expect(
        _accepted(_search([_item()])),
        isNot(
          _accepted(
            _search([
              _item({'id': 'B2'}),
            ]),
          ),
        ),
      );
    });

    group('ids', () {
      final bad = <String, Object?>{
        'empty': '',
        'number': 5,
        'space ends': ' B1',
        'trailing space': 'B1 ',
        'newline': 'B\n1',
        'tab': 'B\t1',
        'nul': 'B\u00001',
        'bidi override': 'B\u202E1',
        'zero width': 'B​1',
        'lone surrogate': 'B\uD8001',
        '257 chars': 'a' * 257,
        'list': ['B1'],
        'only spaces': '   ',
      };
      bad.forEach((name, id) {
        test('$name is refused', () {
          final r = _search([
            _item({'id': id}),
          ]);
          expect(_accepted(r).items, isEmpty);
          expect(_issues(r).single.path, 'items[0].id');
        });
      });
      test('256 chars, spaces inside, unicode and symbols are fine', () {
        for (final id in [
          'a' * 256,
          'a b',
          'Ünïcödé',
          '日本語',
          'a/b?c=d&e',
          '😀' * 256,
        ]) {
          expect(
            _accepted(
              _search([
                _item({'id': id}),
              ]),
            ).items,
            hasLength(1),
          );
        }
        expect(
          _accepted(
            _search([
              _item({'id': '😀' * 257}),
            ]),
          ).items,
          isEmpty,
        );
      });
    });

    group('display strings', () {
      test('title is stripped of controls and bidi, trimmed, one line', () {
        final page = _accepted(
          _search([
            _item({'title': '  \u202EDra\u0000cu​la\u202C\n\tBook\u0085 '}),
          ]),
        );
        expect(page.items.single.title, 'Dracula  Book');
      });

      test('title empty after sanitising drops the item', () {
        for (final t in ['', '   ', '\u202E​', '\n\t', 7, null]) {
          final r = _search([
            _item({'title': t}),
          ]);
          expect(_accepted(r).items, isEmpty, reason: '$t');
        }
      });

      test('title length boundary: 300 pass, 301 drop', () {
        expect(
          _accepted(
            _search([
              _item({'title': _unit(300)}),
            ]),
          ).items,
          hasLength(1),
        );
        final r = _search([
          _item({'title': _unit(301)}),
        ]);
        expect(_accepted(r).items, isEmpty);
        expect(_issues(r).single.reason, ContractReason.tooLong);
        // Stripped characters do not count.
        expect(
          _accepted(
            _search([
              _item({'title': '${_unit(300)}​​'}),
            ]),
          ).items,
          hasLength(1),
        );
      });

      test('a 2 MiB string is refused without trouble', () {
        final huge = 'a' * (2 * 1024 * 1024);
        final r = _search([
          _item({'title': huge}),
        ]);
        expect(_accepted(r).items, isEmpty);
        expect(_issues(r).single.reason, ContractReason.tooLong);
      });

      test('authors: invalid entries are skipped, the item stays', () {
        final r = _search([
          _item({
            'authors': ['A', 5, '', 'x' * 201, '\u202E', null, 'B'],
          }),
        ]);
        expect(_accepted(r).items.single.authors, ['A', 'B']);
        expect(_issues(r), hasLength(5));
      });

      test('authors is required and must be a list', () {
        for (final bad in <Object?>[
          null,
          'A',
          5,
          {'a': 1},
        ]) {
          final item = _item({'authors': bad});
          if (bad == null) item.remove('authors');
          expect(_accepted(_search([item])).items, isEmpty, reason: '$bad');
        }
        expect(
          _accepted(
            _search([
              _item({'authors': <Object?>[]}),
            ]),
          ).items,
          hasLength(1),
        );
      });

      test('authors beyond the maximum are cut and reported', () {
        final r = _search([
          _item({
            'authors': [for (var i = 0; i < 25; i++) 'A$i'],
          }),
        ]);
        expect(
          _accepted(r).items.single.authors,
          hasLength(ContractLimits.maxPeople),
        );
        expect(_issues(r).single.reason, ContractReason.tooMany);
      });

      test('invalid narrators leave the item with none', () {
        final r = _search([
          _item({'narrators': 'Alan'}),
        ]);
        expect(_accepted(r).items.single.narrators, isEmpty);
        expect(_issues(r).single.path, 'items[0].narrators');
      });
    });

    group('optional numbers', () {
      final bad = <String, Object?>{
        'string': '3600',
        'negative': -1,
        'fraction': 1.5,
        'NaN': double.nan,
        'infinity': double.infinity,
        'beyond one year': ContractLimits.maxDurationSeconds + 1,
        '2^53': 9007199254740992,
        'bool': true,
        'list': [1],
      };
      bad.forEach((name, v) {
        test('durationSeconds $name is dropped, the item kept', () {
          final r = _search([
            _item({'durationSeconds': v}),
          ]);
          expect(_accepted(r).items.single.durationSeconds, isNull);
          expect(_issues(r).single.path, 'items[0].durationSeconds');
        });
      });
      test('durationSeconds boundaries', () {
        for (final (v, expected) in <(Object, int)>[
          (0, 0),
          (1, 1),
          (
            ContractLimits.maxDurationSeconds,
            ContractLimits.maxDurationSeconds,
          ),
          (3600.0, 3600),
          (-0.0, 0),
        ]) {
          expect(
            _accepted(
              _search([
                _item({'durationSeconds': v}),
              ]),
            ).items.single.durationSeconds,
            expected,
          );
        }
      });
      test('null optional fields are simply absent', () {
        final r = _search([
          _item({'durationSeconds': null, 'coverUrl': null, 'narrators': null}),
        ]);
        expect(_issues(r), isEmpty);
      });
    });

    group('cover URL', () {
      const accepted = {
        'https://covers.example.org/a.jpg': 'https://covers.example.org/a.jpg',
        'HTTPS://Covers.Example.ORG/a.jpg': 'https://covers.example.org/a.jpg',
        'https://covers.example.org:443/a.jpg':
            'https://covers.example.org/a.jpg',
        'https://covers.example.org./a.jpg': 'https://covers.example.org/a.jpg',
        'https://covers.example.org/a.jpg?size=1#top':
            'https://covers.example.org/a.jpg?size=1',
        'https://xn--bcher-kva.example/a.jpg':
            'https://xn--bcher-kva.example/a.jpg',
      };
      accepted.forEach((url, expected) {
        test('$url is accepted', () {
          final page = _accepted(
            _search([
              _item({'coverUrl': url}),
            ]),
          );
          expect(page.items.single.coverUrl.toString(), expected);
        });
      });
      const refused = [
        'http://covers.example.org/a.jpg',
        'ftp://covers.example.org/a.jpg',
        'javascript:alert(1)',
        'data:image/png;base64,AAAA',
        '//covers.example.org/a.jpg',
        '/a.jpg',
        'https://user@covers.example.org/a.jpg',
        'https://user:pw@covers.example.org/a.jpg',
        'https://@covers.example.org/a.jpg',
        'https://covers.example.org@evil.example/a.jpg',
        'https://covers.example.org:8443/a.jpg',
        'https://covers.example.org:80/a.jpg',
        'https://covers.example.org\\@evil.example/a.jpg',
        'https://covers.example.org/a\\b.jpg',
        'https://127.0.0.1/a.jpg',
        'https://2130706433/a.jpg',
        'https://0x7f.1/a.jpg',
        'https://[::1]/a.jpg',
        'https://[::ffff:127.0.0.1]/a.jpg',
        'https://10.0.0.5/a.jpg',
        'https://localhost/a.jpg',
        'https://printer.local/a.jpg',
        'https://intranet/a.jpg',
        'https://covers.example.org/a b.jpg',
        'https://covers.example.org/a\n.jpg',
        'https://covers.example.org/\u202E.jpg',
        'https://bücher.example/a.jpg',
        'https://exa%6Dple.org/a.jpg',
        'https://covers..example.org/a.jpg',
        'https://-covers.example.org/a.jpg',
        'https:///a.jpg',
        'https://',
        ' https://covers.example.org/a.jpg',
        '',
      ];
      for (final url in refused) {
        test('${url.replaceAll('\n', r'\n')} is dropped', () {
          final r = _search([
            _item({'coverUrl': url}),
          ]);
          expect(_accepted(r).items.single.coverUrl, isNull);
          expect(_issues(r).single.path, 'items[0].coverUrl');
        });
      }
      test('URL length boundary is 2048', () {
        String url(int n) =>
            'https://covers.example.org/${_unit(n - 'https://covers.example.org/'.length)}';
        expect(
          _accepted(
            _search([
              _item({'coverUrl': url(2048)}),
            ]),
          ).items.single.coverUrl,
          isNotNull,
        );
        final r = _search([
          _item({'coverUrl': url(2049)}),
        ]);
        expect(_issues(r).single.reason, ContractReason.tooLong);
      });
      test('non-string cover URL is dropped', () {
        for (final v in <Object>[
          5,
          true,
          ['https://a.example/x'],
          {},
        ]) {
          final r = _search([
            _item({'coverUrl': v}),
          ]);
          expect(_issues(r).single.reason, ContractReason.wrongType);
        }
      });
      test('the context may demand the allowlist', () {
        final strict = ContractContext(
          allowlist: _allowlist,
          coverUrlsMustBeAllowlisted: true,
        );
        final r = validateSearchResult({
          'items': [
            _item({'id': 'a', 'coverUrl': 'https://librivox.org/c.jpg'}),
            _item({'id': 'b', 'coverUrl': 'https://covers.example.org/c.jpg'}),
          ],
        }, strict);
        final items = _accepted(r).items;
        expect(items[0].coverUrl, isNotNull);
        expect(items[1].coverUrl, isNull);
        expect(_issues(r).single.reason, ContractReason.urlNotAllowed);
      });
    });
  });

  group('details', () {
    test('minimal details are the item fields', () {
      final d = _accepted(_details({}));
      expect(d.item.title, 'Dracula');
      expect(d.chapters, isEmpty);
      expect(d.acquireMethods, isEmpty);
      expect(d.sampleUrl, isNull);
    });

    test('all optional fields pass through typed', () {
      final d = _accepted(
        _details({
          'description': 'A vampire.\r\nLine two.\u0000',
          'publisher': 'Archibald Constable',
          'releaseDate': '1897-05-26',
          'language': 'EN-gb',
          'series': {'name': 'Gothic', 'position': 1.5},
          'chapters': [
            {'title': 'One', 'durationSeconds': 60},
            {'title': 'Two'},
          ],
          'sampleUrl': 'https://librivox.org/s.mp3',
          'sizeBytes': 412000000,
          'acquireMethods': ['credit', 'free', 'credit'],
        }),
      );
      expect(d.description, 'A vampire.\nLine two.');
      expect(d.publisher, 'Archibald Constable');
      expect(d.releaseDate, const PluginReleaseDate(1897, 5, 26));
      expect(d.releaseDate.toString(), '1897-05-26');
      expect(d.language, 'en-GB');
      expect(d.series, const PluginSeries(name: 'Gothic', position: 1.5));
      expect(d.chapters, const [
        PluginChapter(title: 'One', durationSeconds: 60),
        PluginChapter(title: 'Two'),
      ]);
      expect(d.sampleUrl, Uri.parse('https://librivox.org/s.mp3'));
      expect(d.sizeBytes, 412000000);
      expect(d.acquireMethods, [AcquireMethod.credit, AcquireMethod.free]);
    });

    test('sample and size pass through together', () {
      final d = _accepted(
        _details({
          'sampleUrl': 'https://ia800.archive.org/s.mp3',
          'sizeBytes': 412000000,
        }),
      );
      expect(d.sampleUrl.toString(), 'https://ia800.archive.org/s.mp3');
      expect(d.sizeBytes, 412000000);
    });

    test('invalid sample and size are dropped, the rest kept and logged', () {
      final r = _details({
        'sampleUrl': 'https://evil.example/s.mp3',
        'sizeBytes': -5,
        'description': 'kept',
      });
      final d = _accepted(r);
      expect(d.sampleUrl, isNull);
      expect(d.sizeBytes, isNull);
      expect(d.description, 'kept');
      expect(_issues(r).map((i) => (i.path, i.reason)), [
        ('sampleUrl', ContractReason.urlNotAllowed),
        ('sizeBytes', ContractReason.outOfRange),
      ]);
    });

    group('sampleUrl', () {
      const good = [
        'https://librivox.org/s.mp3',
        'HTTPS://LIBRIVOX.ORG/s.mp3',
        'https://librivox.org./s.mp3',
        'https://librivox.org:443/s.mp3',
        'https://ia800.archive.org/s.mp3',
        'https://librivox.org/s.mp3#t=10',
      ];
      for (final url in good) {
        test('$url is accepted', () {
          expect(_accepted(_details({'sampleUrl': url})).sampleUrl, isNotNull);
        });
      }
      const bad = [
        'http://librivox.org/s.mp3',
        'https://evil.example/s.mp3',
        'https://archive.org/s.mp3',
        'https://a.b.archive.org/s.mp3',
        'https://librivox.org.evil.example/s.mp3',
        'https://evil-librivox.org/s.mp3',
        'https://librivox.org@evil.example/s.mp3',
        'https://evil.example@librivox.org/s.mp3',
        'https://librivox.org:8443/s.mp3',
        'https://librivox.org\\.evil.example/s.mp3',
        'https://librivox.org%2eevil.example/s.mp3',
        'https://xn--librivox-6za.org/s.mp3',
        'https://librívox.org/s.mp3',
        'https://127.0.0.1/s.mp3',
        'https://[::1]/s.mp3',
        'https://librivox.org․evil.example/s.mp3',
        'librivox.org/s.mp3',
        'https:librivox.org/s.mp3',
        'https:/librivox.org/s.mp3',
        ' https://librivox.org/s.mp3',
        'https://librivox.org/s.mp3 ',
        'https://librivox.org/\ns.mp3',
        'file:///etc/passwd',
        'javascript:alert(1)',
      ];
      for (final url in bad) {
        test('${url.replaceAll('\n', r'\n')} is dropped', () {
          final r = _details({'sampleUrl': url});
          expect(_accepted(r).sampleUrl, isNull);
          expect(_issues(r).single.path, 'sampleUrl');
        });
      }
      test('the fragment is dropped from the kept URL', () {
        final d = _accepted(
          _details({'sampleUrl': 'https://librivox.org/s.mp3#t=10'}),
        );
        expect(d.sampleUrl, Uri.parse('https://librivox.org/s.mp3'));
        expect(d.sampleUrl!.hasFragment, isFalse);
      });
      test('a wildcard-covered host keeps its own name', () {
        final d = _accepted(
          _details({'sampleUrl': 'https://ia800.archive.org/s.mp3'}),
        );
        expect(d.sampleUrl!.host, 'ia800.archive.org');
      });
      test('an over-long URL is dropped with too-long', () {
        final r = _details({
          'sampleUrl': 'https://librivox.org/${_unit(5000)}.mp3',
        });
        expect(_accepted(r).sampleUrl, isNull);
        expect(_issues(r).single.path, 'sampleUrl');
        expect(_issues(r).single.reason, ContractReason.tooLong);
      });
      test('a non-string is dropped as the wrong type', () {
        for (final bad in <Object>[
          5,
          true,
          ['https://librivox.org/s.mp3'],
        ]) {
          final r = _details({'sampleUrl': bad});
          expect(_accepted(r).sampleUrl, isNull, reason: '$bad');
          expect(_issues(r).single.path, 'sampleUrl');
          expect(_issues(r).single.reason, ContractReason.wrongType);
        }
      });
      test('null is absent: no value and no issue', () {
        final r = _details({'sampleUrl': null, 'sizeBytes': null});
        expect(_accepted(r).sampleUrl, isNull);
        expect(_accepted(r).sizeBytes, isNull);
        expect(_issues(r), isEmpty);
      });
      test('an invalid sample leaves every other field unchanged', () {
        final extra = <String, Object?>{
          'description': 'kept',
          'publisher': 'P',
          'sizeBytes': 7,
          'acquireMethods': ['free'],
        };
        final base = _accepted(_details(extra));
        for (final bad in ['http://librivox.org/s.mp3', 'x', 5]) {
          final r = _details({...extra, 'sampleUrl': bad});
          expect(_accepted(r), base, reason: '$bad');
          expect(_issues(r), hasLength(1));
        }
      });
      test('an empty allowlist allows nothing', () {
        final r = validateDetails(
          _item({'sampleUrl': 'https://librivox.org/s.mp3'}),
          ContractContext(allowlist: DomainAllowlist.none),
        );
        expect(_accepted(r).sampleUrl, isNull);
      });
    });

    group('sizeBytes', () {
      test('boundaries', () {
        expect(_accepted(_details({'sizeBytes': 0})).sizeBytes, 0);
        expect(
          _accepted(_details({'sizeBytes': 9007199254740991})).sizeBytes,
          9007199254740991,
        );
        expect(_accepted(_details({'sizeBytes': 5.0})).sizeBytes, 5);
        for (final bad in <Object>[
          -1,
          9007199254740992,
          1.5,
          double.nan,
          double.infinity,
          double.negativeInfinity,
          '5',
          true,
          [5],
        ]) {
          final r = _details({'sizeBytes': bad});
          expect(_accepted(r).sizeBytes, isNull, reason: '$bad');
          expect(_issues(r).single.path, 'sizeBytes');
        }
      });

      test('an invalid size leaves every other field unchanged', () {
        final extra = <String, Object?>{
          'description': 'kept',
          'sampleUrl': 'https://librivox.org/s.mp3',
        };
        final base = _accepted(_details(extra));
        for (final bad in <Object>[
          -1,
          1.5,
          '5',
          double.nan,
          9007199254740992,
        ]) {
          final r = _details({...extra, 'sizeBytes': bad});
          expect(_accepted(r), base, reason: '$bad');
          expect(_issues(r), hasLength(1));
        }
      });

      test('reasons: wrong type for a string, out of range for numbers', () {
        expect(
          _issues(_details({'sizeBytes': '5'})).single.reason,
          ContractReason.wrongType,
        );
        for (final bad in <Object>[-1, 3.5, double.nan, 9007199254740992]) {
          expect(
            _issues(_details({'sizeBytes': bad})).single.reason,
            ContractReason.outOfRange,
            reason: '$bad',
          );
        }
      });
    });

    test('unknown acquire methods are ignored', () {
      final r = _details({
        'acquireMethods': ['credit', 'purchase', 5, null, 'free'],
      });
      expect(_accepted(r).acquireMethods, [
        AcquireMethod.credit,
        AcquireMethod.free,
      ]);
      expect(
        _accepted(_details({'acquireMethods': 'credit'})).acquireMethods,
        isEmpty,
      );
      expect(
        _accepted(_details({'acquireMethods': List.filled(1000, 'credit')}))
            .acquireMethods,
        [AcquireMethod.credit],
      );
    });

    group('releaseDate', () {
      test('accepted precisions and calendar', () {
        expect(
          _accepted(_details({'releaseDate': '2024'})).releaseDate.toString(),
          '2024',
        );
        expect(
          _accepted(_details({'releaseDate': '2024-02'})).releaseDate
              .toString(),
          '2024-02',
        );
        expect(
          _accepted(_details({'releaseDate': '2024-02-29'})).releaseDate
              .toString(),
          '2024-02-29',
        );
        expect(
          _accepted(_details({'releaseDate': '1000'})).releaseDate,
          isNotNull,
        );
        expect(
          _accepted(_details({'releaseDate': '2999-12-31'})).releaseDate,
          isNotNull,
        );
      });
      for (final bad in <Object>[
        '2023-02-29',
        '2024-13-01',
        '2024-00-10',
        '2024-04-31',
        '2024-1-1',
        '24-01-01',
        '0999',
        '3000',
        '2024-01-01T00:00:00Z',
        ' 2024-01-01',
        '2024/01/01',
        '١٩٩٧',
        20240101,
        true,
      ]) {
        test('releaseDate $bad is dropped', () {
          final r = _details({'releaseDate': bad});
          expect(_accepted(r).releaseDate, isNull);
          expect(_issues(r).single.path, 'releaseDate');
        });
      }
    });

    group('language', () {
      const good = {
        'en': 'en',
        'EN': 'en',
        'pt-br': 'pt-BR',
        'zh-hant-tw': 'zh-Hant-TW',
        'es-419': 'es-419',
        'sl-rozaj': 'sl-rozaj',
        'de-1996': 'de-1996',
        'fil': 'fil',
      };
      good.forEach((tag, expected) {
        test('$tag becomes $expected', () {
          expect(_accepted(_details({'language': tag})).language, expected);
        });
      });
      for (final bad in <Object>[
        '',
        'e',
        'english',
        'en_US',
        'en-',
        '-en',
        'en--US',
        'en-US-x',
        'x-klingon',
        'en us',
        'en\n',
        'e1',
        'en-${'a' * 40}',
        5,
        ['en'],
      ]) {
        test(
          'language ${bad.toString().replaceAll('\n', r'\n')} is dropped',
          () {
            final r = _details({'language': bad});
            expect(_accepted(r).language, isNull);
            expect(_issues(r).single.path, 'language');
          },
        );
      }
    });

    group('series', () {
      test('position is optional and bounded', () {
        expect(
          _accepted(
            _details({
              'series': {'name': 'S'},
            }),
          ).series,
          const PluginSeries(name: 'S'),
        );
        expect(
          _accepted(
            _details({
              'series': {'name': 'S', 'position': 0},
            }),
          ).series?.position,
          0,
        );
        expect(
          _accepted(
            _details({
              'series': {'name': 'S', 'position': 100000},
            }),
          ).series?.position,
          100000,
        );
        final r = _details({
          'series': {'name': 'S', 'position': -1},
        });
        expect(_accepted(r).series, const PluginSeries(name: 'S'));
        expect(_issues(r).single.path, 'series.position');
        for (final p in <Object>[double.nan, double.infinity, '1', 100001]) {
          expect(
            _accepted(
              _details({
                'series': {'name': 'S', 'position': p},
              }),
            ).series?.position,
            isNull,
          );
        }
      });
      test('a series without a usable name is dropped as a whole', () {
        for (final s in <Object?>[
          {'position': 1},
          {'name': ''},
          {'name': 5},
          {'name': 'x' * 201},
          'Gothic',
          5,
          ['a'],
        ]) {
          final r = _details({'series': s});
          expect(_accepted(r).series, isNull, reason: '$s');
          expect(_issues(r).single.path, 'series');
        }
      });
    });

    group('chapters', () {
      test('one invalid chapter drops the whole list, keeping the rest', () {
        for (final bad in <Object?>[
          {'durationSeconds': 5},
          {'title': ''},
          {'title': 5},
          'One',
          null,
          5,
        ]) {
          final r = _details({
            'chapters': [
              {'title': 'One'},
              bad,
              {'title': 'Three'},
            ],
            'description': 'kept',
          });
          expect(_accepted(r).chapters, isEmpty, reason: '$bad');
          expect(_accepted(r).description, 'kept');
          expect(_issues(r).single.path, 'chapters');
        }
      });
      test('bad chapter duration is dropped, the chapter kept', () {
        final r = _details({
          'chapters': [
            {'title': 'One', 'durationSeconds': -1},
          ],
        });
        expect(_accepted(r).chapters.single.durationSeconds, isNull);
      });
      test('count boundary: 1000 pass, 1001 drop', () {
        List<Object?> chapters(int n) => [
          for (var i = 0; i < n; i++) {'title': 'C$i'},
        ];
        expect(
          _accepted(_details({'chapters': chapters(1000)})).chapters,
          hasLength(1000),
        );
        final r = _details({'chapters': chapters(1001)});
        expect(_accepted(r).chapters, isEmpty);
        expect(_issues(r).single.reason, ContractReason.tooMany);
      });
      test('non-list chapters are dropped', () {
        expect(
          _issues(_details({'chapters': 'x'})).single.reason,
          ContractReason.notAList,
        );
      });
    });

    group('description', () {
      test('is truncated at the limit and reported', () {
        final r = _details({'description': _unit(10001)});
        expect(_accepted(r).description, hasLength(10000));
        expect(_issues(r).single.kind, ContractIssueKind.truncated);
        expect(
          _accepted(_details({'description': _unit(10000)})).description,
          hasLength(10000),
        );
      });
      test('a 2 MiB description is cut, not rejected', () {
        final r = _details({'description': 'a' * (2 * 1024 * 1024)});
        expect(_accepted(r).description, hasLength(10000));
      });
      test('blank description is dropped', () {
        expect(
          _accepted(_details({'description': '  \n '})).description,
          isNull,
        );
      });
    });

    test('required item fields reject the whole details', () {
      for (final key in ['id', 'title', 'authors', 'availability']) {
        final item = _item()..remove(key);
        final rejection = _rejected(validateDetails(item, _context));
        expect(rejection.path, key);
        expect(rejection.reason, ContractReason.missingField);
        expect(rejection.faultReason, 'invalid-output');
      }
      expect(
        _rejected(validateDetails('x', _context)).reason,
        ContractReason.notAnObject,
      );
      expect(
        _rejected(
          validateDetails(
            _item({
              'availability': {'price': <String, Object?>{}},
            }),
            _context,
          ),
        ).reason,
        ContractReason.unsupportedAvailability,
      );
    });

    test('details for another id are rejected when an id was asked for', () {
      expect(
        _accepted(validateDetails(_item(), _context, expectedId: 'B001')).id,
        'B001',
      );
      expect(
        _rejected(validateDetails(_item(), _context, expectedId: 'B002'))
            .reason,
        ContractReason.idMismatch,
      );
    });

    test('forward compatible: unknown fields of a newer minor are ignored', () {
      final d = _accepted(
        _details({
          'isbn': '123',
          'rating': {
            'avg': 4.5,
            'deep': [
              [
                [<Object?>[]],
              ],
            ],
          },
          'acquireMethods': ['credit', 'subscription'],
        }),
      );
      expect(d.acquireMethods, [AcquireMethod.credit]);
    });

    test('value equality', () {
      final a = _accepted(
        _details({
          'chapters': [
            {'title': 'x'},
          ],
        }),
      );
      final b = _accepted(
        _details({
          'chapters': [
            {'title': 'x'},
          ],
        }),
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(
        a,
        isNot(
          _accepted(
            _details({
              'chapters': [
                {'title': 'y'},
              ],
            }),
          ),
        ),
      );
    });
  });

  group('account', () {
    test('signed-in summary', () {
      final a = _accepted(
        validateAccountSummary({
          'signedIn': true,
          'displayName': ' \u202EAda ',
          'creditBalance': 3,
          'ownedCount': 12,
        }),
      );
      expect(
        a,
        const PluginAccountSummary(
          signedIn: true,
          displayName: 'Ada',
          creditBalance: 3,
          ownedCount: 12,
        ),
      );
    });

    test('signed-out summary carries nothing else', () {
      final a = _accepted(
        validateAccountSummary({
          'signedIn': false,
          'displayName': 'Ada',
          'creditBalance': 3,
        }),
      );
      expect(a, const PluginAccountSummary(signedIn: false));
    });

    test('signedIn is required and boolean', () {
      for (final bad in <Object?>[
        <String, Object?>{},
        {'signedIn': 'true'},
        {'signedIn': 1},
        {'signedIn': null},
      ]) {
        expect(_rejected(validateAccountSummary(bad)).path, 'signedIn');
      }
      for (final bad in <Object?>[null, 'x', 1, <Object?>[]]) {
        expect(
          _rejected(validateAccountSummary(bad)).reason,
          ContractReason.notAnObject,
        );
      }
    });

    test('invalid optional fields are dropped alone', () {
      final r = validateAccountSummary({
        'signedIn': true,
        'displayName': 5,
        'creditBalance': -1,
        'ownedCount': 1.5,
      });
      expect(_accepted(r), const PluginAccountSummary(signedIn: true));
      expect(_issues(r), hasLength(3));
    });

    test(
      'balances: zero, large, integral doubles; hostile numbers dropped',
      () {
        expect(
          _accepted(
            validateAccountSummary({'signedIn': true, 'creditBalance': 0}),
          ).creditBalance,
          0,
        );
        expect(
          _accepted(
            validateAccountSummary({'signedIn': true, 'creditBalance': 2.0}),
          ).creditBalance,
          2,
        );
        for (final bad in <Object>[
          double.nan,
          double.infinity,
          9007199254740992,
          '3',
          1e300,
        ]) {
          expect(
            _accepted(
              validateAccountSummary({'signedIn': true, 'creditBalance': bad}),
            ).creditBalance,
            isNull,
          );
        }
      },
    );

    test('displayName length boundary', () {
      expect(
        _accepted(
          validateAccountSummary({'signedIn': true, 'displayName': _unit(200)}),
        ).displayName,
        hasLength(200),
      );
      expect(
        _accepted(
          validateAccountSummary({'signedIn': true, 'displayName': _unit(201)}),
        ).displayName,
        isNull,
      );
    });
  });

  group('metadata', () {
    Map<String, Object?> cand(String id, Object? confidence) =>
        _item({'id': id, 'confidence': confidence});

    ContractResult<List<PluginMetadataCandidate>> lookup(Object? json) =>
        validateMetadataResult(json, _context);

    test('candidates are ordered by confidence, stable for ties', () {
      final r = lookup([cand('a', 0.5), cand('b', 0.9), cand('c', 0.5)]);
      expect([for (final c in _accepted(r)) c.id], ['b', 'a', 'c']);
    });

    test('confidence 0 and 1 pass, anything outside or odd drops', () {
      final r = lookup([
        cand('zero', 0),
        cand('one', 1),
        cand('float', 0.5),
        cand('neg', -0.01),
        cand('over', 1.01),
        cand('nan', double.nan),
        cand('inf', double.infinity),
        cand('str', '0.5'),
        cand('null', null),
      ]);
      expect([for (final c in _accepted(r)) c.id], ['one', 'float', 'zero']);
      expect(_issues(r), hasLength(6));
    });

    test('50 candidates keep the first 10 and log the truncation', () {
      final r = lookup([for (var i = 0; i < 50; i++) cand('c$i', 0.5)]);
      expect(_accepted(r), hasLength(10));
      expect(_accepted(r).first.id, 'c0');
      expect(_issues(r).single.reason, ContractReason.tooMany);
      final exact = lookup([for (var i = 0; i < 10; i++) cand('c$i', 0.5)]);
      expect(_issues(exact), isEmpty);
    });

    test('invalid candidates do not use up the ten places', () {
      final r = lookup([
        for (var i = 0; i < 5; i++) 'junk',
        for (var i = 0; i < 12; i++) cand('c$i', 0.5),
      ]);
      expect(_accepted(r), hasLength(10));
    });

    test('duplicate ids drop the later candidate', () {
      final r = lookup([cand('a', 0.1), cand('a', 0.9)]);
      expect(_accepted(r).single.confidence, 0.1);
      expect(_issues(r).single.reason, ContractReason.duplicateId);
    });

    test('candidates carry the details fields with their own rules', () {
      final r = lookup([
        _item({
          'id': 'a',
          'confidence': 0.7,
          'sampleUrl': 'https://evil.example/s.mp3',
          'releaseDate': '1897',
        }),
      ]);
      final c = _accepted(r).single;
      expect(c.details.sampleUrl, isNull);
      expect(c.details.releaseDate, const PluginReleaseDate(1897));
      expect(_issues(r).single.path, '[0].sampleUrl');
    });

    test('result must be a list', () {
      for (final bad in <Object?>[
        null,
        'x',
        3,
        <String, Object?>{'candidates': []},
      ]) {
        expect(_rejected(lookup(bad)).faultReason, 'invalid-output');
      }
      expect(_accepted(lookup([])), isEmpty);
    });
  });

  group('progress', () {
    Map<String, Object?> entry([Map<String, Object?> extra = const {}]) => {
      'bookId': 'B001',
      'positionSeconds': 120.5,
      'finished': false,
      'updatedAt': '2026-12-01T10:00:00Z',
      ...extra,
    };

    ContractResult<List<PluginProgressEntry>> pull(Object? json) =>
        validateProgressPull(json, _context);

    test('valid entries, timestamps normalised to UTC', () {
      final e = _accepted(
        pull([
          entry(),
          entry({
            'bookId': 'B002',
            'updatedAt': '2026-12-01T12:00:00.123456+02:00',
            'finished': true,
          }),
        ]),
      );
      expect(e[0].updatedAt, DateTime.utc(2026, 12, 1, 10));
      expect(e[0].positionSeconds, 120.5);
      expect(e[1].updatedAt, DateTime.utc(2026, 12, 1, 10, 0, 0, 123));
      expect(e[1].finished, isTrue);
      expect(e[1].updatedAt.isUtc, isTrue);
    });

    final badFields = <String, Object?>{
      'bookId': 5,
      'positionSeconds': -1,
      'finished': 'yes',
      'updatedAt': '2026-12-01',
    };
    badFields.forEach((key, bad) {
      test('invalid $key drops the entry', () {
        final r = pull([
          entry({key: bad}),
          entry({'bookId': 'ok'}),
        ]);
        expect(_accepted(r), hasLength(1));
        expect(_issues(r).single.path, '[0].$key');
      });
      test('missing $key drops the entry', () {
        final e = entry()..remove(key);
        final r = pull([e]);
        expect(_accepted(r), isEmpty);
        expect(_issues(r).single.reason, ContractReason.missingField);
      });
    });

    test('position boundaries', () {
      for (final (v, ok) in <(Object, bool)>[
        (0, true),
        (0.001, true),
        (ContractLimits.maxDurationSeconds, true),
        (ContractLimits.maxDurationSeconds + 1, false),
        (double.nan, false),
        (double.infinity, false),
        (-0.001, false),
        ('1', false),
      ]) {
        expect(
          _accepted(
            pull([
              entry({'positionSeconds': v}),
            ]),
          ),
          hasLength(ok ? 1 : 0),
          reason: '$v',
        );
      }
    });

    group('updatedAt', () {
      const good = [
        '2026-12-01T10:00:00Z',
        '2026-12-01T10:00:00.5Z',
        '2026-12-01T10:00:00.123456789Z',
        '2026-12-01T10:00:00+05:30',
        '2026-12-01T10:00:00-23:59',
        '2024-02-29T23:59:59Z',
        '1970-01-01T00:00:00Z',
        '2026-12-11T11:59:59Z',
      ];
      for (final t in good) {
        test('$t is accepted', () {
          expect(
            _accepted(
              pull([
                entry({'updatedAt': t}),
              ]),
            ),
            hasLength(1),
          );
        });
      }
      const bad = [
        '2026-12-01T10:00:00',
        '2026-12-01 10:00:00Z',
        '2026-12-01T24:00:00Z',
        '2026-12-01T10:60:00Z',
        '2026-12-01T10:00:60Z',
        '2026-13-01T10:00:00Z',
        '2026-02-29T10:00:00Z',
        '2026-12-01T10:00:00+24:00',
        '2026-12-01T10:00:00+0200',
        '2026-12-01T10:00:00z',
        '2026-12-01T10:00:00.Z',
        '999-12-01T10:00:00Z',
        '0999-12-01T10:00:00Z',
        '3000-01-01T00:00:00Z',
        '2026-12-01T10:00:00Z ',
        '1700000000',
        '',
      ];
      for (final t in bad) {
        test('$t is dropped', () {
          expect(
            _accepted(
              pull([
                entry({'updatedAt': t}),
              ]),
            ),
            isEmpty,
          );
        });
      }
      test('numbers are not timestamps', () {
        expect(
          _accepted(
            pull([
              entry({'updatedAt': 1700000000}),
            ]),
          ),
          isEmpty,
        );
      });
      test('more than a day ahead of the host clock is refused', () {
        final ok = _accepted(
          pull([
            entry({'updatedAt': '2026-12-11T12:00:00Z'}),
          ]),
        );
        expect(ok, hasLength(1));
        final r = pull([
          entry({'updatedAt': '2026-12-11T12:00:01Z'}),
        ]);
        expect(_accepted(r), isEmpty);
        expect(_issues(r).single.reason, ContractReason.futureTimestamp);
        final noClock = validateProgressPull([
          entry({'updatedAt': '2999-01-01T00:00:00Z'}),
        ], ContractContext(allowlist: _allowlist));
        expect(_accepted(noClock), hasLength(1));
      });
    });

    test('duplicate bookIds drop the later entry', () {
      final r = pull([
        entry({'positionSeconds': 1}),
        entry({'positionSeconds': 2}),
      ]);
      expect(_accepted(r).single.positionSeconds, 1);
      expect(_issues(r).single.reason, ContractReason.duplicateId);
    });

    test('entry count cap', () {
      const n = ContractLimits.maxProgressEntries;
      final r = pull([
        for (var i = 0; i < n + 3; i++) entry({'bookId': 'b$i'}),
      ]);
      expect(_accepted(r), hasLength(n));
      expect(_issues(r).single.reason, ContractReason.tooMany);
    });

    test('result must be a list', () {
      for (final bad in <Object?>[
        null,
        'x',
        {'entries': <Object?>[]},
      ]) {
        expect(_rejected(pull(bad)).faultReason, 'invalid-output');
      }
      expect(_accepted(pull([])), isEmpty);
      expect(_accepted(pull([null, 5, 'x'])), isEmpty);
    });

    test('push result', () {
      expect(
        _accepted(validatePushResult({'accepted': 3}, pushedCount: 3)).accepted,
        3,
      );
      expect(
        _accepted(validatePushResult({'accepted': 0}, pushedCount: 0)).accepted,
        0,
      );
      expect(
        _accepted(validatePushResult({'accepted': 2.0}, pushedCount: 3))
            .accepted,
        2,
      );
      for (final bad in <Object?>[
        null,
        {},
        {'accepted': 4},
        {'accepted': -1},
        {'accepted': 1.5},
        {'accepted': true},
        {'accepted': '1'},
        {'accepted': double.nan},
        [3],
      ]) {
        expect(
          validateProgressPushBad(bad),
          isA<ContractRejected<PluginPushResult>>(),
          reason: '$bad',
        );
      }
    });
  });

  group('text helpers', () {
    test('sanitizeDisplayText removes the dangerous set', () {
      for (final c in [
        0x00,
        0x07,
        0x1B,
        0x7F,
        0x85,
        0x9F,
        0xAD,
        0x61C,
        0x200B,
        0x200E,
        0x200F, //
        0x2028, 0x2029, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2060, 0x2066,
        0x2067,
        0x2068,
        0x2069,
        0xFEFF,
        0xFFF9,
        0xFFFE,
        0xFFFF,
        0xFDD0,
        0xD800, //
        0xE0001, 0xE007F, 0x1FFFE,
      ]) {
        expect(
          sanitizeDisplayText('a${String.fromCharCode(c)}b'),
          'ab',
          reason: c.toRadixString(16),
        );
      }
    });

    test('legitimate scripts and emoji survive', () {
      const s = 'Дракула 日本語 العربية שלום 🧛‍♂ é';
      // The zero width joiner is a format character and is removed.
      expect(sanitizeDisplayText(s), 'Дракула 日本語 العربية שלום 🧛♂ é');
    });

    test('whitespace controls become spaces, multi-line keeps newlines', () {
      expect(sanitizeDisplayText('a\tb\r\nc\rd\ne'), 'a b c d e');
      expect(
        sanitizeDisplayText('a\tb\r\nc\rd\ne', shape: TextShape.multiLine),
        'a b\nc\nd\ne',
      );
      expect(sanitizeDisplayText('\n\n'), isNull);
    });

    test('opaque ids and language tags', () {
      expect(isValidOpaqueId('abc'), isTrue);
      expect(isValidOpaqueId('a\u202Eb'), isFalse);
      expect(canonicalLanguageTag('EN-us'), 'en-US');
      expect(canonicalLanguageTag('en-US-'), isNull);
    });

    test('timestamps parse to UTC and refuse impossible values', () {
      expect(
        parseContractTimestamp('2026-01-01T00:00:00+01:00'),
        DateTime.utc(2025, 12, 31, 23),
      );
      expect(parseContractTimestamp('2026-01-01T00:00:00'), isNull);
    });

    test('checkContractUrl reports reasons', () {
      expect(
        checkContractUrl('http://librivox.org/', allowlist: _allowlist).reason,
        ContractReason.invalidUrl,
      );
      expect(
        checkContractUrl('https://evil.example/', allowlist: _allowlist).reason,
        ContractReason.urlNotAllowed,
      );
      expect(
        checkContractUrl('https://librivox.org/', allowlist: _allowlist).uri,
        isNotNull,
      );
    });
  });

  group('hostile and random input', () {
    test('deeply nested extras are never walked', () {
      Object? deep = 'x';
      for (var i = 0; i < 31; i++) {
        deep = {
          'a': deep,
          'b': [deep],
        };
      }
      final r = _search([
        _item({'extra': deep}),
      ]);
      expect(_accepted(r).items, hasLength(1));
    });

    test('5,000 junk items in a search result finish quickly', () {
      final sw = Stopwatch()..start();
      final r = _search([for (var i = 0; i < 5000; i++) null]);
      expect(r, isA<ContractAccepted<PluginSearchPage>>());
      expect(sw.elapsedMilliseconds, lessThan(budgetOf(2000)));
    });

    test('huge hostile strings in every string field', () {
      final huge = 'a' * (2 * 1024 * 1024);
      final r = validateDetails(_item({'id': huge}), _context);
      expect(_rejected(r).reason, ContractReason.invalidId);
      final r2 = _details({
        'title': 'ok',
        'publisher': huge,
        'sampleUrl': huge,
        'language': huge,
        'releaseDate': huge,
        'description': huge,
        'series': {'name': huge},
        'chapters': [
          {'title': huge},
        ],
      });
      final d = _accepted(r2);
      expect(d.publisher, isNull);
      expect(d.sampleUrl, isNull);
      expect(d.series, isNull);
      expect(d.chapters, isEmpty);
    });

    // Property: random JSON never throws and never yields a value breaking an
    // invariant.
    test('random JSON never throws and results hold their invariants', () {
      final rnd = Random(402);
      final words = [
        'id',
        'title',
        'authors',
        'narrators',
        'availability',
        'items',
        'nextPage',
        'credits',
        'price',
        'owned',
        'free',
        'coverUrl',
        'sampleUrl',
        'sizeBytes',
        'durationSeconds',
        'chapters',
        'series',
        'name',
        'position',
        'confidence',
        'signedIn',
        'bookId',
        'updatedAt',
        'positionSeconds',
        'finished',
        'accepted',
        'language',
        'releaseDate',
        'acquireMethods',
        'credit',
        'https://librivox.org/a',
        'http://x.y/',
        '2026-12-01T10:00:00Z',
        '1999-01-01',
        'en-US',
        '\u202E',
        '',
        ' ',
      ];
      Object? gen(int depth) {
        switch (rnd.nextInt(depth > 3 ? 7 : 10)) {
          case 0:
            return null;
          case 1:
            return rnd.nextBool();
          case 2:
            return rnd.nextInt(5000) - 100;
          case 3:
            return [0.5, -1.5, double.nan, double.infinity, 1e300, 3.0][rnd
                .nextInt(6)];
          case 4:
          case 5:
            return words[rnd.nextInt(words.length)];
          case 6:
            return 'x' * rnd.nextInt(400);
          case 7:
            return [for (var i = rnd.nextInt(6); i > 0; i--) gen(depth + 1)];
          default:
            return {
              for (var i = rnd.nextInt(8); i > 0; i--)
                words[rnd.nextInt(words.length)]: gen(depth + 1),
            };
        }
      }

      Object? guided() {
        // Well-formed shapes with some parts replaced by random JSON, so the
        // deeper branches are reached.
        final valid = <String, Object?>{
          'id': 'B${rnd.nextInt(5)}',
          'title': 'Dracula',
          'authors': ['Bram Stoker'],
          'narrators': ['Alan'],
          'availability': 'free',
          'durationSeconds': 3600,
          'coverUrl': 'https://covers.example.org/a.jpg',
          'sampleUrl': 'https://librivox.org/s.mp3',
          'sizeBytes': 1000,
          'series': {'name': 'S', 'position': 2},
          'chapters': [
            {'title': 'One', 'durationSeconds': 5},
          ],
          'language': 'en-US',
          'releaseDate': '1897-05-26',
          'acquireMethods': ['credit'],
          'confidence': 0.5,
          'bookId': 'B${rnd.nextInt(5)}',
          'positionSeconds': 10,
          'finished': false,
          'updatedAt': '2026-12-01T10:00:00Z',
          'signedIn': true,
          'displayName': 'Ada',
          'creditBalance': 2,
          'ownedCount': 3,
          'accepted': 2,
        };
        return {
          for (final e in valid.entries)
            if (rnd.nextInt(12) != 0)
              e.key: rnd.nextInt(3) == 0 ? gen(2) : e.value,
        };
      }

      void checkItem(PluginBookItem i) {
        expect(isValidOpaqueId(i.id), isTrue);
        expect(i.title, isNotEmpty);
        expect(sanitizeDisplayText(i.title), i.title);
        expect(
          i.title.runes.length,
          lessThanOrEqualTo(ContractLimits.titleMaxLength),
        );
        expect(i.authors.length, lessThanOrEqualTo(ContractLimits.maxPeople));
        for (final a in [...i.authors, ...i.narrators]) {
          expect(a, isNotEmpty);
          expect(sanitizeDisplayText(a), a);
        }
        final d = i.durationSeconds;
        if (d != null) {
          expect(d, inInclusiveRange(0, ContractLimits.maxDurationSeconds));
        }
        final c = i.coverUrl;
        if (c != null) {
          expect(c.scheme, 'https');
          expect(c.userInfo, isEmpty);
          expect(c.hasFragment, isFalse);
          expect(c.host, isNotEmpty);
        }
        final a = i.availability;
        if (a is CreditAvailability) {
          expect(a.credits, inInclusiveRange(1, ContractLimits.maxCredits));
        }
      }

      void checkDetails(PluginBookDetails d) {
        checkItem(d.item);
        final s = d.sampleUrl;
        if (s != null) {
          expect(_allowlist.allowsUri(s), isTrue);
          expect(s.hasFragment, isFalse);
        }
        final size = d.sizeBytes;
        if (size != null) {
          expect(size, inInclusiveRange(0, ContractLimits.maxSafeInteger));
        }
        expect(
          d.chapters.length,
          lessThanOrEqualTo(ContractLimits.maxChapters),
        );
        expect(d.acquireMethods.toSet(), hasLength(d.acquireMethods.length));
        final lang = d.language;
        if (lang != null) expect(canonicalLanguageTag(lang), lang);
        final desc = d.description;
        if (desc != null) {
          expect(
            desc.runes.length,
            lessThanOrEqualTo(ContractLimits.descriptionMaxLength),
          );
        }
        final pos = d.series?.position;
        if (pos != null) expect(pos.isFinite && pos >= 0, isTrue);
      }

      for (var n = 0; n < 4000; n++) {
        final json = n.isEven ? gen(0) : guided();
        final wrapped = [
          json,
          {
            'items': [json, guided(), guided()],
            'nextPage': gen(2),
          },
          [json, guided(), guided()],
        ];

        final search = validateSearchResult(wrapped[1], _context);
        if (search is ContractAccepted<PluginSearchPage>) {
          search.value.items.forEach(checkItem);
          final ids = search.value.items.map((i) => i.id).toList();
          expect(ids.toSet(), hasLength(ids.length));
          expect(ids.length, lessThanOrEqualTo(ContractLimits.maxSearchItems));
          final token = search.value.nextPage;
          if (token != null) {
            expect(isValidOpaqueId(token, maxLength: 512), isTrue);
          }
        }

        final details = validateDetails(json, _context);
        if (details is ContractAccepted<PluginBookDetails>) {
          checkDetails(details.value);
        }

        final meta = validateMetadataResult(wrapped[2], _context);
        if (meta is ContractAccepted<List<PluginMetadataCandidate>>) {
          expect(meta.value.length, lessThanOrEqualTo(10));
          for (var i = 0; i < meta.value.length; i++) {
            final c = meta.value[i];
            checkDetails(c.details);
            expect(c.confidence, inInclusiveRange(0, 1));
            if (i > 0) {
              expect(
                meta.value[i - 1].confidence,
                greaterThanOrEqualTo(c.confidence),
              );
            }
          }
        }

        final account = validateAccountSummary(json);
        if (account is ContractAccepted<PluginAccountSummary>) {
          final a = account.value;
          if (!a.signedIn) {
            expect(a.displayName ?? a.creditBalance ?? a.ownedCount, isNull);
          }
          for (final v in [a.creditBalance, a.ownedCount]) {
            if (v != null) {
              expect(v, inInclusiveRange(0, ContractLimits.maxSafeInteger));
            }
          }
        }

        final progress = validateProgressPull(wrapped[2], _context);
        if (progress is ContractAccepted<List<PluginProgressEntry>>) {
          final ids = progress.value.map((e) => e.bookId).toList();
          expect(ids.toSet(), hasLength(ids.length));
          for (final e in progress.value) {
            expect(isValidOpaqueId(e.bookId), isTrue);
            expect(
              e.positionSeconds.isFinite && e.positionSeconds >= 0,
              isTrue,
            );
            expect(e.updatedAt.isUtc, isTrue);
            expect(
              e.updatedAt.isAfter(_now.add(ContractLimits.maxClockSkew)),
              isFalse,
            );
          }
        }

        final push = validatePushResult(json, pushedCount: 5);
        if (push is ContractAccepted<PluginPushResult>) {
          expect(push.value.accepted, inInclusiveRange(0, 5));
        }

        for (final r in <ContractResult<Object?>>[
          search,
          details,
          meta,
          account,
          progress,
          push,
        ]) {
          if (r is ContractRejected<Object?>) {
            expect(r.rejection.faultReason, 'invalid-output');
          }
        }
      }
    });
  });
}

ContractResult<PluginPushResult> validateProgressPushBad(Object? json) =>
    validatePushResult(json, pushedCount: 3);

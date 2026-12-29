@Tags(['security'])
library;

import 'dart:math';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

final _allowlist = DomainAllowlist.parse([
  'gutenberg.org',
  '*.gutenberg.org',
  'cdn.store.example',
]);
final _now = DateTime.utc(2026, 12, 10, 12);
final _context = ContractContext(allowlist: _allowlist, now: _now);

const _maxBytes = ContractLimits.maxTextDownloadBytes;
const _hundredMiB = 100 * 1024 * 1024;

String _rep(int n, [String c = 'a']) => List.filled(n, c).join();

Map<String, Object?> _item(
  String id, [
  Map<String, Object?> extra = const {},
]) => {
  'id': id,
  'title': 'Dracula $id',
  'authors': ['Bram Stoker'],
  'formats': [
    {'format': 'epub', 'sizeBytes': 1100000},
  ],
  ...extra,
};

ContractResult<TextSearchPage> _search(Object? json) =>
    validateTextSearchResult(json, _context);

ContractResult<TextSearchPage> _page(List<Object?> items, [Object? next]) =>
    _search({'items': items, 'nextPage': ?next});

TextSearchPage _acceptedPage(ContractResult<TextSearchPage> r) {
  expect(r, isA<ContractAccepted<TextSearchPage>>(), reason: '$r');
  return (r as ContractAccepted<TextSearchPage>).value;
}

List<ContractIssue> _issues(ContractResult<TextSearchPage> r) =>
    (r as ContractAccepted<TextSearchPage>).issues;

TextItem _oneItem(Map<String, Object?> json) {
  final page = _acceptedPage(_page([json]));
  expect(page.items, hasLength(1), reason: '$json');
  return page.items.single;
}

void _expectDropped(
  Map<String, Object?> json,
  ContractReason reason,
  String path,
) {
  final r = _page([json]);
  expect(_acceptedPage(r).items, isEmpty, reason: '$json');
  expect(
    _issues(r).single,
    ContractIssue(
      kind: ContractIssueKind.itemDropped,
      path: path,
      reason: reason,
      index: 0,
    ),
    reason: '$json',
  );
}

Map<String, Object?> _desc([Map<String, Object?> extra = const {}]) => {
  'file': {'url': 'https://www.gutenberg.org/ebooks/345.epub3.images'},
  'format': 'epub',
  ...extra,
};

Map<String, Object?> _file([Map<String, Object?> extra = const {}]) => {
  'url': 'https://www.gutenberg.org/ebooks/345.epub3.images',
  ...extra,
};

ContractResult<TextDownloadDescriptor> _validate(
  Object? json, {
  TextFormat? requested,
}) => validateTextDownloadDescriptor(json, _context, requested: requested);

ContractResult<TextDownloadDescriptor> _withFile(Map<String, Object?> file) =>
    _validate({'file': file, 'format': 'epub'});

TextDownloadDescriptor _accepted(ContractResult<TextDownloadDescriptor> r) {
  expect(r, isA<ContractAccepted<TextDownloadDescriptor>>(), reason: '$r');
  return (r as ContractAccepted<TextDownloadDescriptor>).value;
}

void _expectRejected(
  ContractResult<TextDownloadDescriptor> r,
  ContractReason reason,
  String path,
) {
  expect(r, isA<ContractRejected<TextDownloadDescriptor>>(), reason: '$r');
  final rejection = (r as ContractRejected<TextDownloadDescriptor>).rejection;
  expect(rejection.reason, reason, reason: rejection.message);
  expect(rejection.path, path);
  expect(rejection.faultReason, 'invalid-descriptor');
}

void main() {
  group('TextFormat', () {
    test('is the closed set epub, mobi, txt with exact wire names', () {
      expect(TextFormat.values.map((f) => f.wireName), ['epub', 'mobi', 'txt']);
      for (final f in TextFormat.values) {
        expect(TextFormat.fromWireName(f.wireName), f);
      }
    });

    test('lookup is case-sensitive and closed', () {
      for (final s in ['EPUB', 'Epub', ' epub', 'epub ', 'pdf', 'azw3', '']) {
        expect(TextFormat.fromWireName(s), isNull, reason: '"$s"');
      }
    });
  });

  group('limits', () {
    test('the text download ceiling is 100 MiB', () {
      expect(_maxBytes, _hundredMiB);
    });
  });

  group('text search result', () {
    test('valid first page with 20 items and a next page', () {
      final page = _acceptedPage(
        _page([for (var i = 0; i < 20; i++) _item('pg$i')], 'p2'),
      );
      expect(page.items, hasLength(20));
      expect(page.nextPage, 'p2');
      expect(page.items.first.id, 'pg0');
      expect(page.items.first.formats.single.format, TextFormat.epub);
      expect(page.items.first.formats.single.sizeBytes, 1100000);
    });

    test('a full item keeps every field', () {
      final item = _oneItem(
        _item('pg345', {
          'language': 'EN-us',
          'formats': [
            {'format': 'epub', 'sizeBytes': 10, 'label': 'EPUB 3'},
            {'format': 'mobi'},
            {'format': 'txt', 'sizeBytes': 0},
          ],
        }),
      );
      expect(item.title, 'Dracula pg345');
      expect(item.authors, ['Bram Stoker']);
      expect(item.language, 'en-US');
      expect(item.formats, const [
        TextFormatOffer(
          format: TextFormat.epub,
          sizeBytes: 10,
          label: 'EPUB 3',
        ),
        TextFormatOffer(format: TextFormat.mobi),
        TextFormatOffer(format: TextFormat.txt, sizeBytes: 0),
      ]);
      expect(item.offerFor(TextFormat.mobi), isNotNull);
      expect(_oneItem(_item('x')).offerFor(TextFormat.txt), isNull);
    });

    test('the same input gives the same, equal result', () {
      final a = _acceptedPage(_page([_item('a'), _item('b')], 'p2'));
      final b = _acceptedPage(_page([_item('a'), _item('b')], 'p2'));
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.items.first, b.items.first);
      expect(a.items.first.hashCode, b.items.first.hashCode);
    });

    test('result and item lists are unmodifiable', () {
      final page = _acceptedPage(_page([_item('a')]));
      expect(() => page.items.add(page.items.first), throwsUnsupportedError);
      expect(() => page.items.first.formats.clear(), throwsUnsupportedError);
      expect(() => page.items.first.authors.clear(), throwsUnsupportedError);
    });

    group('whole result', () {
      final cases = <String, (Object?, ContractReason, String)>{
        'null': (null, ContractReason.notAnObject, ''),
        'a list': ([], ContractReason.notAnObject, ''),
        'a string': ('x', ContractReason.notAnObject, ''),
        'no items': ({}, ContractReason.missingField, 'items'),
        'null items': ({'items': null}, ContractReason.missingField, 'items'),
        'items an object': (
          {'items': <Object?, Object?>{}},
          ContractReason.notAList,
          'items',
        ),
        'items a string': ({'items': 'x'}, ContractReason.notAList, 'items'),
        'non-string keys': (
          <Object?, Object?>{1: 2, 'items': <Object?>[]},
          ContractReason.notAnObject,
          '',
        ),
      };
      cases.forEach((name, c) {
        test('rejects $name', () {
          final r = _search(c.$1);
          expect(r, isA<ContractRejected<TextSearchPage>>());
          final rej = (r as ContractRejected<TextSearchPage>).rejection;
          expect(rej.reason, c.$2);
          expect(rej.path, c.$3);
          expect(rej.faultReason, 'invalid-output');
        });
      });

      test('an empty page is fine', () {
        expect(_acceptedPage(_page([])).items, isEmpty);
      });
    });

    group('required fields', () {
      final cases = <String, (Map<String, Object?>, ContractReason, String)>{
        'no id': (_item('x')..remove('id'), ContractReason.missingField, 'id'),
        'id a number': (_item('x', {'id': 7}), ContractReason.wrongType, 'id'),
        'id empty': (_item('x', {'id': ''}), ContractReason.invalidId, 'id'),
        'id with a newline': (
          _item('x', {'id': 'a\nb'}),
          ContractReason.invalidId,
          'id',
        ),
        'id too long': (
          _item('x', {'id': _rep(ContractLimits.idMaxLength + 1)}),
          ContractReason.invalidId,
          'id',
        ),
        'no title': (
          _item('x')..remove('title'),
          ContractReason.missingField,
          'title',
        ),
        'title blank': (
          _item('x', {'title': '   '}),
          ContractReason.empty,
          'title',
        ),
        'title a list': (
          _item('x', {'title': <Object?>[]}),
          ContractReason.wrongType,
          'title',
        ),
        'title too long': (
          _item('x', {'title': _rep(ContractLimits.titleMaxLength * 8 + 1)}),
          ContractReason.tooLong,
          'title',
        ),
        'no authors': (
          _item('x')..remove('authors'),
          ContractReason.missingField,
          'authors',
        ),
        'authors a string': (
          _item('x', {'authors': 'Bram'}),
          ContractReason.notAList,
          'authors',
        ),
        'no formats': (
          _item('x')..remove('formats'),
          ContractReason.missingField,
          'formats',
        ),
        'formats null': (
          _item('x', {'formats': null}),
          ContractReason.missingField,
          'formats',
        ),
        'formats a string': (
          _item('x', {'formats': 'epub'}),
          ContractReason.notAList,
          'formats',
        ),
        'formats an object': (
          _item('x', {
            'formats': {'format': 'epub'},
          }),
          ContractReason.notAList,
          'formats',
        ),
        'formats empty': (
          _item('x', {'formats': <Object?>[]}),
          ContractReason.empty,
          'formats',
        ),
      };
      cases.forEach((name, c) {
        test('drops an item with $name', () {
          final json = {...c.$1};
          final r = _page([json]);
          expect(_acceptedPage(r).items, isEmpty);
          final issue = _issues(r).single;
          expect(issue.kind, ContractIssueKind.itemDropped);
          expect(issue.reason, c.$2);
          expect(issue.path, 'items[0].${c.$3}');
        });
      });

      test('an item that is not an object is dropped', () {
        for (final v in [null, 1, 'x', <Object?>[], true]) {
          final r = _page([v, _item('ok')]);
          expect(_acceptedPage(r).items.single.id, 'ok');
          expect(_issues(r).single.reason, ContractReason.notAnObject);
          expect(_issues(r).single.path, 'items[0]');
        }
      });

      test('only the bad item is dropped', () {
        final r = _page([
          _item('a'),
          {'id': 'b'},
          _item('c'),
        ]);
        expect(_acceptedPage(r).items.map((i) => i.id), ['a', 'c']);
        expect(_issues(r), hasLength(1));
      });
    });

    group('authors', () {
      test('empty list is kept as no authors', () {
        expect(_oneItem(_item('x', {'authors': <Object?>[]})).authors, isEmpty);
      });

      test('bad entries are dropped one by one', () {
        final r = _page([
          _item('x', {
            'authors': ['A', 3, '  ', 'B', null],
          }),
        ]);
        expect(_acceptedPage(r).items.single.authors, ['A', 'B']);
        expect(_issues(r).map((i) => i.reason), [
          ContractReason.wrongType,
          ContractReason.empty,
          ContractReason.wrongType,
        ]);
      });

      test('at most maxPeople are kept', () {
        final r = _page([
          _item('x', {
            'authors': [for (var i = 0; i < 25; i++) 'A$i'],
          }),
        ]);
        expect(
          _acceptedPage(r).items.single.authors,
          hasLength(ContractLimits.maxPeople),
        );
        expect(_issues(r).single.kind, ContractIssueKind.truncated);
      });

      test('control characters are sanitised from names', () {
        final item = _oneItem(
          _item('x', {
            'authors': ['Bram\u0000 Stoker\u202E'],
          }),
        );
        expect(item.authors.single, isNot(contains('\u0000')));
        expect(item.authors.single, isNot(contains('\u202E')));
      });
    });

    group('language', () {
      test('valid tags are canonicalised', () {
        expect(_oneItem(_item('x', {'language': 'fr'})).language, 'fr');
        expect(
          _oneItem(_item('x', {'language': 'zh-hant-tw'})).language,
          isNotNull,
        );
      });

      for (final bad in <Object?>['', 'english', 'e', 'en_US', 12, true, []]) {
        test('invalid language ${bad is String ? '"$bad"' : bad} is dropped, '
            'item kept', () {
          final r = _page([
            _item('x', {'language': bad}),
          ]);
          expect(_acceptedPage(r).items.single.language, isNull);
          expect(_issues(r).single.kind, ContractIssueKind.fieldDropped);
          expect(_issues(r).single.path, 'items[0].language');
        });
      }

      test('null language is absent without an issue', () {
        final r = _page([
          _item('x', {'language': null}),
        ]);
        expect(_issues(r), isEmpty);
      });
    });

    group('formats', () {
      test('unknown format is removed, item kept', () {
        final r = _page([
          _item('x', {
            'formats': [
              {'format': 'epub'},
              {'format': 'pdf'},
            ],
          }),
        ]);
        final item = _acceptedPage(r).items.single;
        expect(item.formats.map((f) => f.format), [TextFormat.epub]);
        expect(
          _issues(r).single,
          const ContractIssue(
            kind: ContractIssueKind.fieldDropped,
            path: 'items[0].formats[1]',
            reason: ContractReason.unknownValue,
            index: 0,
          ),
        );
      });

      test('item with only unknown formats is dropped', () {
        final r = _page([
          _item('x', {
            'formats': [
              {'format': 'pdf'},
              {'format': 'azw3'},
            ],
          }),
        ]);
        expect(_acceptedPage(r).items, isEmpty);
        final issues = _issues(r);
        expect(issues.last.kind, ContractIssueKind.itemDropped);
        expect(issues.last.path, 'items[0].formats');
        expect(issues.last.reason, ContractReason.empty);
      });

      final badEntries = <String, (Object?, ContractReason)>{
        'null': (null, ContractReason.notAnObject),
        'a string': ('epub', ContractReason.notAnObject),
        'a number': (1, ContractReason.notAnObject),
        'a list': ([], ContractReason.notAnObject),
        'no format': ({}, ContractReason.missingField),
        'null format': ({'format': null}, ContractReason.missingField),
        'format a number': ({'format': 1}, ContractReason.wrongType),
        'format a list': (
          {
            'format': ['epub'],
          },
          ContractReason.wrongType,
        ),
        'upper case': ({'format': 'EPUB'}, ContractReason.unknownValue),
        'mixed case': ({'format': 'Epub'}, ContractReason.unknownValue),
        'padded': ({'format': ' epub'}, ContractReason.unknownValue),
        'with a dot': ({'format': '.epub'}, ContractReason.unknownValue),
        'mime type': (
          {'format': 'application/epub+zip'},
          ContractReason.unknownValue,
        ),
        'empty': ({'format': ''}, ContractReason.unknownValue),
        'html': ({'format': 'html'}, ContractReason.unknownValue),
        'pdf': ({'format': 'pdf'}, ContractReason.unknownValue),
        'azw3': ({'format': 'azw3'}, ContractReason.unknownValue),
      };
      badEntries.forEach((name, c) {
        test('entry $name is removed next to a good one', () {
          final r = _page([
            _item('x', {
              'formats': [
                c.$1,
                {'format': 'txt'},
              ],
            }),
          ]);
          expect(
            _acceptedPage(r).items.single.formats.single.format,
            TextFormat.txt,
          );
          expect(_issues(r).single.reason, c.$2);
          expect(_issues(r).single.path, 'items[0].formats[0]');
          expect(_issues(r).single.kind, ContractIssueKind.fieldDropped);
        });
      });

      test('a repeated format is removed, the first kept', () {
        final r = _page([
          _item('x', {
            'formats': [
              {'format': 'epub', 'sizeBytes': 1},
              {'format': 'epub', 'sizeBytes': 2},
            ],
          }),
        ]);
        final f = _acceptedPage(r).items.single.formats;
        expect(f.single.sizeBytes, 1);
        expect(_issues(r).single.reason, ContractReason.duplicateId);
      });

      group('sizeBytes', () {
        final bad = <String, Object?>{
          'negative': -1,
          'fractional': 1.5,
          'a string': '100',
          'NaN': double.nan,
          'infinity': double.infinity,
          'beyond 2^53': 9007199254740992,
          'a bool': true,
          'a list': [1],
        };
        bad.forEach((name, v) {
          test('$name is ignored, entry kept', () {
            final r = _page([
              _item('x', {
                'formats': [
                  {'format': 'epub', 'sizeBytes': v},
                ],
              }),
            ]);
            final f = _acceptedPage(r).items.single.formats.single;
            expect(f.format, TextFormat.epub);
            expect(f.sizeBytes, isNull);
            expect(_issues(r).single.kind, ContractIssueKind.fieldDropped);
            expect(_issues(r).single.path, 'items[0].formats[0].sizeBytes');
          });
        });

        test('zero, an integral double and the largest safe integer pass', () {
          final f = _oneItem(
            _item('x', {
              'formats': [
                {'format': 'epub', 'sizeBytes': 0},
                {'format': 'mobi', 'sizeBytes': 2048.0},
                {'format': 'txt', 'sizeBytes': 9007199254740991},
              ],
            }),
          ).formats;
          expect(f.map((e) => e.sizeBytes), [0, 2048, 9007199254740991]);
        });

        test('null size is absent without an issue', () {
          final r = _page([
            _item('x', {
              'formats': [
                {'format': 'epub', 'sizeBytes': null},
              ],
            }),
          ]);
          expect(_issues(r), isEmpty);
        });
      });

      group('label', () {
        test('is kept and sanitised', () {
          final f = _oneItem(
            _item('x', {
              'formats': [
                {'format': 'epub', 'label': 'EPUB\u0000 3'},
              ],
            }),
          ).formats.single;
          expect(f.label, isNot(contains('\u0000')));
          expect(f.label, startsWith('EPUB'));
        });

        for (final bad in <Object?>['  ', 5, [], _rep(2000)]) {
          test('invalid label ${bad is String ? 'string(${bad.length})' : bad}'
              ' is dropped, entry kept', () {
            final r = _page([
              _item('x', {
                'formats': [
                  {'format': 'epub', 'label': bad},
                ],
              }),
            ]);
            final f = _acceptedPage(r).items.single.formats.single;
            expect(f.label, isNull);
            expect(_issues(r).single.path, 'items[0].formats[0].label');
          });
        }

        test('limit is honoured on both sides', () {
          const n = ContractLimits.textFormatLabelMaxLength;
          for (final (len, ok) in [(n, true), (n + 1, false)]) {
            final r = _page([
              _item('x', {
                'formats': [
                  {'format': 'epub', 'label': _rep(len)},
                ],
              }),
            ]);
            final label = _acceptedPage(r).items.single.formats.single.label;
            expect(label != null, ok, reason: '$len');
          }
        });
      });

      test('entries beyond the scan limit are truncated', () {
        const n = ContractLimits.maxTextFormatEntries;
        final r = _page([
          _item('x', {
            'formats': [
              for (var i = 0; i < n; i++) {'format': 'pdf'},
              {'format': 'epub'},
            ],
          }),
        ]);
        expect(_acceptedPage(r).items, isEmpty);
        expect(_issues(r).single.reason, ContractReason.empty);
        final kept = _page([
          _item('x', {
            'formats': [
              {'format': 'epub'},
              for (var i = 0; i < n + 5; i++) {'format': 'pdf'},
            ],
          }),
        ]);
        expect(_acceptedPage(kept).items.single.formats, hasLength(1));
        expect(
          _issues(kept).where((i) => i.kind == ContractIssueKind.truncated),
          hasLength(1),
        );
        final ok = _page([
          _item('x', {
            'formats': [
              for (var i = 0; i < n - 1; i++) {'format': 'pdf'},
              {'format': 'epub'},
            ],
          }),
        ]);
        expect(_acceptedPage(ok).items, hasLength(1));
      });
    });

    group('no availability, price or credit cost', () {
      final values = <String, Object?>{
        'credits object': {'credits': 1},
        'price object': {'price': 9.99},
        'price availability': {
          'price': {'amount': 1, 'currency': 'USD'},
        },
        'owned': 'owned',
        'free': 'free',
        'empty object': <String, Object?>{},
        'a number': 0,
        'false': false,
        'empty string': '',
      };
      values.forEach((name, v) {
        test('availability as $name drops the item', () {
          _expectDropped(
            _item('x', {'availability': v}),
            ContractReason.unsupportedAvailability,
            'items[0].availability',
          );
        });
        test('price as $name drops the item', () {
          _expectDropped(
            _item('x', {'price': v}),
            ContractReason.unsupportedAvailability,
            'items[0].price',
          );
        });
      });

      test('null availability or price counts as absent', () {
        final r = _page([
          _item('x', {'availability': null, 'price': null}),
        ]);
        expect(_acceptedPage(r).items, hasLength(1));
        expect(_issues(r), isEmpty);
      });

      test('a price does not hide behind other bad fields', () {
        final r = _page([
          _item('x', {'price': 1, 'language': 'zzzzzzzzzzzzzzzzzzzz'}),
          _item('y'),
        ]);
        expect(_acceptedPage(r).items.map((i) => i.id), ['y']);
      });

      test('the accepted type has no availability member', () {
        final item = _oneItem(_item('x'));
        expect(item.toString(), isNot(contains('free')));
      });
    });

    group('duplicates and limits', () {
      test('the later duplicate id is dropped', () {
        final r = _page([
          _item('a', {'title': 'First'}),
          _item('b'),
          _item('a', {'title': 'Second'}),
        ]);
        final page = _acceptedPage(r);
        expect(page.items.map((i) => i.title), ['First', 'Dracula b']);
        expect(
          _issues(r).single,
          const ContractIssue(
            kind: ContractIssueKind.itemDropped,
            path: 'items[2]',
            reason: ContractReason.duplicateId,
            index: 2,
          ),
        );
      });

      test('the item cap holds on both sides', () {
        const n = ContractLimits.maxTextSearchItems;
        final exact = _page([for (var i = 0; i < n; i++) _item('i$i')]);
        expect(_acceptedPage(exact).items, hasLength(n));
        expect(_issues(exact), isEmpty);
        final over = _page([for (var i = 0; i < n + 1; i++) _item('i$i')]);
        expect(_acceptedPage(over).items, hasLength(n));
        expect(_issues(over).single.kind, ContractIssueKind.truncated);
        expect(_issues(over).single.reason, ContractReason.tooMany);
      });

      test('10,000 items are bounded, with a bounded issue list', () {
        final r = _page([
          for (var i = 0; i < 10000; i++) {'id': 'bad'},
        ]);
        final accepted = r as ContractAccepted<TextSearchPage>;
        expect(accepted.value.items, isEmpty);
        expect(accepted.issues, hasLength(ContractLimits.maxReportedIssues));
        expect(accepted.issueCount, 10000);
      });
    });

    group('nextPage', () {
      test('absent and null mean no more pages', () {
        expect(_acceptedPage(_search({'items': <Object?>[]})).nextPage, isNull);
        expect(
          _acceptedPage(_search({'items': <Object?>[], 'nextPage': null}))
              .nextPage,
          isNull,
        );
      });

      test('bad tokens end paging and are reported', () {
        for (final bad in <Object?>[
          '',
          5,
          _rep(ContractLimits.pageTokenMaxLength + 1),
        ]) {
          final r = _search({'items': <Object?>[], 'nextPage': bad});
          expect(_acceptedPage(r).nextPage, isNull);
          expect(_issues(r).single.path, 'nextPage');
        }
      });

      test('the token length limit holds on both sides', () {
        const n = ContractLimits.pageTokenMaxLength;
        expect(
          _acceptedPage(_search({'items': <Object?>[], 'nextPage': _rep(n)}))
              .nextPage,
          hasLength(n),
        );
      });
    });

    test('unknown fields, including cover and chapters, are ignored', () {
      final r = _page([
        _item('x', {
          'coverUrl': 'http://nope',
          'narrators': 5,
          'durationSeconds': -1,
          'extra': {'a': 1},
        }),
      ]);
      expect(_acceptedPage(r).items, hasLength(1));
      expect(_issues(r), isEmpty);
    });

    test('issue paths never contain plugin text', () {
      final r = _page([
        _item('SECRET-id', {
          'title': 'SECRET-title',
          'formats': [
            {'format': 'SECRET-format'},
            {'format': 'epub', 'sizeBytes': 'SECRET-size', 'label': 5},
          ],
          'language': 'SECRET-lang',
        }),
        {'id': 'SECRET', 'SECRET-key': 1},
      ]);
      for (final i in _issues(r)) {
        expect(i.message, isNot(contains('SECRET')));
      }
    });
  });

  group('text download descriptor', () {
    test('valid descriptor with a size', () {
      final d = _accepted(
        _validate({
          'file': {
            'url': 'https://www.gutenberg.org/ebooks/345.epub3.images',
            'sizeBytes': 1100000,
          },
          'format': 'epub',
        }, requested: TextFormat.epub),
      );
      expect(d.format, TextFormat.epub);
      expect(d.file.sizeBytes, 1100000);
      expect(d.file.url.host, 'www.gutenberg.org');
      expect(d.file.headers, isEmpty);
      expect(d.file.sha256, isNull);
      expect(d.expiresAt, isNull);
      expect(d.needsRefresh(_now), isFalse);
    });

    test('every format validates against itself and nothing else', () {
      for (final f in TextFormat.values) {
        final json = _desc({'format': f.wireName});
        _accepted(_validate(json));
        _accepted(_validate(json, requested: f));
        for (final other in TextFormat.values.where((o) => o != f)) {
          _expectRejected(
            _validate(json, requested: other),
            ContractReason.formatMismatch,
            'format',
          );
        }
      }
    });

    test('size is optional, as in the spec', () {
      expect(_accepted(_validate(_desc())).file.sizeBytes, isNull);
      expect(
        _accepted(_withFile(_file({'sizeBytes': null}))).file.sizeBytes,
        isNull,
      );
    });

    test('equal inputs give equal descriptors', () {
      final a = _accepted(
        _validate(_desc({'expiresAt': '2026-12-10T13:00:00Z'})),
      );
      final b = _accepted(
        _validate(_desc({'expiresAt': '2026-12-10T13:00:00Z'})),
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('toString shows host and size only', () {
      final d = _accepted(
        _withFile(
          _file({
            'url': 'https://www.gutenberg.org/x?token=SECRET',
            'headers': {'Authorization': 'Bearer SECRET'},
            'sizeBytes': 5,
          }),
        ),
      );
      expect('$d', isNot(contains('SECRET')));
      expect('${d.file}', isNot(contains('SECRET')));
    });

    group('whole input', () {
      final cases = <String, (Object?, ContractReason, String)>{
        'null': (null, ContractReason.missingField, ''),
        'a list': ([], ContractReason.notAnObject, ''),
        'a string': ('x', ContractReason.notAnObject, ''),
        'a number': (1, ContractReason.notAnObject, ''),
        'empty object': ({}, ContractReason.missingField, 'file'),
        'file null': (
          _desc({'file': null}),
          ContractReason.missingField,
          'file',
        ),
        'file a string': (
          _desc({'file': 'https://www.gutenberg.org/x'}),
          ContractReason.notAnObject,
          'file',
        ),
        'file a list': (
          _desc({
            'file': [_file()],
          }),
          ContractReason.notAnObject,
          'file',
        ),
        'no format': ({'file': _file()}, ContractReason.missingField, 'format'),
        'format null': (
          _desc({'format': null}),
          ContractReason.missingField,
          'format',
        ),
        'format a number': (
          _desc({'format': 1}),
          ContractReason.wrongType,
          'format',
        ),
        'format an object': (
          _desc({
            'format': {'a': 1},
          }),
          ContractReason.wrongType,
          'format',
        ),
        'format pdf': (
          _desc({'format': 'pdf'}),
          ContractReason.unknownValue,
          'format',
        ),
        'format html': (
          _desc({'format': 'html'}),
          ContractReason.unknownValue,
          'format',
        ),
        'format upper case': (
          _desc({'format': 'EPUB'}),
          ContractReason.unknownValue,
          'format',
        ),
        'format empty': (
          _desc({'format': ''}),
          ContractReason.unknownValue,
          'format',
        ),
      };
      cases.forEach((name, c) {
        test('rejects $name', () {
          _expectRejected(_validate(c.$1), c.$2, c.$3);
        });
      });
    });

    group('single file', () {
      test('two files reject', () {
        _expectRejected(
          _validate({
            'files': [
              _file(),
              _file({'url': 'https://www.gutenberg.org/y'}),
            ],
            'format': 'epub',
          }),
          ContractReason.tooMany,
          'files',
        );
      });

      test('two files reject even next to a valid file', () {
        _expectRejected(
          _validate(
            _desc({
              'files': [_file(), _file()],
            }),
          ),
          ContractReason.tooMany,
          'files',
        );
      });

      test('the multi-file shape rejects, even with one entry or no entry', () {
        for (final files in <Object?>[
          [_file()],
          <Object?>[],
          {'a': 1},
          'x',
          5,
          false,
        ]) {
          _expectRejected(
            _validate({'files': files, 'format': 'epub'}),
            ContractReason.unexpectedField,
            'files',
          );
          _expectRejected(
            _validate(_desc({'files': files})),
            ContractReason.unexpectedField,
            'files',
          );
        }
      });

      test('files: null counts as absent', () {
        _accepted(_validate(_desc({'files': null})));
      });

      test('a huge files list is refused without being read', () {
        _expectRejected(
          _validate(_desc({'files': List.filled(100000, _file())})),
          ContractReason.tooMany,
          'files',
        );
      });
    });

    group('file url', () {
      test('allowed hosts pass, with host normalised and fragment dropped', () {
        for (final u in [
          'https://gutenberg.org/a.epub',
          'https://WWW.Gutenberg.ORG/a.epub',
          'https://www.gutenberg.org./a.epub',
          'https://cdn.store.example/a?token=abc#frag',
          'HTTPS://cdn.store.example/a',
        ]) {
          final d = _accepted(_withFile(_file({'url': u})));
          expect(d.file.url.scheme, 'https', reason: u);
          expect(d.file.url.hasFragment, isFalse, reason: u);
          expect(_allowlist.allowsUri(d.file.url), isTrue, reason: u);
        }
      });

      final bad = <String, (Object?, ContractReason)>{
        'missing': (null, ContractReason.missingField),
        'a number': (1, ContractReason.wrongType),
        'an object': ({'u': 1}, ContractReason.wrongType),
        'empty': ('', ContractReason.invalidUrl),
        'http': ('http://www.gutenberg.org/a', ContractReason.invalidUrl),
        'ftp': ('ftp://www.gutenberg.org/a', ContractReason.invalidUrl),
        'file scheme': ('file:///etc/passwd', ContractReason.invalidUrl),
        'javascript': ('javascript:alert(1)', ContractReason.invalidUrl),
        'data': ('data:text/plain;base64,AA==', ContractReason.invalidUrl),
        'no scheme': ('www.gutenberg.org/a', ContractReason.invalidUrl),
        'protocol relative': (
          '//www.gutenberg.org/a',
          ContractReason.invalidUrl,
        ),
        'not on the allowlist': (
          'https://evil.example/a',
          ContractReason.urlNotAllowed,
        ),
        'suffix trick': (
          'https://gutenberg.org.evil.example/a',
          ContractReason.urlNotAllowed,
        ),
        'prefix trick': (
          'https://evilgutenberg.org/a',
          ContractReason.urlNotAllowed,
        ),
        'userinfo trick': (
          'https://www.gutenberg.org@evil.example/a',
          ContractReason.invalidUrl,
        ),
        'userinfo allowed host': (
          'https://user:pw@www.gutenberg.org/a',
          ContractReason.invalidUrl,
        ),
        'empty userinfo': (
          'https://@www.gutenberg.org/a',
          ContractReason.invalidUrl,
        ),
        'backslash': (
          'https://evil.example\\@www.gutenberg.org/a',
          ContractReason.invalidUrl,
        ),
        'tab in host': (
          'https://www.gutenberg.org\t.evil.example/a',
          ContractReason.invalidUrl,
        ),
        'newline': (
          'https://www.gutenberg.org/a\nb',
          ContractReason.invalidUrl,
        ),
        'space': ('https://www.gutenberg.org/a b', ContractReason.invalidUrl),
        'non-ASCII host': (
          'https://www.gutenbérg.org/a',
          ContractReason.invalidUrl,
        ),
        'percent-encoded host': (
          'https://www%2Egutenberg.org/a',
          ContractReason.invalidUrl,
        ),
        'IPv4': ('https://127.0.0.1/a', ContractReason.urlNotAllowed),
        'IPv6': ('https://[::1]/a', ContractReason.urlNotAllowed),
        'decimal IP': ('https://2130706433/a', ContractReason.urlNotAllowed),
        'odd port': (
          'https://www.gutenberg.org:8443/a',
          ContractReason.invalidUrl,
        ),
        'localhost': ('https://localhost/a', ContractReason.urlNotAllowed),
        'too long': (
          'https://www.gutenberg.org/${_rep(ContractLimits.urlMaxLength)}',
          ContractReason.tooLong,
        ),
      };
      bad.forEach((name, c) {
        test('rejects $name', () {
          _expectRejected(_withFile(_file({'url': c.$1})), c.$2, 'file.url');
        });
      });

      test('the length limit holds on both sides', () {
        const prefix = 'https://www.gutenberg.org/';
        final ok = prefix + _rep(ContractLimits.urlMaxLength - prefix.length);
        expect(ok.length, ContractLimits.urlMaxLength);
        _accepted(_withFile(_file({'url': ok})));
        _expectRejected(
          _withFile(_file({'url': '${ok}a'})),
          ContractReason.tooLong,
          'file.url',
        );
      });
    });

    group('size ceiling', () {
      test('exactly 100 MiB is accepted', () {
        expect(
          _accepted(_withFile(_file({'sizeBytes': _hundredMiB})))
              .file
              .sizeBytes,
          _hundredMiB,
        );
        expect(
          _accepted(_withFile(_file({'sizeBytes': _maxBytes}))).file.sizeBytes,
          _maxBytes,
        );
      });

      test('one byte over is rejected', () {
        _expectRejected(
          _withFile(_file({'sizeBytes': _hundredMiB + 1})),
          ContractReason.outOfRange,
          'file.sizeBytes',
        );
      });

      test('1 byte is accepted, zero and negative are not', () {
        _accepted(_withFile(_file({'sizeBytes': 1})));
        for (final v in [0, -1, -_hundredMiB]) {
          _expectRejected(
            _withFile(_file({'sizeBytes': v})),
            ContractReason.outOfRange,
            'file.sizeBytes',
          );
        }
      });

      test('an integral double at the limit is accepted', () {
        _accepted(_withFile(_file({'sizeBytes': _hundredMiB.toDouble()})));
      });

      final bad = <String, Object?>{
        'a fraction': 1.5,
        'NaN': double.nan,
        'infinity': double.infinity,
        'huge': 9007199254740992,
        'a string': '100',
        'a bool': true,
        'a list': [1],
      };
      bad.forEach((name, v) {
        test('size as $name is rejected', () {
          final r = _withFile(_file({'sizeBytes': v}));
          expect(r, isA<ContractRejected<TextDownloadDescriptor>>());
          expect(
            (r as ContractRejected<TextDownloadDescriptor>).rejection.path,
            'file.sizeBytes',
          );
        });
      });
    });

    group('contentKey', () {
      final shapes = <String, Object?>{
        'a full key object': {
          'scheme': 'aes-256-gcm',
          'key': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
          'iv': 'AAAAAAAAAAAAAAAA',
        },
        'an empty object': <String, Object?>{},
        'an object with an unknown scheme': {'scheme': 'rot13'},
        'a string': 'AAAA',
        'an empty string': '',
        'a number': 1,
        'zero': 0,
        'true': true,
        'false': false,
        'a list': [1],
        'an empty list': <Object?>[],
        'an object holding null': {'scheme': null},
        'a function': () {},
      };
      shapes.forEach((name, v) {
        test('$name rejects the whole descriptor', () {
          _expectRejected(
            _validate(_desc({'contentKey': v})),
            ContractReason.contentKeyNotAllowed,
            'contentKey',
          );
        });
      });

      test('null counts as absent', () {
        _accepted(_validate(_desc({'contentKey': null})));
      });

      test('it wins over other problems', () {
        _expectRejected(
          _validate({
            'contentKey': {'scheme': 'aes-256-gcm'},
            'file': 5,
            'format': 'pdf',
          }),
          ContractReason.contentKeyNotAllowed,
          'contentKey',
        );
      });

      test('a content key inside the file is ignored, not read', () {
        final d = _accepted(
          _withFile(
            _file({
              'contentKey': {'scheme': 'aes-256-gcm'},
              'iv': 'x',
            }),
          ),
        );
        expect(d.file.url.host, 'www.gutenberg.org');
      });

      test('the rejection message never contains the key', () {
        final r = _validate(
          _desc({
            'contentKey': {'key': 'SECRET-KEY-MATERIAL'},
          }),
        );
        expect(
          (r as ContractRejected<TextDownloadDescriptor>).rejection.message,
          isNot(contains('SECRET')),
        );
      });
    });

    group('sha256 and headers', () {
      test('sha256 is kept in lower case', () {
        final d = _accepted(_withFile(_file({'sha256': _rep(64, 'A')})));
        expect(d.file.sha256, _rep(64, 'a'));
      });

      for (final bad in <Object?>[
        _rep(63, 'a'),
        _rep(65, 'a'),
        _rep(64, 'g'),
        5,
        '',
      ]) {
        test(
          'sha256 ${bad is String ? 'string(${bad.length})' : bad} rejects',
          () {
            final r = _withFile(_file({'sha256': bad}));
            expect(r, isA<ContractRejected<TextDownloadDescriptor>>());
            expect(
              (r as ContractRejected<TextDownloadDescriptor>).rejection.path,
              'file.sha256',
            );
          },
        );
      }

      test('headers are lower-cased and kept', () {
        final d = _accepted(
          _withFile(
            _file({
              'headers': {'Authorization': 'Bearer abc', 'X-Token': 'z'},
            }),
          ),
        );
        expect(d.file.headers, {'authorization': 'Bearer abc', 'x-token': 'z'});
        expect(() => d.file.headers['a'] = 'b', throwsUnsupportedError);
      });

      test('forbidden headers reject', () {
        for (final name in [
          'Host',
          'range',
          'Content-Length',
          'Proxy-Authorization',
        ]) {
          _expectRejected(
            _withFile(
              _file({
                'headers': {name: 'x'},
              }),
            ),
            ContractReason.forbiddenHeader,
            'file.headers[0]',
          );
        }
      });

      test('bad header shapes reject', () {
        for (final h in <Object?>[
          'x',
          [1],
          {'a': 1},
          {'a b': 'c'},
          {'a': 'line\nbreak'},
          {'a': ''},
          {for (var i = 0; i < 17; i++) 'h$i': 'v'},
          {'A': '1', 'a': '2'},
        ]) {
          expect(
            _withFile(_file({'headers': h})),
            isA<ContractRejected<TextDownloadDescriptor>>(),
            reason: '$h',
          );
        }
      });

      test('the header count limit holds on both sides', () {
        _accepted(
          _withFile(
            _file({
              'headers': {
                for (var i = 0; i < ContractLimits.maxDownloadHeaders; i++)
                  'h$i': 'v',
              },
            }),
          ),
        );
      });
    });

    group('expiresAt', () {
      test('a future timestamp is kept in UTC', () {
        final d = _accepted(
          _validate(_desc({'expiresAt': '2026-12-10T14:00:00+01:00'})),
        );
        expect(d.expiresAt, DateTime.utc(2026, 12, 10, 13));
        expect(d.expiresAt!.isUtc, isTrue);
      });

      test('a past timestamp is accepted and needs a refresh', () {
        final d = _accepted(
          _validate(_desc({'expiresAt': '2020-01-01T00:00:00Z'})),
        );
        expect(d.needsRefresh(_now), isTrue);
      });

      test('the 60 second refresh margin is exact', () {
        final d = _accepted(
          _validate(_desc({'expiresAt': '2026-12-10T12:01:00Z'})),
        );
        expect(d.needsRefresh(_now), isTrue);
        expect(
          d.needsRefresh(_now.subtract(const Duration(seconds: 1))),
          isFalse,
        );
      });

      final bad = <String, (Object?, ContractReason)>{
        'a number': (1700000000, ContractReason.wrongType),
        'an object': ({}, ContractReason.wrongType),
        'empty': ('', ContractReason.invalidDate),
        'not a date': ('tomorrow', ContractReason.invalidDate),
        'month 13': ('2026-13-10T13:00:00Z', ContractReason.invalidDate),
        'no zone': ('2026-12-10T13:00:00', ContractReason.invalidDate),
        'date only': ('2026-12-10', ContractReason.invalidDate),
      };
      bad.forEach((name, c) {
        test('$name rejects', () {
          _expectRejected(
            _validate(_desc({'expiresAt': c.$1})),
            c.$2,
            'expiresAt',
          );
        });
      });

      test('null counts as absent', () {
        expect(
          _accepted(_validate(_desc({'expiresAt': null}))).expiresAt,
          isNull,
        );
      });
    });

    test('unknown fields are ignored', () {
      final d = _accepted(
        _validate({
          ..._desc(),
          'chapters': 5,
          'mimeType': 'application/pdf',
          'extra': {'a': 1},
        }),
      );
      expect(d.format, TextFormat.epub);
    });

    test('rejection paths never contain plugin text', () {
      final cases = <Object?>[
        _desc({'format': 'SECRET-fmt'}),
        _desc({'file': 'SECRET'}),
        _desc({'contentKey': 'SECRET'}),
        _desc({'files': 'SECRET'}),
        _desc({'expiresAt': 'SECRET'}),
        {
          'file': _file({'url': 'https://SECRET.example/x'}),
          'format': 'epub',
        },
        {
          'file': _file({
            'headers': {'SECRET-h': 1},
          }),
          'format': 'epub',
        },
        {'SECRET-key': 1},
      ];
      for (final c in cases) {
        final r = _validate(c) as ContractRejected<TextDownloadDescriptor>;
        expect(r.rejection.message, isNot(contains('SECRET')), reason: '$c');
        expect(r.rejection.path, matches(_safeDescriptorPath));
      }
    });
  });

  group('hostile shapes', () {
    test('cyclic or deep structures and odd values never throw', () {
      final cyclic = <String, Object?>{};
      cyclic['file'] = cyclic;
      Object? deep = 'x';
      for (var i = 0; i < 2000; i++) {
        deep = [deep];
      }
      final inputs = <Object?>[
        cyclic,
        deep,
        {'file': deep, 'format': deep},
        {'items': deep},
        {
          'items': [deep, cyclic],
        },
        <Object?, Object?>{1: 'a'},
        <Object?, Object?>{null: 'a'},
        double.nan,
        () {},
        Object(),
      ];
      for (final json in inputs) {
        expect(() => _search(json), returnsNormally);
        expect(() => _validate(json), returnsNormally);
        expect(
          () => _validate(json, requested: TextFormat.txt),
          returnsNormally,
        );
      }
    });

    test('items with a function or object in fields never throw', () {
      expect(
        () => _page([
          _item('x', {
            'title': Object(),
            'formats': [Object(), () {}],
          }),
          _item('y', {
            'formats': [
              {'format': () {}, 'sizeBytes': Object()},
            ],
          }),
        ]),
        returnsNormally,
      );
    });
  });

  group('random input', () {
    test('searchTexts never throws and accepted items hold invariants', () {
      final gen = _Generator(Random(415));
      var accepted = 0;
      var withItems = 0;
      for (var i = 0; i < 3000; i++) {
        final json = i.isEven ? gen.value(0) : gen.mutatedSearch();
        late final ContractResult<TextSearchPage> r;
        expect(() => r = _search(json), returnsNormally, reason: '$json');
        switch (r) {
          case ContractAccepted(:final value):
            accepted++;
            if (value.items.isNotEmpty) withItems++;
            _checkPage(value);
          case ContractRejected(:final rejection):
            expect(rejection.faultReason, 'invalid-output');
        }
      }
      expect(accepted, greaterThan(100));
      expect(withItems, greaterThan(50));
    });

    test(
      'getTextDownload never throws and accepted values hold invariants',
      () {
        final gen = _Generator(Random(4150));
        var accepted = 0;
        var rejected = 0;
        for (var i = 0; i < 4000; i++) {
          final json = i.isEven ? gen.value(0) : gen.mutatedDescriptor();
          final requested = i % 3 == 0 ? TextFormat.epub : null;
          late final ContractResult<TextDownloadDescriptor> r;
          expect(
            () => r = _validate(json, requested: requested),
            returnsNormally,
            reason: '$json',
          );
          switch (r) {
            case ContractAccepted(:final value):
              accepted++;
              _checkDescriptor(value, requested);
            case ContractRejected(:final rejection):
              rejected++;
              expect(rejection.faultReason, 'invalid-descriptor');
              expect(rejection.path, matches(_safeDescriptorPath));
          }
        }
        expect(accepted, greaterThan(100));
        expect(rejected, greaterThan(100));
      },
    );
  });
}

final _safeDescriptorPath = RegExp(
  r'^(|file|files|format|expiresAt|contentKey|'
  r'file\.(url|sizeBytes|sha256|headers(\[\d+\])?))$',
);

void _checkPage(TextSearchPage page) {
  expect(
    page.items.length,
    lessThanOrEqualTo(ContractLimits.maxTextSearchItems),
  );
  final ids = <String>{};
  for (final item in page.items) {
    expect(ids.add(item.id), isTrue);
    expect(item.id, isNotEmpty);
    expect(item.id.length, lessThanOrEqualTo(ContractLimits.idMaxLength));
    expect(item.title, isNotEmpty);
    expect(item.authors.length, lessThanOrEqualTo(ContractLimits.maxPeople));
    expect(item.formats, isNotEmpty);
    expect(item.formats.length, lessThanOrEqualTo(TextFormat.values.length));
    expect(
      item.formats.map((f) => f.format).toSet(),
      hasLength(item.formats.length),
    );
    for (final f in item.formats) {
      expect(TextFormat.values, contains(f.format));
      if (f.sizeBytes != null) {
        expect(f.sizeBytes, inInclusiveRange(0, ContractLimits.maxSafeInteger));
      }
      if (f.label != null) {
        expect(f.label, isNotEmpty);
        expect(
          f.label!.runes.length,
          lessThanOrEqualTo(ContractLimits.textFormatLabelMaxLength),
        );
      }
    }
  }
}

void _checkDescriptor(TextDownloadDescriptor d, TextFormat? requested) {
  expect(d.file.url.scheme, 'https');
  expect(_allowlist.allowsUri(d.file.url), isTrue);
  expect(d.file.url.hasFragment, isFalse);
  if (d.file.sizeBytes != null) {
    expect(d.file.sizeBytes, inInclusiveRange(1, _maxBytes));
  }
  if (d.file.sha256 != null) {
    expect(d.file.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
  }
  expect(
    d.file.headers.length,
    lessThanOrEqualTo(ContractLimits.maxDownloadHeaders),
  );
  for (final MapEntry(:key, :value) in d.file.headers.entries) {
    expect(key, key.toLowerCase());
    expect(forbiddenDownloadHeaders.contains(key), isFalse);
    expect(key.startsWith('proxy-'), isFalse);
    expect(value, isNotEmpty);
  }
  if (requested != null) expect(d.format, requested);
  expect(d.expiresAt == null || d.expiresAt!.isUtc, isTrue);
}

/// Hostile JSON built from the texts vocabulary.
final class _Generator {
  _Generator(this.r);

  final Random r;

  static const _keys = [
    'items',
    'nextPage',
    'id',
    'title',
    'authors',
    'language',
    'formats',
    'format',
    'sizeBytes',
    'label',
    'availability',
    'price',
    'credits',
    'file',
    'files',
    'url',
    'sha256',
    'headers',
    'expiresAt',
    'contentKey',
    'Authorization',
    'Host',
    '__proto__',
    '',
  ];

  late final _strings = <String>[
    'epub',
    'mobi',
    'txt',
    'pdf',
    'EPUB',
    'azw3',
    'en',
    'en-US',
    'zz-zz-zz-zz-zzzzzzzzzzz',
    'free',
    'owned',
    'pg345',
    'p2',
    'Dracula',
    'https://www.gutenberg.org/ebooks/345.epub',
    'https://cdn.store.example/a',
    'https://evil.example/a',
    'http://www.gutenberg.org/a',
    'https://www.gutenberg.org@evil.example/',
    'https://127.0.0.1/x',
    _rep(64, 'a'),
    _rep(64, 'F'),
    '2026-12-10T13:00:00Z',
    '2020-01-01T00:00:00Z',
    'a\r\nb',
    '',
    ' ',
    '\u202E',
    'Bearer x',
  ];

  static const _numbers = <Object>[
    0,
    1,
    -1,
    1.5,
    1100000,
    _hundredMiB,
    _hundredMiB + 1,
    9007199254740991,
    9007199254740992,
    1e300,
  ];

  Object? scalar() => switch (r.nextInt(8)) {
    0 => null,
    1 => r.nextBool(),
    2 || 3 => _numbers[r.nextInt(_numbers.length)],
    _ => _strings[r.nextInt(_strings.length)],
  };

  Object? value(int depth) {
    if (depth > 3 || r.nextInt(3) == 0) return scalar();
    if (r.nextBool()) {
      return [for (var i = r.nextInt(4); i > 0; i--) value(depth + 1)];
    }
    return {
      for (var i = r.nextInt(5); i > 0; i--)
        _keys[r.nextInt(_keys.length)]: value(depth + 1),
    };
  }

  Object? maybe(Object? good) => r.nextInt(5) == 0 ? value(2) : good;

  Map<String, Object?> format() => {
    'format': maybe(['epub', 'mobi', 'txt', 'pdf'][r.nextInt(4)]),
    if (r.nextBool()) 'sizeBytes': maybe(r.nextInt(1 << 30)),
    if (r.nextInt(3) == 0) 'label': maybe('EPUB'),
  };

  Map<String, Object?> item(int i) => {
    'id': maybe(r.nextInt(8) == 0 ? 'dup' : 'id$i'),
    'title': maybe('Title $i'),
    'authors': maybe([for (var j = r.nextInt(3); j > 0; j--) 'Author $j']),
    if (r.nextBool()) 'language': maybe('en'),
    'formats': maybe([for (var j = r.nextInt(5); j > 0; j--) format()]),
    if (r.nextInt(10) == 0) 'availability': maybe('free'),
    if (r.nextInt(10) == 0) 'price': maybe(1),
  };

  Object? mutatedSearch() => maybe({
    'items': maybe([for (var i = r.nextInt(8); i > 0; i--) maybe(item(i))]),
    if (r.nextBool()) 'nextPage': maybe('p2'),
  });

  Object? mutatedDescriptor() => maybe({
    'file': maybe({
      'url': maybe(
        [
          'https://www.gutenberg.org/ebooks/345.epub',
          'https://cdn.store.example/a',
          'https://evil.example/a',
        ][r.nextInt(3)],
      ),
      if (r.nextInt(4) != 0) 'sizeBytes': maybe(_numbers[r.nextInt(8)]),
      if (r.nextInt(4) == 0) 'sha256': maybe(_rep(64, 'a')),
      if (r.nextInt(4) == 0) 'headers': maybe({'X-A': 'b'}),
    }),
    'format': maybe(['epub', 'mobi', 'txt'][r.nextInt(3)]),
    if (r.nextInt(3) == 0) 'expiresAt': maybe('2026-12-10T13:00:00Z'),
    if (r.nextInt(10) == 0) 'contentKey': value(2),
    if (r.nextInt(10) == 0) 'files': value(2),
  });
}
